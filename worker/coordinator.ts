import type { Env } from "./types";
import { sha256, verifyAppToken } from "./security";

interface PendingProxyRequest {
  resolve: (value: ProxyHttpResponse) => void;
  reject: (reason: Error) => void;
  timer: ReturnType<typeof setTimeout>;
}

interface ProxyHttpRequest {
  method: string;
  port: number;
  path: string;
  headers: Record<string, string>;
  bodyBase64?: string;
}

export interface ProxyHttpResponse {
  status: number;
  headers?: Record<string, string>;
  bodyBase64?: string;
  error?: string;
}

export class SessionCoordinator {
  private state: DurableObjectState;
  private env: Env;
  private appSocket: WebSocket | null = null;
  private authenticated = false;
  private sessionId: string | null = null;
  private gatewayIp: string | null = null;
  private expiresAtMs = 0;
  private revoked = false;
  private pending = new Map<string, PendingProxyRequest>();

  constructor(state: DurableObjectState, env: Env) {
    this.state = state;
    this.env = env;
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      return Response.json({ ok: true });
    }

    if (url.pathname === "/status") {
      return Response.json({
        connected:
          this.authenticated &&
          this.appSocket !== null &&
          this.appSocket.readyState === WebSocket.OPEN &&
          !this.revoked &&
          (this.expiresAtMs === 0 || Date.now() < this.expiresAtMs),
        gatewayIp: this.gatewayIp,
        expiresAtMs: this.expiresAtMs,
        revoked: this.revoked,
      });
    }

    if (url.pathname === "/app-ws") {
      if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
        return new Response("Expected WebSocket upgrade.", { status: 426 });
      }
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair) as [WebSocket, WebSocket];
      this.handleAppSocket(server);
      return new Response(null, { status: 101, webSocket: client });
    }

    if (url.pathname === "/proxy" && request.method === "POST") {
      return this.handleProxyRequest(request);
    }

    if (url.pathname === "/end" && request.method === "POST") {
      const body = (await request.json().catch(() => null)) as { reason?: string } | null;
      const reason = body?.reason === "expired" ? "expired" : "ended";
      this.closeAppSocket(reason);
      return Response.json({ ok: true });
    }

    return new Response("Not found", { status: 404 });
  }

  private handleAppSocket(socket: WebSocket) {
    socket.accept();

    // Replace any stale previous socket safely on reconnect.
    if (this.appSocket && this.appSocket !== socket) {
      this.rejectAllPending("Replaced by a newer customer connection.");
      try {
        this.appSocket.close(1000, "Superseded by reconnection");
      } catch {
        // Ignore already-closed socket.
      }
    }

    this.appSocket = socket;
    this.authenticated = false;
    this.revoked = false;

    const authTimer = setTimeout(() => {
      if (!this.authenticated && this.appSocket === socket) {
        try {
          socket.close(4001, "Authentication timeout");
        } catch {
          // Ignore.
        }
      }
    }, 10000);

    socket.addEventListener("message", (event) => {
      void this.onSocketMessage(socket, event.data, authTimer);
    });

    const cleanup = () => {
      clearTimeout(authTimer);
      if (this.appSocket === socket) {
        this.appSocket = null;
        this.authenticated = false;
        this.rejectAllPending("Customer phone disconnected.");
      }
    };

    socket.addEventListener("close", cleanup);
    socket.addEventListener("error", cleanup);
  }

  private async onSocketMessage(
    socket: WebSocket,
    raw: unknown,
    authTimer: ReturnType<typeof setTimeout>,
  ) {
    if (typeof raw !== "string") return;
    let msg: Record<string, unknown>;
    try {
      msg = JSON.parse(raw) as Record<string, unknown>;
    } catch {
      return;
    }

    if (msg.type === "auth") {
      clearTimeout(authTimer);
      const token = typeof msg.token === "string" ? msg.token : "";
      const claims = await verifyAppToken(token, this.env);
      if (!claims) {
        socket.send(JSON.stringify({ type: "error", error: "Invalid app token." }));
        socket.close(4003, "Unauthorized");
        return;
      }

      const row = await this.env.DB.prepare(
        "SELECT id,status,gateway_ip,expires_at,app_token_hash FROM support_sessions WHERE id=?",
      )
        .bind(claims.sub)
        .first<{
          id: string;
          status: string;
          gateway_ip: string | null;
          expires_at: string | null;
          app_token_hash: string | null;
        }>();

      if (
        !row ||
        row.status !== "Active" ||
        !row.app_token_hash ||
        (await sha256(token)) !== row.app_token_hash ||
        !row.gateway_ip ||
        !row.expires_at
      ) {
        socket.send(
          JSON.stringify({ type: "error", error: "Session is not active or was revoked." }),
        );
        socket.close(4003, "Session inactive");
        return;
      }

      const expMs = new Date(row.expires_at).getTime();
      if (!Number.isFinite(expMs) || expMs <= Date.now()) {
        socket.send(JSON.stringify({ type: "expired" }));
        socket.close(4004, "Session expired");
        return;
      }

      this.sessionId = row.id;
      this.gatewayIp = row.gateway_ip;
      this.expiresAtMs = expMs;
      this.authenticated = true;
      this.revoked = false;

      socket.send(
        JSON.stringify({
          type: "ready",
          sessionId: row.id,
          gatewayIp: row.gateway_ip,
          expiresAt: row.expires_at,
        }),
      );
      return;
    }

    if (!this.authenticated) {
      socket.close(4001, "Authenticate first");
      return;
    }

    if (msg.type === "ping") {
      socket.send(JSON.stringify({ type: "pong" }));
      return;
    }

    if (msg.type === "http_response" && typeof msg.requestId === "string") {
      const entry = this.pending.get(msg.requestId);
      if (!entry) return;
      this.pending.delete(msg.requestId);
      clearTimeout(entry.timer);
      entry.resolve({
        status: typeof msg.status === "number" ? msg.status : 502,
        headers:
          msg.headers && typeof msg.headers === "object"
            ? (msg.headers as Record<string, string>)
            : undefined,
        bodyBase64: typeof msg.bodyBase64 === "string" ? msg.bodyBase64 : undefined,
        error: typeof msg.error === "string" ? msg.error : undefined,
      });
    }
  }

  private async handleProxyRequest(request: Request): Promise<Response> {
    if (this.revoked || (this.expiresAtMs > 0 && Date.now() >= this.expiresAtMs)) {
      this.closeAppSocket("expired");
      return Response.json({ error: "Support session has ended or expired." }, { status: 410 });
    }

    if (!this.authenticated || !this.appSocket || this.appSocket.readyState !== WebSocket.OPEN) {
      return Response.json(
        { error: "Customer phone is not currently connected to the relay." },
        { status: 503 },
      );
    }

    const payload = (await request.json().catch(() => null)) as ProxyHttpRequest | null;
    if (!payload || (payload.port !== 80 && payload.port !== 443)) {
      return Response.json(
        { error: "Only ports 80 and 443 are permitted for router access." },
        { status: 403 },
      );
    }

    const requestId = crypto.randomUUID();
    const responsePromise = new Promise<ProxyHttpResponse>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(requestId);
        reject(new Error("Router did not respond through customer phone in time."));
      }, 15000);
      this.pending.set(requestId, { resolve, reject, timer });
    });

    try {
      this.appSocket.send(
        JSON.stringify({
          type: "http_request",
          requestId,
          method: payload.method,
          port: payload.port,
          path: payload.path,
          headers: payload.headers,
          bodyBase64: payload.bodyBase64,
        }),
      );
      const result = await responsePromise;
      return Response.json(result);
    } catch (err) {
      return Response.json(
        { error: err instanceof Error ? err.message : "Relay proxy failure." },
        { status: 504 },
      );
    }
  }

  private closeAppSocket(reason: "ended" | "expired") {
    this.revoked = true;
    this.authenticated = false;
    this.rejectAllPending(
      reason === "expired" ? "Session expired." : "Session ended.",
    );
    if (this.appSocket) {
      try {
        if (this.appSocket.readyState === WebSocket.OPEN) {
          this.appSocket.send(JSON.stringify({ type: reason }));
        }
        this.appSocket.close(1000, reason);
      } catch {
        // Ignore.
      }
      this.appSocket = null;
    }
  }

  private rejectAllPending(message: string) {
    for (const [id, entry] of this.pending.entries()) {
      clearTimeout(entry.timer);
      entry.reject(new Error(message));
      this.pending.delete(id);
    }
  }
}
