import type { AdminClaims, AppClaims, BrowserClaims, Env } from "./types";

const enc = new TextEncoder();
const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const fromB64url = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4)), c => c.charCodeAt(0));

export function bytesToBase64(bytes: Uint8Array): string {
  const chunks: string[] = [];
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    chunks.push(String.fromCharCode(...bytes.subarray(i, i + chunkSize)));
  }
  return btoa(chunks.join(""));
}

export function base64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

export function randomId(): string { return crypto.randomUUID(); }
export function randomCode(): string {
  const n = new Uint32Array(1);
  crypto.getRandomValues(n);
  return String(n[0] % 1_000_000).padStart(6, "0");
}
export async function sha256(value: string): Promise<string> {
  return b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", enc.encode(value))));
}
async function hmacKey(secret: string, usages: KeyUsage[]) {
  return crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, usages);
}
export async function signToken(payload: object, secret: string): Promise<string> {
  const header = b64url(enc.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const body = b64url(enc.encode(JSON.stringify(payload)));
  const input = `${header}.${body}`;
  const sig = await crypto.subtle.sign("HMAC", await hmacKey(secret, ["sign"]), enc.encode(input));
  return `${input}.${b64url(new Uint8Array(sig))}`;
}
export async function verifyToken<T>(token: string, secret: string): Promise<T | null> {
  try {
    const [h, p, s] = token.split(".");
    if (!h || !p || !s) return null;
    const ok = await crypto.subtle.verify("HMAC", await hmacKey(secret, ["verify"]), fromB64url(s), enc.encode(`${h}.${p}`));
    if (!ok) return null;
    const payload = JSON.parse(new TextDecoder().decode(fromB64url(p))) as T & { exp?: number };
    if (!payload.exp || payload.exp <= Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch { return null; }
}
export async function adminClaims(request: Request, env: Env): Promise<AdminClaims | null> {
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
  if (!token || !env.JWT_SECRET) return null;
  const claims = await verifyToken<AdminClaims>(token, env.JWT_SECRET);
  return claims?.aud === "admin" ? claims : null;
}
export async function appClaims(request: Request, env: Env): Promise<AppClaims | null> {
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
  if (!token || !env.JWT_SECRET) return null;
  const claims = await verifyToken<AppClaims>(token, env.JWT_SECRET);
  return claims?.aud === "app" && claims.scope === "session:connect" ? claims : null;
}
export async function verifyAppToken(token: string, env: Env): Promise<AppClaims | null> {
  if (!token || !env.JWT_SECRET) return null;
  const claims = await verifyToken<AppClaims>(token, env.JWT_SECRET);
  return claims?.aud === "app" && claims.scope === "session:connect" ? claims : null;
}
export async function verifyBrowserToken(token: string, env: Env): Promise<BrowserClaims | null> {
  if (!token || !env.JWT_SECRET) return null;
  const claims = await verifyToken<BrowserClaims>(token, env.JWT_SECRET);
  return claims?.aud === "browser" ? claims : null;
}
export async function passwordHash(password: string, salt = crypto.getRandomValues(new Uint8Array(16))): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, ["deriveBits"]);
  // Cloudflare Workers Web Crypto rejects PBKDF2 iteration counts above 100,000.
  const bits = await crypto.subtle.deriveBits({ name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" }, key, 256);
  return `${b64url(salt)}.${b64url(new Uint8Array(bits))}`;
}
export async function passwordVerify(password: string, stored: string): Promise<boolean> {
  const [salt, expected] = stored.split(".");
  if (!salt || !expected) return false;
  return (await passwordHash(password, fromB64url(salt))).split(".")[1] === expected;
}
