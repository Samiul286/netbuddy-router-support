import type { Env, SessionStatus } from "./types";
import { adminClaims, appClaims, passwordHash, passwordVerify, randomCode, randomId, sha256, signToken } from "./security";
import { audit } from "./audit";
export { SessionCoordinator } from "./coordinator";

const json = (data: unknown, status = 200) => Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
const fail = (message: string, status = 400) => json({ error: message }, status);
const nowIso = () => new Date().toISOString();
const addSeconds = (seconds: number) => new Date(Date.now() + seconds * 1000).toISOString();
const codeTtl = (env: Env) => Number(env.SESSION_CODE_TTL_SECONDS || 600);
const activeTtl = (env: Env) => Math.min(1800, Number(env.ACTIVE_SESSION_TTL_SECONDS || 1800));

async function ensureBootstrapAdmin(env: Env) {
  if (!env.ADMIN_EMAIL || !env.ADMIN_PASSWORD) return;
  const existing = await env.DB.prepare("SELECT id FROM admins WHERE email = ?").bind(env.ADMIN_EMAIL.toLowerCase()).first();
  if (!existing) {
    await env.DB.prepare("INSERT INTO admins (id,email,password_hash,created_at) VALUES (?,?,?,?)")
      .bind(randomId(), env.ADMIN_EMAIL.toLowerCase(), await passwordHash(env.ADMIN_PASSWORD), nowIso()).run();
  }
}
async function expireDue(env: Env) {
  const now = nowIso();
  await env.DB.prepare(`UPDATE support_sessions SET status='Expired', ended_at=?, end_reason='Code expired'
    WHERE status='Waiting' AND code_expires_at <= ?`).bind(now, now).run();
  await env.DB.prepare(`UPDATE support_sessions SET status='Expired', ended_at=?, end_reason='30-minute limit reached'
    WHERE status='Active' AND expires_at <= ?`).bind(now, now).run();
}
function safeSession(row: Record<string, unknown>) {
  const { code_hash, app_token_hash, browser_token_hash, failed_attempts, ...safe } = row;
  return safe;
}
async function requireAdmin(request: Request, env: Env) {
  const claims = await adminClaims(request, env);
  return claims;
}
function cors(request: Request, env: Env, response: Response) {
  const origin = request.headers.get("Origin");
  const allowed = env.APP_ORIGIN?.split(",").map(x => x.trim()) ?? [];
  const headers = new Headers(response.headers);
  if (origin && (allowed.includes(origin) || allowed.includes("*"))) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Vary", "Origin");
  }
  headers.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
  headers.set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS");
  headers.set("Access-Control-Max-Age", "86400");
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers });
}

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  if (request.method === "OPTIONS") return new Response(null, { status: 204 });
  if (url.pathname === "/api/health") return json({ ok: true, service: "netbuddy-router-support-api", relay: "not-enabled" });

  if (url.pathname === "/api/auth/login" && request.method === "POST") {
    await ensureBootstrapAdmin(env);
    const body = await request.json().catch(() => null) as { email?: string; password?: string } | null;
    if (!body?.email || !body.password || body.password.length > 256) return fail("Email and password are required.");
    const admin = await env.DB.prepare("SELECT id,email,password_hash FROM admins WHERE email=?").bind(body.email.toLowerCase()).first<{id:string;email:string;password_hash:string}>();
    if (!admin || !(await passwordVerify(body.password, admin.password_hash))) return fail("Invalid email or password.", 401);
    const token = await signToken({ sub: admin.id, email: admin.email, aud: "admin", exp: Math.floor(Date.now()/1000)+8*60*60 }, env.JWT_SECRET);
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
        ? await env.DB.prepare("SELECT * FROM support_sessions WHERE status=? ORDER BY created_at DESC LIMIT 100").bind(status).all()
        : await env.DB.prepare("SELECT * FROM support_sessions ORDER BY created_at DESC LIMIT 100").all();
      return json({ sessions: result.results.map(r => safeSession(r as Record<string,unknown>)) });
    }
    if (url.pathname === "/api/admin/sessions" && request.method === "POST") {
      const body = await request.json().catch(() => null) as { customerUsername?: string; note?: string } | null;
      const code = randomCode();
      const id = randomId();
      const created = nowIso();
      await env.DB.prepare(`INSERT INTO support_sessions
        (id,code_hash,status,customer_username,note,technician_id,technician_email,created_at,code_expires_at)
        VALUES (?,?, 'Waiting', ?, ?, ?, ?, ?, ?)`)
        .bind(id, await sha256(code), body?.customerUsername?.slice(0,100) || null, body?.note?.slice(0,500) || null,
          admin.sub, admin.email, created, addSeconds(codeTtl(env))).run();
      await audit(env, id, "admin", admin.sub, "session.created");
      // Plaintext code is returned once and never persisted.
      return json({ session: { id, status: "Waiting", customer_username: body?.customerUsername || null, note: body?.note || null, created_at: created, code_expires_at: addSeconds(codeTtl(env)) }, code }, 201);
    }
    const match = url.pathname.match(/^\/api\/admin\/sessions\/([a-f0-9-]+)(?:\/(end|open))?$/i);
    if (match) {
      const [, id, action] = match;
      const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE id=?").bind(id).first<Record<string,unknown>>();
      if (!row) return fail("Session not found.", 404);
      if (action === "end" && request.method === "POST") {
        if (row.status === "Active" || row.status === "Waiting") {
          await env.DB.prepare("UPDATE support_sessions SET status='Ended',ended_at=?,end_reason='Ended by technician',app_token_hash=NULL,browser_token_hash=NULL WHERE id=?").bind(nowIso(), id).run();
          await audit(env, id, "admin", admin.sub, "session.ended");
        }
        return json({ ok: true });
      }
      if (action === "open" && request.method === "POST") {
        if (row.status !== "Active") return fail("Router access is available only for active sessions.", 409);
        // No production relay is exposed in this starter. This endpoint refuses safely.
        return fail("Router relay is not enabled. Complete the tunnel security prototype before enabling browser access.", 501);
      }
      if (!action && request.method === "GET") return json({ session: safeSession(row) });
    }
    return fail("Admin endpoint not found.", 404);
  }

  if (url.pathname === "/api/app/redeem" && request.method === "POST") {
    const body = await request.json().catch(() => null) as { code?: string; deviceId?: string } | null;
    if (!body?.code || !/^\d{6}$/.test(body.code)) return fail("Enter a valid 6-digit code.");
    const codeHash = await sha256(body.code);
    const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE code_hash=?").bind(codeHash).first<Record<string,unknown>>();
    if (!row || row.status !== "Waiting") return fail("Code is invalid, already used, or expired.", 400);
    if (new Date(String(row.code_expires_at)).getTime() <= Date.now()) return fail("Support code has expired.", 410);
    const token = await signToken({ sub: String(row.id), aud: "app", scope: "session:connect", exp: Math.floor(Date.now()/1000)+(activeTtl(env)+10*60) }, env.JWT_SECRET);
    const tokenHash = await sha256(token);
    const claimed = await env.DB.prepare("UPDATE support_sessions SET app_device_id=?,app_token_hash=? WHERE id=? AND status='Waiting' AND app_token_hash IS NULL AND code_expires_at > ?")
      .bind(body.deviceId?.slice(0,128) || null, tokenHash, row.id, nowIso()).run();
    if ((claimed.meta?.changes ?? 0) !== 1) return fail("This support code has already been redeemed or expired.", 409);
    await audit(env, String(row.id), "app", body.deviceId || null, "session.code_redeemed");
    return json({ sessionId: row.id, appToken: token, consentRequired: true, activeSessionLimitSeconds: activeTtl(env) });
  }

  if (url.pathname === "/api/app/consent" && request.method === "POST") {
    const claims = await appClaims(request, env);
    if (!claims) return fail("App authorization required.", 401);
    const body = await request.json().catch(() => null) as { consent?: boolean; gatewayIp?: string; deviceId?: string } | null;
    if (body?.consent !== true) return fail("Customer consent is required.", 403);
    if (!body.gatewayIp || !isPrivateIPv4(body.gatewayIp)) return fail("A valid private IPv4 router gateway is required.");
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\\s+/i, "") || "";
    const row = await env.DB.prepare("SELECT * FROM support_sessions WHERE id=?").bind(claims.sub).first<Record<string,unknown>>();
    if (!row || row.status !== "Waiting" || !row.app_token_hash || await sha256(bearer) !== row.app_token_hash)
      return fail("Session is no longer available or this app credential was revoked.", 410);
    const activatedAt = nowIso();
    await env.DB.prepare("UPDATE support_sessions SET status='Active',activated_at=?,expires_at=?,consent_at=?,gateway_ip=?,app_device_id=COALESCE(?,app_device_id) WHERE id=? AND status='Waiting'")
      .bind(activatedAt, addSeconds(activeTtl(env)), activatedAt, body.gatewayIp, body.deviceId || null, claims.sub).run();
    await audit(env, claims.sub, "customer", body.deviceId || null, "session.consent_granted", "Gateway bound");
    return json({ ok: true, relayEnabled: false, message: "Consent recorded. Secure tunnel prototype is not enabled yet." });
  }

  if (url.pathname === "/api/app/end" && request.method === "POST") {
    const claims = await appClaims(request, env);
    if (!claims) return fail("App authorization required.", 401);
    const bearer = request.headers.get("authorization")?.replace(/^Bearer\\s+/i, "") || "";
    const row = await env.DB.prepare("SELECT app_token_hash FROM support_sessions WHERE id=?").bind(claims.sub).first<{app_token_hash:string|null}>();
    if (!row?.app_token_hash || await sha256(bearer) !== row.app_token_hash) return fail("App credential was revoked.", 401);
    await env.DB.prepare("UPDATE support_sessions SET status='Ended',ended_at=?,end_reason='Ended by customer',app_token_hash=NULL,browser_token_hash=NULL WHERE id=? AND status IN ('Waiting','Active')")
      .bind(nowIso(), claims.sub).run();
    await audit(env, claims.sub, "customer", claims.sub, "session.ended");
    return json({ ok: true });
  }

  return fail("Not found.", 404);
}
function isPrivateIPv4(ip: string): boolean {
  const p = ip.split(".").map(Number);
  if (p.length !== 4 || p.some(n => !Number.isInteger(n) || n < 0 || n > 255)) return false;
  return p[0] === 10 || p[0] === 127 || (p[0] === 192 && p[1] === 168) || (p[0] === 172 && p[1] >= 16 && p[1] <= 31);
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
  }
};
