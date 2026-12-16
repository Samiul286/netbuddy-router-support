# NetBuddy Router Support — API Integration Report

Generated from direct inspection of the deployed Cloudflare Worker codebase (`worker/`), D1 migration schema (`migrations/0001_initial.sql`), and live deployment at `https://netbuddy-router-support-api.cosmicnet515.workers.dev`.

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
      "relay": "not-enabled"
    }
    ```

### Admin / Technician Endpoints (`worker/index.ts`)
- **`POST /api/auth/login`**
  - **Request:** `{ "email": "...", "password": "..." }`
  - **Response (`200`):** `{ "token": "<HS256 JWT (8h)>", "admin": { "id": "...", "email": "..." } }`
- **`GET /api/admin/sessions`**
  - **Auth:** `Authorization: Bearer <admin_jwt>` (`aud: "admin"`)
  - **Query:** optional `?status=Waiting|Active|Ended|Expired|Failed`
  - **Response (`200`):** `{ "sessions": [ ... ] }` (redacts `code_hash`, `app_token_hash`, `browser_token_hash`, `failed_attempts`)
- **`POST /api/admin/sessions`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Request:** `{ "customerUsername"?: "...", "note"?: "..." }`
  - **Response (`201`):** `{ "session": { ... }, "code": "123456" }` (6-digit single-use code; only `SHA-256(code)` is stored in D1; expires in `SESSION_CODE_TTL_SECONDS`, default `600s` / 10 min)
- **`GET /api/admin/sessions/:id`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Response (`200`):** `{ "session": { ... } }`
- **`POST /api/admin/sessions/:id/end`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Response (`200`):** `{ "ok": true }` (sets `status='Ended'`, `end_reason='Ended by technician'`, clears `app_token_hash` & `browser_token_hash`)
- **`POST /api/admin/sessions/:id/open`**
  - **Auth:** `Authorization: Bearer <admin_jwt>`
  - **Current Behavior:** Returns **`501 Not Implemented`** when session is `Active` (`"Router relay is not enabled. Complete the tunnel security prototype before enabling browser access."`), or `409` if not `Active`.

### Customer App Endpoints (`worker/index.ts`)
- **`POST /api/app/redeem`**
  - **Auth:** None (single-use 6-digit code)
  - **Request:**
    ```json
    {
      "code": "123456",
      "deviceId": "optional-device-label"
    }
    ```
  - **Validation:** `code` must match `/^\d{6}$/`, session must exist with `status = 'Waiting'`, `app_token_hash IS NULL`, and `code_expires_at > now`.
  - **Response (`200`):**
    ```json
    {
      "sessionId": "<uuid>",
      "appToken": "<HS256 JWT (aud: app, scope: session:connect)>",
      "consentRequired": true,
      "activeSessionLimitSeconds": 1800
    }
    ```
  - **Error Statuses:** `400` (invalid format or invalid/used/expired code), `409` (race/already redeemed), `410` (`Support code has expired.`).
  - **Important Note:** Calling `/api/app/redeem` atomically reserves `app_token_hash` and `app_device_id`, so a code cannot be redeemed twice. If the customer cancels before consent, the app should call `POST /api/app/end` with `appToken` to release/end the reserved session.

- **`POST /api/app/consent`**
  - **Auth:** `Authorization: Bearer <appToken>` (`aud: "app"`, `scope: "session:connect"`)
  - **Request:**
    ```json
    {
      "consent": true,
      "gatewayIp": "192.168.0.1",
      "deviceId": "optional-device-label"
    }
    ```
  - **Validation:** `consent === true` required (`403` otherwise); `gatewayIp` must satisfy `isPrivateIPv4` (`10.x.x.x`, `127.x.x.x`, `192.168.x.x`, `172.16-31.x.x`; `400` otherwise); session must be `Waiting` and `SHA-256(bearer)` must match `app_token_hash` (`410` otherwise).
  - **Response (`200`):**
    ```json
    {
      "ok": true,
      "relayEnabled": false,
      "message": "Consent recorded. Secure tunnel prototype is not enabled yet."
    }
    ```
  - **Side Effects:** Transitions session to `status = 'Active'`, sets `activated_at`, `expires_at` (`now + min(1800, ACTIVE_SESSION_TTL_SECONDS)`), `consent_at`, `gateway_ip`, and writes `session.consent_granted` audit event.

- **`POST /api/app/end`**
  - **Auth:** `Authorization: Bearer <appToken>`
  - **Request:** `{}` (no body required)
  - **Response (`200`):** `{ "ok": true }`
  - **Side Effects:** Sets `status = 'Ended'`, `ended_at = now`, `end_reason = 'Ended by customer'`, nulls `app_token_hash` and `browser_token_hash`, writes `session.ended` audit event.

---

## 2. Authentication & Security Mechanism

- **JWT Signing (`worker/security.ts`):** HMAC-SHA256 (`HS256`) using `env.JWT_SECRET` via Web Crypto API.
  - Admin tokens: `aud: "admin"`, `exp: now + 8 hours`.
  - Customer app tokens: `aud: "app"`, `scope: "session:connect"`, `exp: now + activeTtl + 600s`.
- **Token Revocation:** D1 stores `SHA-256(appToken)` in `support_sessions.app_token_hash`. Ending a session nulls `app_token_hash`, immediately invalidating `/api/app/consent` and `/api/app/end` even before JWT `exp`.
- **Password Hashing:** PBKDF2-SHA256 at `100,000` iterations (Cloudflare Workers Web Crypto maximum).
- **CORS (`worker/index.ts`):** Controlled via `APP_ORIGIN` (`https://netbuddy-router-support-api.cosmicnet515.workers.dev`). Native mobile requests without an `Origin` header are not blocked by browser CORS.

---

## 3. D1 Database Schema Overview (`migrations/0001_initial.sql`)

1. **`admins`**: `id`, `email (UNIQUE)`, `password_hash`, `created_at`
2. **`support_sessions`**:
   - Lifecycle: `id`, `code_hash`, `status ('Waiting'|'Active'|'Ended'|'Expired'|'Failed')`
   - Metadata: `customer_username`, `note`, `technician_id`, `technician_email`
   - Timestamps: `created_at`, `code_expires_at`, `activated_at`, `expires_at`, `ended_at`, `end_reason`
   - Binding & Auth: `app_device_id`, `gateway_ip`, `consent_at`, `app_token_hash`, `browser_token_hash`, `failed_attempts`
3. **`audit_events`**: `id`, `session_id (FK)`, `actor_type`, `actor_id`, `event_type`, `detail`, `created_at`

---

## 4. Existing Session Lifecycle

```
Admin creates session  ──►  Waiting (code_expires_at = +10m)
                                │
        POST /api/app/redeem    │  (reserves app_token_hash, stays Waiting)
                                ▼
        POST /api/app/consent   │  (sets gateway_ip, consent_at, expires_at = +30m)
                                ▼
                             Active  (relayEnabled is currently false)
                         ┌──────┴──────┐
   POST /api/app/end     │             │  POST /api/admin/sessions/:id/end
   or timeout/alarm      ▼             ▼
                      Expired        Ended
```

---

## 5. Missing Backend & Relay Capabilities

Per `worker/coordinator.ts`, `worker/index.ts`, and `README.md`, the following backend pieces are **not yet implemented**:

1. **Durable Object WebSocket Relay (`worker/coordinator.ts`):**
   - `SessionCoordinator.fetch` currently returns `501 Not implemented` for all paths other than `/health`.
   - Missing: WebSocket upgrade endpoints for the **customer app** (outbound persistent WSS tunnel) and **technician browser proxy**, per-session room/channel binding, heartbeat/disconnect revocation, and byte-forwarding telemetry.
2. **Server-Authoritative Customer Session Status Endpoint (`GET /api/app/session` or `/api/app/status`):**
   - Currently the customer app has no read endpoint to poll/fetch `status`, `expires_at`, `end_reason`, or technician connection state after app restart.
   - `/api/app/consent` returns `{ ok, relayEnabled, message }` without `expiresAt` or `relayUrl`.
   - **Impact on Flutter app:** The Flutter app computes local `expiresAt` from `activeSessionLimitSeconds` returned by `/api/app/redeem` and persists it in `FlutterSecureStorage` so countdown survives app restart, while documenting that true server-side status polling requires `GET /api/app/session` to be added in a backend task.
3. **Technician Browser-to-Router HTTP Proxy (`POST/ALL /api/admin/sessions/:id/open`):**
   - Intentionally returns `501` until the authenticated tunnel prototype, port restrictions (`80`/`443`), DNS-rebinding/SSRF protections, and header/cookie isolation are implemented.
4. **Rate Limiting / Attempt Lockout:**
   - `support_sessions.failed_attempts` exists in D1 but is not yet enforced on `/api/app/redeem`.

---

## 6. Flutter Integration Contract Summary

The Flutter customer app (`customer_app/`) integrates strictly against the verified endpoints above:

- Calls `GET /api/health`, `POST /api/app/redeem`, `POST /api/app/consent`, and `POST /api/app/end` using `Dio`.
- Never fakes a successful technician relay connection: if `consent.relayEnabled == false` (current deployed backend behavior), Step 3 (`Connecting to technician`) surfaces a clear, honest error (`"Secure relay is not enabled on the server yet..."`), cleans up the session via `/api/app/end` on cancel/retry, and **never** displays Screen 3 (`"Your ISP technician is securely connected to your router"`).
- Includes a full `RelayService` + `RouterProxyService` (strictly scoped to the detected/consented private gateway IP on ports `80`/`443`) ready to connect over WSS as soon as the backend returns `relayEnabled: true` and a `relayUrl` (and/or a future `GET /api/app/session` endpoint).
