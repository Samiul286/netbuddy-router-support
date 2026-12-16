import type { Env } from "./types";
import {
  adminClaims,
  appClaims,
  base64ToBytes,
  bytesToBase64,
  passwordHash,
  passwordVerify,
  randomCode,
  randomId,
  sha256,
  signToken,
  verifyBrowserToken,
} from "./security";
import { audit } from "./audit";
import type { ProxyHttpResponse } from "./coordinator";
export { SessionCoordinator } from "./coordinator";

const json = (data: unknown, status = 200) =>
  Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
const fail = (message: string, status = 400) => json({ error: message }, status);
const nowIso = () => new Date().toISOString();
const addSeconds = (seconds: number) => new Date(Date.now() + seconds * 1000).toISOString();
const codeTtl = (env: Env) => Number(env.SESSION_CODE_TTL_SECONDS || 600);
const activeTtl = (env: Env) => Math.min(1800, Number(env.ACTIVE_SESSION_TTL_SECONDS || 1800));

async function notifyCoordinatorEnd(env: Env, sessionId: string, reason: "ended" | "expired") {
  try {
    const stub = env.SESSION_COORDINATOR.get(env.SESSION_COORDINATOR.idFromName(sessionId));
    await stub.fetch("https://coordinator/end", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ reason }),
    });
  } catch {
    // Best-effort disconnect notification.
  }
}

async function ensureBootstrapAdmin(env: Env) {
  if (!env.ADMIN_EMAIL || !env.ADMIN_PASSWORD) return;
  const existing = await env.DB.prepare("SELECT id FROM admins WHERE email = ?")
    .bind(env.ADMIN_EMAIL.toLowerCase())
    .first();
  if (!existing) {
    await env.DB.prepare("INSERT INTO admins (id,email,password_hash,created_at) VALUES (?,?,?,?)")
      .bind(randomId(), env.ADMIN_EMAIL.toLowerCase(), await passwordHash(env.ADMIN_PASSWORD), nowIso())
      .run();
  }
}

async function expireDue(env: Env) {
  const now = nowIso();
  await env.DB.prepare(
    `UPDATE support_sessions SET status='Expired', ended_at=?, end_reason='Code expired'
     WHERE status='Waiting' AND code_expires_at <= ?`,
  )
    .bind(now, now)
    .run();

  const expiringActive = await env.DB.prepare(
    `SELECT id FROM support_sessions WHERE status='Active' AND expires_at <= ?`,
  )
    .bind(now)
    .all<{ id: string }>();

  await env.DB.prepare(
    `UPDATE support_sessions SET status='Expired', ended_at=?, end_reason='30-minute limit reached',
     app_token_hash=NULL, browser_token_hash=NULL
     WHERE status='Active' AND expires_at <= ?`,
  )
    .bind(now, now)
    .run();

  for (const row of expiringActive.results) {
    await notifyCoordinatorEnd(env, row.id, "expired");
  }
}

function safeSession(row: Record<string, unknown>) {
  const { code_hash, app_token_hash, browser_token_hash, failed_attempts, ...safe } = row;
  return safe;
}

async function requireAdmin(request: Request, env: Env) {
  return adminClaims(request, env);
}

function cors(request: Request, env: Env, response: Response) {
  if (response.status === 101) return response;
  const origin = request.headers.get("Origin");
  const allowed = env.APP_ORIGIN?.split(",").map((x) => x.trim()) ?? [];
  const headers = new Headers(response.headers);
  if (origin && (allowed.includes(origin) || allowed.includes("*"))) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Vary", "Origin");
  }
  headers.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
  headers.set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS");
  headers.set("Access-Control-Max-Age", "86400");
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

function buildRelayWsUrl(url: URL, sessionId: string) {
  const wsProto = url.protocol === "https:" ? "wss:" : "ws:";
  return `${wsProto}//${url.host}/api/app/ws?sessionId=${encodeURIComponent(sessionId)}`;
}

function parseCookies(header: string | null): Record<string, string> {
  const out: Record<string, string> = {};
  if (!header) return out;
  for (const part of header.split(";")) {
    const idx = part.indexOf("=");
    if (idx <= 0) continue;
    const k = part.slice(0, idx).trim();
    const v = part.slice(idx + 1).trim();
    if (k) out[k] = decodeURIComponent(v);
  }
  return out;
}

function htmlError(title: string, detail: string, status: number) {
  return new Response(
    `<!doctype html><html><head><meta charset="utf-8"><title>${title}</title>
    <style>body{font-family:system-ui,sans-serif;background:#101114;color:#fff;display:grid;place-items:center;min-height:100vh;margin:0}
    .card{background:#1c1d21;padding:28px;border-radius:14px;max-width:440px;border:1px solid #2c2e35}
    h1{margin:0 0 8px;font-size:20px}p{margin:0;color:#9ca3af;line-height:1.5}</style></head>
    <body><div class="card"><h1>${title}</h1><p>${detail}</p></div></body></html>`,
    { status, headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" } },
  );
}

async function handleBrowserRelay(
  request: Request,
  env: Env,
  sessionId: string,
  subPath: string,
): Promise<Response> {
  await expireDue(env);
  const url = new URL(request.url);
  const relayBase = `/relay/${sessionId}`;

  const rt = url.searchParams.get("rt");
  const cookies = parseCookies(request.headers.get("Cookie"));
  const cookieToken = cookies[`nb_relay_${sessionId}`];
  const candidateToken = rt || cookieToken;

  if (!candidateToken) {
    return htmlError(
      "Router relay unauthorized",
      "Open this router session from the NetBuddy admin dashboard.",
      401,
    );
  }

  const claims = await verifyBrowserToken(candidateToken, env);
  if (!claims || claims.sub !== sessionId) {
    return htmlError("Relay session expired", "Your browser relay token is invalid or expired.", 401);
  }

  const row = await env.DB.prepare(
    "SELECT id,status,gateway_ip,expires_at,browser_token_hash FROM support_sessions WHERE id=?",
  )
    .bind(sessionId)
    .first<{
      id: string;
      status: string;
      gateway_ip: string | null;
      expires_at: string | null;
      browser_token_hash: string | null;
    }>();

  if (
    !row ||
    row.status !== "Active" ||
    !row.gateway_ip ||
    !row.browser_token_hash ||
    (await sha256(candidateToken)) !== row.browser_token_hash
  ) {
    return htmlError(
      "Support session inactive",
      "This support session has ended or expired. Router access is closed.",
      410,
    );
  }

  if (rt && request.method === "GET") {
    const cleanUrl = new URL(url.toString());
    cleanUrl.searchParams.delete("rt");
    const secureFlag = url.protocol === "https:" ? "; Secure" : "";
    return new Response(null, {
      status: 302,
      headers: {
        Location: `${relayBase}${subPath || "/"}${cleanUrl.search}`,
        "Set-Cookie": `nb_relay_${sessionId}=${encodeURIComponent(rt)}; Path=${relayBase}/; HttpOnly; SameSite=Lax${secureFlag}`,
        "Cache-Control": "no-store",
      },
    });
  }

  const portParam = Number(url.searchParams.get("nb_port") || "80");
  if (portParam !== 80 && portParam !== 443) {
    return htmlError("Blocked port", "Only ports 80 and 443 are permitted for router access.", 403);
  }

  const forwardSearch = new URLSearchParams(url.searchParams);
  forwardSearch.delete("nb_port");
  const qs = forwardSearch.toString();
  const forwardPath = `${subPath || "/"}${qs ? `?${qs}` : ""}`;

  const forwardHeaders: Record<string, string> = {};
  for (const [key, value] of request.headers.entries()) {
    const lower = key.toLowerCase();
    if (
      lower === "host" ||
      lower === "authorization" ||
      lower === "accept-encoding" ||
      lower === "cf-connecting-ip" ||
      lower === "cf-ray" ||
      lower === "cf-visitor" ||
      lower === "cf-ipcountry" ||
      lower === "x-forwarded-for" ||
      lower === "x-forwarded-proto" ||
      lower === "x-real-ip" ||
      lower === "origin" ||
      lower === "referer"
    ) {
      continue;
    }
    if (lower === "cookie") {
      // Strip NetBuddy relay cookie before forwarding to router.
      const filtered = value
        .split(";")
        .map((c) => c.trim())
        .filter((c) => !c.startsWith(`nb_relay_${sessionId}=`))
        .join("; ");
      if (filtered) forwardHeaders["cookie"] = filtered;
      continue;
    }
    forwardHeaders[key] = value;
  }
  forwardHeaders["accept-encoding"] = "identity";
  forwardHeaders["origin"] = `${portParam === 443 ? "https" : "http"}://${row.gateway_ip}`;

  let bodyBase64: string | undefined;
  if (request.method !== "GET" && request.method !== "HEAD") {
    const buf = new Uint8Array(await request.arrayBuffer());
    if (buf.byteLength > 0) {
      bodyBase64 = bytesToBase64(buf);
    }
  }

  const stub = env.SESSION_COORDINATOR.get(env.SESSION_COORDINATOR.idFromName(sessionId));
  const proxyRes = await stub.fetch("https://coordinator/proxy", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      method: request.method,
      port: portParam,
      path: forwardPath,
      headers: forwardHeaders,
      bodyBase64,
    }),
  });

  if (!proxyRes.ok) {
    const err = (await proxyRes.json().catch(() => null)) as { error?: string } | null;
    return htmlError(
      "Router unreachable via customer phone",
      err?.error || "Make sure the customer app is open and connected to Wi-Fi.",
      proxyRes.status,
    );
  }

  const result = (await proxyRes.json()) as ProxyHttpResponse;
  const outHeaders = new Headers();
  outHeaders.set("Cache-Control", "no-store");

  if (result.headers) {
    for (const [k, v] of Object.entries(result.headers)) {
      const lower = k.toLowerCase();
      if (
        lower === "content-length" ||
        lower === "transfer-encoding" ||
        lower === "content-encoding" ||
        lower === "x-frame-options" ||
        lower === "content-security-policy"
      ) {
        continue;
      }
      if (lower === "location") {
        if (v.startsWith("/")) {
          outHeaders.set("Location", `${relayBase}${v}`);
        } else {
          try {
            const loc = new URL(v);
            if (loc.hostname !== row.gateway_ip) {
              return htmlError(
                "Redirect blocked",
                "Blocked redirect to a host outside the approved router gateway.",
                502,
              );
            }
            outHeaders.set("Location", `${relayBase}${loc.pathname}${loc.search}`);
          } catch {
            outHeaders.set("Location", `${relayBase}/${v.replace(/^\.?\//, "")}`);
          }
        }
        continue;
      }
      if (lower === "set-cookie") {
        // Scope router cookies strictly inside this session's relay path.
        const rewritten = v.replace(/;\s*Path=[^;]*/i, "") + `; Path=${relayBase}/; SameSite=Lax`;
        outHeaders.append("Set-Cookie", rewritten);
        continue;
      }
      outHeaders.set(k, v);
    }
  }

  let bodyBytes = result.bodyBase64 ? base64ToBytes(result.bodyBase64) : new Uint8Array(0);
  const contentType = (outHeaders.get("Content-Type") || "").toLowerCase();

  if (contentType.includes("text/html") && bodyBytes.length > 0) {
    let html = new TextDecoder().decode(bodyBytes);
    html = html.replace(/(href|src|action)=["']\/(?!\/)/gi, `$1="${relayBase}/`);
    if (/<head[^>]*>/i.test(html)) {
      html = html.replace(/<head([^>]*)>/i, `<head$1><base href="${relayBase}/">`);
    }
    bodyBytes = new TextEncoder().encode(html);
  }

  return new Response(bodyBytes, {
    status: result.status || 200,
    headers: outHeaders,
  });
}

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  if (request.method === "OPTIONS") return new Response(null, { status: 204 });

  if (url.pathname === "/api/health") {
    return json({ ok: true, service: "netbuddy-router-support-api", relay: "enabled" });
  }

  const relayMatch = url.pathname.match(/^\/relay\/([a-f0-9-]+)(\/.*)?$/i);
  if (relayMatch) {
    const [, sessionId, rest] = relayMatch;
    return handleBrowserRelay(request, env, sessionId, rest || "/");
  }

  if (url.pathname === "/api/app/ws") {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return fail("Expected WebSocket upgrade.", 426);
    }
    const sessionId = url.searchParams.get("sessionId");
    if (!sessionId || !/^[a-f0-9-]+$/i.test(sessionId)) {
      return fail("Valid sessionId query parameter is required.", 400);
    }
    const stub = env.SESSION_COORDINATOR.get(env.SESSION_COORDINATOR.idFromName(sessionId));
    return stub.fetch(new Request("https://coordinator/app-ws", request));
  }

  if (url.pathname === "/api/auth/login" && request.method === "POST") {
    await ensureBootstrapAdmin(env);
    const body = (await request.json().catch(() => null)) as { email?: string; password?: string } | null;
    if (!body?.email || !body.password || body.password.length > 256) {
      return fail("Email and password are required.");
    }
    const admin = await env.DB.prepare("SELECT id,email,password_hash FROM admins WHERE email=?")
      .bind(body.email.toLowerCase())
      .first<{ id: string; email: string; password_hash: string }>();
    if (!admin || !(await passwordVerify(body.password, admin.password_hash))) {
      return fail("Invalid email or password.", 401);
    }
    const token = await signToken(
      { sub: admin.id, email: admin.email, aud: "admin", exp: Math.floor(Date.now() / 1000) + 8 * 60 * 60 },
      env.JWT_SECRET,
    );
    await audit(env, null, "admin", admin.id, "admin.login");
    return json({ token, admin: { id: admin.id, email: admin.email } });
  }

  if (url.pathname.startsWith("/api/admin/")) {
    const admin = await requireAdmin(request, env);
    if (!admin) return fail("Authentication required.", 401);
    await expireDue(env);

    if (url.pathname === "/api/admin/sessions" && request.method === "GET") {
      const status = url.searchParams.get("status");
      const result = status
        ? await env.DB.prepare("SELECT * FROM support_sessions WHERE status=? ORDER BY created_at DESC LIMIT 100")
            .bind(status)
            .all()
        : await env.DB.prepare("SELECT * FROM support_sessions ORDER BY created_at DESC LIMIT 100").all();
      return json({ sessions: result.results.map((r) => safeSession(r as Record<string, unknown>)) });
    }

    if (url.pathname === "/api/admin/sessions" && request.method === "POST") {
      const body = (await request.json().catch(() => null)) as {
        customerUsername?: string;
        note?: string;
      } | null;
      const code = randomCode();
      const id = randomId();
      const created = nowIso();
      await env.DB.prepare(
        `INSERT INTO support_sessions
        (id,code_hash,status,customer_username,note,technician_id,technician_email,created_at,code_expires_at)
        VALUES (?,?, 'Waiting', ?, ?, ?, ?, ?, ?)`,
      )
        .bind(
          id,
          await sha256(code),
          body?.customerUsername?.slice(0, 100) || null,
          body?.note?.slice(0, 500) || null,
          admin.sub,
          admin.email,
          created,
          addSeconds(codeTtl(env)),
        )
        .run();
      await audit(env, id, "admin", admin.sub, "session.created");
      return json(
        {
          session: {
            id,
            status: "Waiting",
            customer_username: body?.customerUsername || null,
            note: body?.note || null,
            created_at: created,
            code_expires_at: addSeconds(codeTtl(env)),
          },
          code,
        },
        201,
      );
    }

    const match = url.pathname.match(/^\/api\/admin\/sessions\/([a-f0-9-]+)(?:\/(end|open|status))?$/i);
    if (match) {
      const [, id, action] = match;
      const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE id=?")
        .bind(id)
        .first<Record<string, unknown>>();
      if (!row) return fail("Session not found.", 404);

      if (action === "end" && request.method === "POST") {
        if (row.status === "Active" || row.status === "Waiting") {
          await env.DB.prepare(
            "UPDATE support_sessions SET status='Ended',ended_at=?,end_reason='Ended by technician',app_token_hash=NULL,browser_token_hash=NULL WHERE id=?",
          )
            .bind(nowIso(), id)
            .run();
          await notifyCoordinatorEnd(env, id, "ended");
          await audit(env, id, "admin", admin.sub, "session.ended");
        }
        return json({ ok: true });
      }

      if (action === "status" && request.method === "GET") {
        const stub = env.SESSION_COORDINATOR.get(env.SESSION_COORDINATOR.idFromName(id));
        const statusRes = await stub.fetch("https://coordinator/status");
        const statusData = (await statusRes.json().catch(() => ({ connected: false }))) as {
          connected?: boolean;
        };
        return json({
          session: safeSession(row),
          relayConnected: Boolean(statusData.connected),
        });
      }

      if (action === "open" && request.method === "POST") {
        if (row.status !== "Active") {
          return fail("Router access is available only for active sessions.", 409);
        }
        const stub = env.SESSION_COORDINATOR.get(env.SESSION_COORDINATOR.idFromName(id));
        const statusRes = await stub.fetch("https://coordinator/status");
        const statusData = (await statusRes.json().catch(() => ({ connected: false }))) as {
          connected?: boolean;
        };
        if (!statusData.connected) {
          return fail(
            "Customer phone is not connected to the relay yet. Ask the customer to keep the app open.",
            503,
          );
        }

        const sessionExp = row.expires_at
          ? Math.floor(new Date(String(row.expires_at)).getTime() / 1000)
          : Math.floor(Date.now() / 1000) + activeTtl(env);
        const browserToken = await signToken(
          { sub: id, adminId: admin.sub, aud: "browser", exp: sessionExp },
          env.JWT_SECRET,
        );
        await env.DB.prepare("UPDATE support_sessions SET browser_token_hash=? WHERE id=?")
          .bind(await sha256(browserToken), id)
          .run();
        await audit(env, id, "admin", admin.sub, "session.browser_opened");
        return json({
          ok: true,
          gatewayIp: row.gateway_ip,
          proxyUrl: `/relay/${id}/?rt=${encodeURIComponent(browserToken)}`,
        });
      }

      if (!action && request.method === "GET") {
        return json({ session: safeSession(row) });
      }
    }
    return fail("Admin endpoint not found.", 404);
  }

  if (url.pathname === "/api/app/redeem" && request.method === "POST") {
    await expireDue(env);
    const body = (await request.json().catch(() => null)) as { code?: string; deviceId?: string } | null;
    if (!body?.code || !/^\d{6}$/.test(body.code)) return fail("Enter a valid 6-digit code.");
    const codeHash = await sha256(body.code);
    const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE code_hash=?")
      .bind(codeHash)
      .first<Record<string, unknown>>();
    if (!row || row.status !== "Waiting") return fail("Code is invalid, already used, or expired.", 400);
    if (new Date(String(row.code_expires_at)).getTime() <= Date.now()) {
      return fail("Support code has expired.", 410);
    }
    const token = await signToken(
      {
        sub: String(row.id),
        aud: "app",
        scope: "session:connect",
        exp: Math.floor(Date.now() / 1000) + (activeTtl(env) + 10 * 60),
      },
      env.JWT_SECRET,
    );
    const tokenHash = await sha256(token);
    const claimed = await env.DB.prepare(
      "UPDATE support_sessions SET app_device_id=?,app_token_hash=? WHERE id=? AND status='Waiting' AND app_token_hash IS NULL AND code_expires_at > ?",
    )
      .bind(body.deviceId?.slice(0, 128) || null, tokenHash, row.id, nowIso())
      .run();
    if ((claimed.meta?.changes ?? 0) !== 1) {
      return fail("This support code has already been redeemed or expired.", 409);
    }
    await audit(env, String(row.id), "app", body.deviceId || null, "session.code_redeemed");
    return json({
      sessionId: row.id,
      appToken: token,
      consentRequired: true,
      activeSessionLimitSeconds: activeTtl(env),
    });
  }

  if (url.pathname === "/api/app/consent" && request.method === "POST") {
    await expireDue(env);
    const claims = await appClaims(request, env);
    if (!claims) return fail("App authorization required.", 401);
    const body = (await request.json().catch(() => null)) as {
      consent?: boolean;
      gatewayIp?: string;
      deviceId?: string;
    } | null;
    if (body?.consent !== true) return fail("Customer consent is required.", 403);
    if (!body.gatewayIp || !isPrivateRouterIPv4(body.gatewayIp)) {
      return fail("A valid private IPv4 router gateway is required.");
    }
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
    const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE id=?")
      .bind(claims.sub)
      .first<Record<string, unknown>>();
    if (!row || row.status !== "Waiting" || !row.app_token_hash || (await sha256(bearer)) !== row.app_token_hash) {
      return fail("Session is no longer available or this app credential was revoked.", 410);
    }
    const activatedAt = nowIso();
    const expiresAt = addSeconds(activeTtl(env));
    await env.DB.prepare(
      "UPDATE support_sessions SET status='Active',activated_at=?,expires_at=?,consent_at=?,gateway_ip=?,app_device_id=COALESCE(?,app_device_id) WHERE id=? AND status='Waiting'",
    )
      .bind(activatedAt, expiresAt, activatedAt, body.gatewayIp, body.deviceId || null, claims.sub)
      .run();
    await audit(env, claims.sub, "customer", body.deviceId || null, "session.consent_granted", "Gateway bound");
    return json({
      ok: true,
      relayEnabled: true,
      relayUrl: buildRelayWsUrl(url, claims.sub),
      expiresAt,
      message: "Consent recorded. Connect relay to start router support.",
    });
  }

  if (url.pathname === "/api/app/session" && request.method === "GET") {
    await expireDue(env);
    const claims = await appClaims(request, env);
    if (!claims) return fail("App authorization required.", 401);
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
    const row = await env.DB.prepare(
      "SELECT id,status,gateway_ip,expires_at,end_reason,app_token_hash FROM support_sessions WHERE id=?",
    )
      .bind(claims.sub)
      .first<{
        id: string;
        status: string;
        gateway_ip: string | null;
        expires_at: string | null;
        end_reason: string | null;
        app_token_hash: string | null;
      }>();
    if (!row) return fail("Session not found.", 404);
    if (row.status !== "Active") {
      return json({
        status: row.status,
        endReason: row.end_reason,
        relayEnabled: true,
      });
    }
    if (!row.app_token_hash || (await sha256(bearer)) !== row.app_token_hash) {
      return fail("App credential was revoked.", 401);
    }
    return json({
      status: row.status,
      gatewayIp: row.gateway_ip,
      expiresAt: row.expires_at,
      relayEnabled: true,
      relayUrl: buildRelayWsUrl(url, claims.sub),
    });
  }

  if (url.pathname === "/api/app/end" && request.method === "POST") {
    const claims = await appClaims(request, env);
    if (!claims) return fail("App authorization required.", 401);
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") || "";
    const row = await env.DB.prepare("SELECT app_token_hash FROM support_sessions WHERE id=?")
      .bind(claims.sub)
      .first<{ app_token_hash: string | null }>();
    if (!row?.app_token_hash || (await sha256(bearer)) !== row.app_token_hash) {
      return fail("App credential was revoked.", 401);
    }
    await env.DB.prepare(
      "UPDATE support_sessions SET status='Ended',ended_at=?,end_reason='Ended by customer',app_token_hash=NULL,browser_token_hash=NULL WHERE id=? AND status IN ('Waiting','Active')",
    )
      .bind(nowIso(), claims.sub)
      .run();
    await notifyCoordinatorEnd(env, claims.sub, "ended");
    await audit(env, claims.sub, "customer", claims.sub, "session.ended");
    return json({ ok: true });
  }

  return fail("Not found.", 404);
}

function isPrivateRouterIPv4(ip: string): boolean {
  const p = ip.split(".").map(Number);
  if (p.length !== 4 || p.some((n) => !Number.isInteger(n) || n < 0 || n > 255)) return false;
  return p[0] === 10 || (p[0] === 192 && p[1] === 168) || (p[0] === 172 && p[1] >= 16 && p[1] <= 31);
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      const response = await route(request, env);
      return cors(request, env, response);
    } catch (error) {
      console.error("request_failed", error instanceof Error ? error.message : "unknown");
      return cors(request, env, fail("Internal server error.", 500));
    }
  },
  async scheduled(_event: ScheduledEvent, env: Env, ctx: ExecutionContext) {
    ctx.waitUntil(expireDue(env));
  },
};
