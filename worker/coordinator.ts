export class SessionCoordinator {
  state: DurableObjectState;
  constructor(state: DurableObjectState) { this.state = state; }
  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/health") return Response.json({ ok: true });
    // MVP coordinator placeholder: connection registry/heartbeat will be implemented
    // with the Android tunnel prototype. It intentionally does NOT proxy traffic.
    return new Response("Not implemented", { status: 501 });
  }
}
