# NetBuddy Router Support — API Integration Report

Generated from direct inspection of the Cloudflare Worker codebase (`worker/`), D1 migration schema (`migrations/0001_initial.sql`), and live deployment at `https://netbuddy-router-support-api.cosmicnet515.workers.dev`.

---

## 1. Existing Backend Endpoints

### Public / Health
- **`GET /api/health`**
  - **Auth:** None
  - **Response (`200`):**
    ```json
    {
      "ok": true,
      "service": "netbuddy-router-support-api",
      "relay": "enabled"
    }
    ```

### Admin / Technician Endpoints (`worker/index.ts`)
- **`POST /api/auth/login`**
  - **Request:** `{ "email": "...", "password": "..." }`
  - **Response (`200`):** `{ "token": "<HS256 JWT (8h)>", "admin": { "id": "...", "email": "..." } }`
- **`GET /api/admin/sessions`**
  - **Auth:** `Authorization: Bearer <admin_jwt>` (`aud: "admin"`)
  - **Response (`200`):** `{ "sessions": [ ... ] }`
- **`POST /api/admin/sessions`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Request:** `{ "customerUsername"?: "...", "note"?: "..." }`
  - **Response (`201`):** `{ "session": { ... }, "code": "123456" }`
- **`GET /api/admin/sessions/:id`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Response (`200`):** `{ "session": { ... } }`
- **`GET /api/admin/sessions/:id/status`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Response (`200`):** `{ "session": { ... }, "relayConnected": true|false }`
- **`POST /api/admin/sessions/:id/open`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Preconditions:** Session is `Active` and customer app WebSocket is connected to `SessionCoordinator`.
  - **Response (`200`):** `{ "ok": true, "gatewayIp": "192.168.x.x", "proxyUrl": "/relay/<sessionId>/?rt=<browserToken>" }`
- **`POST /api/admin/sessions/:id/end`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Response (`200`):** `{ "ok": true }` (updates D1, nulls `app_token_hash` & `browser_token_hash`, notifies `SessionCoordinator` to close phone WebSocket)

### Browser-to-Router Relay Proxy (`worker/index.ts` + `worker/coordinator.ts`)
- **`ALL /relay/:id/*`**
  - **Auth:** Initial `?rt=<browserToken>` exchanges for session-scoped `HttpOnly; Secure; SameSite=Lax; Path=/relay/:id/` cookie (`nb_relay_<id>`).
  - **Security Controls:**
    - Validates `browserToken` (`aud: "browser"`, `sub === id`) and `sha256(token) === browser_token_hash` in D1.
    - No URL-controlled upstream host; forwards strictly to the consented private `gateway_ip` via `SessionCoordinator` → customer phone.
    - Ports restricted strictly to `80` and `443` (`?nb_port=443` or default `80`).
    - Strips NetBuddy relay cookie & dashboard authorization headers, scopes router `Set-Cookie` headers to `/relay/:id/`, and blocks redirects to external hosts.

### Customer App Endpoints (`worker/index.ts`)
- **`POST /api/app/redeem`**
  - **Request:** `{ "code": "123456", "deviceId"?: "..." }`
  - **Response (`200`):** `{ "sessionId": "<uuid>", "appToken": "<JWT>", "consentRequired": true, "activeSessionLimitSeconds": 1800 }`
- **`POST /api/app/consent`**
  - **Auth:** `Authorization: Bearer <appToken>`
  - **Request:** `{ "consent": true, "gatewayIp": "192.168.0.1", "deviceId"?: "..." }`
  - **Validation:** Rejects non-private and loopback (`127.x`) IPs.
  - **Response (`200`):**
    ```json
    {
      "ok": true,
      "relayEnabled": true,
      "relayUrl": "wss://netbuddy-router-support-api.cosmicnet515.workers.dev/api/app/ws?sessionId=<uuid>",
      "expiresAt": "<ISO UTC timestamp>",
      "message": "Consent recorded. Connect relay to start router support."
    }
    ```
- **`GET /api/app/session`**
  - **Auth:** `Authorization: Bearer <appToken>`
  - **Response (`200`):** `{ "status": "Active|Ended|Expired", "gatewayIp": "...", "expiresAt": "...", "endReason": "...", "relayEnabled": true, "relayUrl": "..." }`
- **`GET /api/app/ws?sessionId=<uuid>`**
  - **Protocol:** WebSocket upgrade routed to `SessionCoordinator`.
  - **Handshake:** App sends `{ "type": "auth", "token": "<appToken>", "gatewayIp": "..." }`; DO verifies JWT + `sha256(token) === app_token_hash` + `status === 'Active'` and replies `{ "type": "ready", "sessionId": "...", "gatewayIp": "...", "expiresAt": "..." }`.
  - **Forwarding:** DO sends `{ "type": "http_request", "requestId": "...", "method": "...", "port": 80|443, "path": "...", "headers": {...}, "bodyBase64": "..." }`; app proxies to approved `gatewayIp` only and replies `{ "type": "http_response", "requestId": "...", "status": ..., "headers": {...}, "bodyBase64": "..." }`.
- **`POST /api/app/end`**
  - **Auth:** `Authorization: Bearer <appToken>`
  - **Response (`200`):** `{ "ok": true }` (updates D1 and closes DO WebSocket immediately).

---

## 2. D1 Schema (`migrations/0001_initial.sql`)

- `admins`: `id`, `email (UNIQUE)`, `password_hash`, `created_at`
- `support_sessions`: `id`, `code_hash`, `status`, `customer_username`, `note`, `technician_id`, `technician_email`, `created_at`, `code_expires_at`, `activated_at`, `expires_at`, `ended_at`, `end_reason`, `app_device_id`, `gateway_ip`, `consent_at`, `app_token_hash`, `browser_token_hash`, `failed_attempts`
- `audit_events`: `id`, `session_id`, `actor_type`, `actor_id`, `event_type`, `detail`, `created_at`

---

## 3. Remaining Production Hardening Recommendations

- Enforce durable rate limiting / attempt lockout using `failed_attempts` on `/api/app/redeem`.
- Configure Cloudflare Cron Triggers (`scheduled` handler already calls `expireDue(env)`) for background expiry cleanup even when no HTTP requests arrive.
- Add admin password-rotation workflow before onboarding additional technicians.
