import type { Env } from "./types";
import { randomId } from "./security";
export async function audit(env: Env, sessionId: string | null, actorType: string, actorId: string | null, eventType: string, detail?: string) {
  await env.DB.prepare(
    "INSERT INTO audit_events (id, session_id, actor_type, actor_id, event_type, detail, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
  ).bind(randomId(), sessionId, actorType, actorId, eventType, detail ?? null, new Date().toISOString()).run();
}
