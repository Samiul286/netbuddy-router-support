# NetBuddy Router Support — MVP starter

A new React + TypeScript admin console and Cloudflare Workers API based on the supplied PRD.

## What is implemented

- Responsive admin dashboard with session table, filters, search, status summaries and 5-second polling.
- Admin login using PBKDF2 password hashes and short-lived HMAC-signed JWTs.
- D1 schema for admins, support sessions and audit events.
- Single-use 6-digit support codes. Only a SHA-256 hash is persisted; plaintext is returned once at creation.
- Code expiry (10 minutes), active-session expiry capped at 30 minutes, and server-side expiry cleanup.
- App API skeleton for code redemption, explicit consent, private IPv4 gateway binding and customer session end.
- Technician session end and audit events.
- Durable Object coordinator stub.

## Important security boundary

**The browser-to-router relay is intentionally NOT implemented or enabled.** The `/api/admin/sessions/:id/open` endpoint returns HTTP 501. The Durable Object currently does not proxy traffic. Do not describe this starter as production-ready remote router access.

Before implementing the relay, prototype and test:
1. Authenticated outbound phone tunnel with short-lived per-session credentials.
2. Strict binding to the gateway supplied by the consented app session.
3. Allow only explicitly supported router web ports (normally 80/443) and reject redirects, DNS rebinding, IPv6/link-local/metadata targets and all other hosts.
4. Browser relay authorization on every request, with no URL-controlled upstream host.
5. Cookie/header isolation per session and immediate revocation on end/expiry/disconnect.
6. Long-lived WebSocket behavior and Durable Objects limits under real Cloudflare deployment.

Code redemption reserves the one-time code and stores a hash of the app credential while the session remains Waiting. Only after the app submits explicit consent and a private gateway does the API transition the session to Active. Active must not be interpreted as a live tunnel until the tunnel prototype is implemented.

## Requirements

- Node.js 20+
- Cloudflare account
- Wrangler CLI (installed through npm)
- Cloudflare D1 database

## Local setup

```bash
npm install
cp .dev.vars.example .dev.vars
# Edit .dev.vars and set a strong JWT_SECRET, ADMIN_EMAIL and ADMIN_PASSWORD.
npm run db:local
npm run dev
```

In a second terminal, run the Worker API:

```bash
npm run cf:dev
```

For local full-stack development, set `VITE_API_BASE=http://127.0.0.1:8787` in `.env.local` and configure `APP_ORIGIN` in `.dev.vars` to `http://localhost:5173,http://127.0.0.1:5173`.

The frontend dev server and Worker API are separate in local development. In production, Vite builds to `dist`, and Wrangler serves those static assets alongside the Worker.

## Cloudflare setup

1. Create a D1 database named `netbuddy-router-support`.
2. Copy its database ID into `wrangler.toml`.
3. Set production secrets:
   ```bash
   npx wrangler secret put JWT_SECRET
   npx wrangler secret put ADMIN_EMAIL
   npx wrangler secret put ADMIN_PASSWORD
   ```
4. Set `APP_ORIGIN` to the deployed dashboard origin in `wrangler.toml`.
5. Apply migrations:
   ```bash
   npm run db:remote
   ```
6. Build and deploy:
   ```bash
   npm run build
   npm run cf:deploy
   ```

On the first successful login, the Worker bootstraps the configured admin if the email does not already exist. Change the bootstrap password after first use by adding a proper admin password-rotation workflow before inviting more technicians.

## API overview

- `POST /api/auth/login` — `{ email, password }`
- `GET /api/admin/sessions` — authenticated session list
- `POST /api/admin/sessions` — `{ customerUsername?, note? }`; returns one-time `code`
- `GET /api/admin/sessions/:id` — authenticated session detail
- `POST /api/admin/sessions/:id/end` — end and revoke session credentials
- `POST /api/admin/sessions/:id/open` — intentionally returns 501 until relay prototype is approved
- `POST /api/app/redeem` — `{ code, deviceId? }`
- `POST /api/app/consent` — app bearer token + `{ consent: true, gatewayIp, deviceId? }`
- `POST /api/app/end` — app bearer token

## Current limitations / pre-production checklist

- Add durable rate limiting and code-attempt lockout (e.g. Durable Object keyed by IP + code/session); current `failed_attempts` column is reserved but not enforced.
- Add CSRF strategy if switching from bearer tokens to cookies, security headers, structured audit retention policy and admin password rotation.
- Add a proper state distinction for redeemed / consented / connected. Do not equate code redemption with tunnel readiness.
- App token refresh/reconnect protocol is not complete.
- Add automated tests for state transitions, code redemption races, rate limits, expiry, auth boundaries and gateway restrictions.
- Configure scheduled cleanup/alarms and operational monitoring.
- Verify current Cloudflare plan quotas and Durable Objects/WebSocket constraints before production.
- Never log codes, tokens, cookies or router credentials.
