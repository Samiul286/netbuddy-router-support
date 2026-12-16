export interface Env {
  DB: D1Database;
  SESSION_COORDINATOR: DurableObjectNamespace;
  JWT_SECRET: string;
  ADMIN_EMAIL: string;
  ADMIN_PASSWORD: string;
  APP_ORIGIN: string;
  ASSETS?: Fetcher;
  SESSION_CODE_TTL_SECONDS?: string;
  ACTIVE_SESSION_TTL_SECONDS?: string;
}
export type SessionStatus = "Waiting" | "Active" | "Ended" | "Expired" | "Failed";
export interface AdminClaims { sub: string; email: string; aud: "admin"; exp: number }
export interface AppClaims { sub: string; aud: "app"; scope: "session:connect"; exp: number }
export interface BrowserClaims { sub: string; adminId: string; aud: "browser"; exp: number }
