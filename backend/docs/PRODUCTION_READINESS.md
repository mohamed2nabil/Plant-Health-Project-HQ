# Production Readiness Review — Plant Health Backend

**Version:** 1.0.0 · **Reviewed:** Phase 3 (2026-12-16) · **Scope:** `backend/` only
**Audience:** backend deployer / DevOps / integration owner

This document separates what has been **verified** in this repository from what is
**not yet tested or not implemented**. It intentionally does not introduce new features
or endpoints.

## 0. Verification status (read first)

| Area | Status |
|---|---|
| Automated test suite (Health, Assistant, Auth, Guest, Profile, Scans, DB/migrations) | **Verified:** `120 passed` |
| Fresh SQLite DB `alembic upgrade head` (+ idempotent re-run, downgrade/upgrade) | **Verified** |
| Persistence of users/scans/profile across Uvicorn stop + restart | **Verified** (temp SQLite DB) |
| Duplicate email rejection; cross-user scan isolation; guest 403s; expired token 401; auth/validation error shapes | **Verified** (automated + live server) |
| PostgreSQL **live** migration and CRUD | **NOT tested:** no PostgreSQL server/client/Docker in this environment (`psql`/`pg_isready` absent, `localhost:5432` unreachable). Only offline Alembic PostgreSQL SQL generation was checked (`alembic upgrade head --sql` with `postgresql+psycopg://...` produced PostgreSQL DDL using `PostgresqlImpl`). Re-verify on real PostgreSQL before production. |
| Flutter app connectivity / Android emulator / physical device | **NOT tested:** Flutter files were not modified; no app or device run was performed. |
| Real AI provider (`AI_PROVIDER=openai_compatible`) | **NOT tested** in this environment. Default is the deterministic local `mock` provider. |

## 1. Database: SQLite vs PostgreSQL

- **Local development default:** SQLite at `backend/plant_health.db`
  (`DATABASE_URL=sqlite:///./plant_health.db`). The file is gitignored (`*.db`).
- **Production recommendation:** managed PostgreSQL 14+ (or a properly backed-up
  self-hosted instance). The runtime dependency `psycopg[binary]>=3.2` and SQLAlchemy 2
  models/Alembic migration `0001_initial` are included and dialect-compatible in
  generated SQL, but must be validated live before production.

Setup example (placeholders only — use unique strong credentials, never commit them):

```sql
CREATE ROLE plant_health LOGIN PASSWORD '<strong-password>';
CREATE DATABASE plant_health OWNER plant_health;
```

Set in the server environment (not in source code or the mobile app):

```ini
DATABASE_URL=postgresql+psycopg://plant_health:<url-encoded-password>@<db-host>:5432/plant_health?sslmode=require
```

Apply migrations as a **release step** from `backend/`:

```powershell
$env:DATABASE_URL = "postgresql+psycopg://plant_health:<url-encoded-password>@<db-host>:5432/plant_health?sslmode=require"
.\.venv\Scripts\python.exe -m alembic upgrade head
.\.venv\Scripts\python.exe -m alembic current   # expect 0001_initial (head)
```

Operational notes:

- Apply migrations **before** starting the new app version; never rely on
  `Base.metadata.create_all` in production (only tests do that). The health check probes
  `SELECT 1` and does **not** verify that migrations are applied.
- URL-encode special characters in the database password (`@`, `:`, `/`, `#`, `%`).
- Use TLS to the database (`sslmode=require` or stricter as offered by the provider).
- Grant the app user only what it needs on its schema/database (connect, use schema,
  table DML, sequence usage for inserts). Run migrations with the same owner or a
  controlled migration role.
- Delete any local `plant_health.db` from deployment artifacts; it is development-only.
- **Backups (PostgreSQL):** enable automated daily snapshots + point-in-time recovery if
  the provider supports it; keep encrypted off-site backups; test a restore periodically.
  Example manual logical backup:
  ```powershell
  pg_dump "<connection-string>" --format=custom --file="plant_health_$(Get-Date -Format yyyyMMdd).dump"
  # restore into a new/empty database
  pg_restore --clean --if-exists --dbname="<target-connection-string>" plant_health_YYYYMMDD.dump
  ```
- **SQLite backups (if ever used beyond local dev):** stop writes or use the SQLite
  backup API / `.backup`; copying the file while WAL is active can be inconsistent.
- Data retention: `scan_records` stores client-sent scan results (crop, disease,
  confidence, optional local image-path reference and JSON `diagnosis_result`), linked to
  `users` with `ON DELETE CASCADE`; `guest_sessions` stores only UUID/timestamps and
  expires logically. Define retention/erasure policy for user PII (`full_name`, `email`)
  and scan history to match privacy obligations.

## 2. Environment variables

Read from process environment / `backend/.env` by `app/core/config.py`. Copy
`.env.example` only for local development; never commit a real `.env`, API keys,
`JWT_SECRET_KEY`, or production DB credentials.

| Variable | Default | Production guidance |
|---|---|---|
| `APP_NAME` / `APP_VERSION` | `Plant Health Backend` / `1.0.0` | Optional; shown in health/root responses |
| `ENVIRONMENT` | `development` | Set `production`; enables mandatory strong JWT secret check |
| `DEBUG` | `false` | Keep `false` |
| `HOST` / `PORT` | `0.0.0.0` / `8000` | App metadata; the actual bind address comes from the Uvicorn CLI. Behind a reverse proxy bind `127.0.0.1` and expose only 443 externally |
| `API_V1_PREFIX` | `/api/v1` | Keep default unless clients are updated |
| `CORS_ORIGINS` | `*` | **Restrict** to explicit trusted web origins (comma-separated). Wildcard keeps credentials disabled; mobile native HTTP is unaffected by CORS. Never use `*` with credentials in production |
| `LOG_LEVEL` | `INFO` | `INFO`/`WARNING`; avoid debug logging in production |
| `DATABASE_URL` | `sqlite:///./plant_health.db` | Set to `postgresql+psycopg://...?...sslmode=require`. Empty explicitly disables DB routes (`503`); never leave empty in production |
| `JWT_SECRET_KEY` | development placeholder | **Required**: random 32+ chars, stored in secret manager/env only. Generate: `python -c "import secrets; print(secrets.token_urlsafe(48))"`. `ENVIRONMENT=production` refuses to start with the placeholder or a secret shorter than 32 chars. Changing it invalidates all existing user/guest tokens |
| `JWT_ALGORITHM` | `HS256` | Keep HS256 (allowed: HS256/HS384/HS512) |
| `JWT_ACCESS_TOKEN_EXPIRE_MINUTES` | `60` | Positive integer; no refresh-token flow exists, so shorter values mean more frequent logins |
| `JWT_ISSUER` | `plant-health-backend` | Must stay stable across instances; changing invalidates existing tokens |
| `GUEST_SESSION_EXPIRE_HOURS` | `24` | Positive integer; guest DB row and JWT expiry aligned |
| `AI_PROVIDER` | `mock` | Production requires `openai_compatible` with a real key for generative answers; `mock` returns deterministic template guidance (labelled `"provider":"mock"`) |
| `AI_API_KEY` | unset | Server-side secret only; never embed in Flutter. If missing with `openai_compatible`, app logs a warning and falls back to `mock` |
| `AI_BASE_URL` | `https://api.openai.com/v1` | Upstream OpenAI-compatible endpoint |
| `AI_MODEL` | `gpt-4o-mini` | Model deployment name |
| `AI_TIMEOUT_SECONDS` | `30` | Client Flutter receive timeout should stay greater (e.g. 40 s) |
| `AI_MAX_TOKENS` | `800` | Cost/latency control |
| `AI_TEMPERATURE` | `0.3` | Determinism control |
| `RATE_LIMIT_REQUESTS` | `30` | Per client IP, per protected path, per window (in-memory per process) |
| `RATE_LIMIT_WINDOW_SECONDS` | `60` | Window length in seconds |
| `MAX_REQUEST_BYTES` | `262144` | 256 KiB cap checked via `Content-Length` on protected POST endpoints |

**Secrets:** store `JWT_SECRET_KEY`, `AI_API_KEY`, and database credentials in a secret
manager or deployment environment variables; restrict file permissions on `.env`;
never log tokens/keys/DB URLs (the app already omits them from responses/logs, but
proxy/access logs and request logging must also be configured not to capture bodies or
`Authorization` headers). Rotate any credential that was ever committed or shared.

## 3. HTTPS and network exposure

Local development may use HTTP on `0.0.0.0:8000` for a same-Wi-Fi phone with a scoped
Private-profile firewall rule (see `FLUTTER_INTEGRATION.md` §1). **Production must use
HTTPS:**

- Terminate TLS at a reverse proxy / load balancer / managed platform (Nginx, Caddy,
  Traefik, cloud LB/App Service). Run Uvicorn on loopback behind it:
  `uvicorn app.main:app --host 127.0.0.1 --port 8000 --workers 1` (see rate-limit note).
- Use a valid certificate (ACME/Let's Encrypt or managed certificate) with automatic
  renewal; redirect HTTP → HTTPS (keep port 80 only for ACME/redirect); enable HSTS;
  require TLS 1.2+.
- Do not expose PostgreSQL port (5432) or the Uvicorn port directly to the internet.
  Restrict inbound firewall/security-group rules to 443 (and 80 if needed).
- If using a proxy, ensure client IP is forwarded/trusted correctly (`--proxy-headers`
  with narrowly scoped `--forwarded-allow-ips`, or proxy-level rate limiting) so the
  in-app per-IP rate limiter sees real client IPs rather than the proxy IP. Do not trust
  arbitrary `X-Forwarded-For` from the internet.
- Example Nginx location (illustrative):
  ```nginx
  server {
    listen 443 ssl http2;
    server_name api.example.com;
    # ssl_certificate / ssl_certificate_key managed by your ACME client
    client_max_body_size 256k;
    location / {
      proxy_pass http://127.0.0.1:8000;
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-Proto $scheme;
      proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
      proxy_read_timeout 60s;
    }
  }
  ```
- Android release builds block cleartext HTTP by default; point release builds at
  `https://api.example.com`. Keep any local cleartext exception debug-only.
- `/docs` and `/openapi.json` are served publicly; if policy requires hiding them in
  production, block/restrict them at the proxy (no app-level toggle currently exists).

## 4. Authentication and account limitations

Verified behavior: Argon2id password hashing (memory 64 MiB, time cost 2, parallelism 2);
HS256 JWT validation of signature, algorithm, issuer, expiry and claims; account state
checked on every request (`is_active=false` → `403 ACCOUNT_DISABLED`, deleted user →
`401 INVALID_TOKEN`); guest sessions checked in DB; owner-scoped scan queries.

Not implemented / limitations to plan around:

- **No email verification.** Registration accepts any valid email format; emails are not
  proven owned by the user. `PUT /users/me` can change email immediately without
  verification. Do not use email as a verified identity claim in business logic.
- **No password reset flow.** Lost passwords currently have no self-service recovery.
  Password changes are not supported through the API (`PUT /users/me` rejects
  `password` with 422); an operator would need a controlled administrative process.
- **No refresh token and no server-side revocation/denylist.** Access tokens live for
  `JWT_ACCESS_TOKEN_EXPIRE_MINUTES` (default 60). Logout is client-side token deletion.
  Rotating `JWT_SECRET_KEY` is the only global invalidation mechanism. Disabling a user
  (`is_active=false` in DB) blocks access immediately; deleting a user invalidates
  tokens.
- **No account deletion endpoint** and no user self-service deactivation; handle data
  subject requests administratively against the database with care for cascades/backups.
- **No admin panel, roles, audit log, or MFA.**
- **Guest mode** creates unauthenticated temporary sessions; rate limits and edge/proxy
  limits are the main abuse controls.
- Tokens are returned in JSON bodies; ensure TLS everywhere and avoid logging them.
  Mobile clients should store them in OS secure storage (not required/implemented by
  backend).

## 5. Rate limiting, request-size limits, and abuse controls

- Current middleware applies **only** to `POST /api/v1/assistant/chat`,
  `POST /api/v1/auth/register`, `POST /api/v1/auth/login`, and `POST /api/v1/auth/guest`:
  per-IP, per-path fixed-window limit (default 30 requests / 60 s) and `413` body cap
  checked from `Content-Length` (262144 bytes default).
- The counters are **in process memory**. They reset on restart, are not shared across
  multiple Uvicorn workers/instances, and grow with distinct client keys. For production:
  - Run a **single worker** initially, or add proxy/gateway rate limiting, or plan a
    shared store (e.g. Redis) before horizontal scaling (not implemented; would be a
    separate task).
  - Add edge/WAF limits on all routes, especially `/auth/*` (credential stuffing/guest
    session spam), `/assistant/chat` (AI cost), and `/scans*` (currently **not**
    rate-limited by the app).
  - Enforce a server/proxy max body size in addition to the middleware (the middleware
    only checks `Content-Length`; chunked bodies without that header reach Pydantic and
    are validated, but proxy caps are still recommended).
- No CAPTCHA/bot protection; no alerting on repeated failed logins (generic
  `401 INVALID_CREDENTIALS` already avoids user enumeration on login, and duplicate
  registration returns `409` which can still reveal email existence—acceptable for
  current scope but worth noting).
- AI provider usage is billed externally when configured: monitor usage/spend and set
  provider-side quotas; the mock provider is free/local but not generative.

## 6. Application serving and operations

- Do **not** use `--reload` in production. Use HTTPS-only access; keep Python and
  dependencies patched (rebuild/upgrade virtualenv on a schedule).
- Health probes:
  - Liveness: `GET /api/v1/health/live` (process only) — use for container restart
    liveness.
  - Readiness: `GET /api/v1/health/ready` — returns 503 when the configured DB probe
    fails; does not call the AI provider. Note: `status: ok` does **not** prove
    migrations ran.
  - Overall: `GET /api/v1/health`.
- Logging: access/error logs should go to a managed log sink with retention; avoid
  request-body/header logging that could capture passwords/tokens. Alerts on `5xx`,
  readiness failures, DB storage/latency, assistant `502/504/429` rates.
- Time: server timestamps are UTC; keep host clock synced (NTP). JWT validation depends
  on correct clock.
- No built-in metrics/tracing endpoint; use proxy/platform metrics or add later.
- AI provider outage/cost controls: `/assistant/chat` returns client-safe `502/504/429`
  codes; the app must keep working offline with the on-device guide. Keep
  `AI_PROVIDER=mock` only for development/staging or explicitly disclose mock replies in
  UI (`data.provider` is exposed).
- Scanning/data: backend stores results only; no image bytes, inference, or file storage.
  No scan idempotency/duplicate detection exists (duplicate `POST /scans` creates
  duplicate rows). Flutter must implement the client-side queue/reconciliation strategy
  in `FLUTTER_INTEGRATION.md` §6.2.

## 7. Known product gaps (not implemented; require separate approval)

1. **No endpoint to list farming types.** The only seeded active value is `mixed_crops`
   (`Mixed Crops (محاصيل متنوعة)`). Clients currently hardcode it / use
   `farming_type_label`. Proposed minimal `GET /api/v1/farming-types` (public, active
   rows only) is documented in `FLUTTER_INTEGRATION.md` §3.3 — **not implemented**.
2. No refresh-token endpoint, password reset, email verification, logout/revocation
   endpoint, or account deletion (see §4).
3. No scan deduplication/idempotency key on the server; no bulk upload endpoint.
4. No server-side image upload or inference (by design; detection stays on-device).
5. Rate limiting only on four POST routes and in-memory only.
6. No PostgreSQL live integration test in CI yet; all automated DB tests use temporary
   SQLite.

## 8. Production deployment checklist

- [ ] Provision PostgreSQL with TLS, backups + tested restore, least-privilege app role.
- [ ] Create fresh database and run `alembic upgrade head`; confirm `alembic current` is
      `0001_initial` (head). Test this path on a real PostgreSQL server before go-live.
- [ ] Set `ENVIRONMENT=production`, strong unique `JWT_SECRET_KEY` (32+ random chars),
      production `DATABASE_URL`, restricted `CORS_ORIGINS`, `AI_PROVIDER`/`AI_API_KEY`
      as appropriate; keep secrets out of Git and images.
- [ ] Terminate TLS at a reverse proxy/LB; bind Uvicorn to loopback; expose only 443
      (and 80 for redirect/ACME). Set body-size/timeouts and rate limits at the edge.
- [ ] Run without `--reload`; single worker unless rate limiting is moved to the edge or
      a shared store is added.
- [ ] Verify `/api/v1/health/live`, `/api/v1/health/ready` (`database: ok`), root/docs
      policy, and a smoke run of register → login → profile → guest → scan CRUD →
      assistant using non-production test accounts.
- [ ] Verify Android release app points to `https://` base URL with no cleartext
      exception; verify emulator/physical-device connectivity from the Flutter project.
- [ ] Configure log aggregation, alerts, backup monitoring, and a JWT secret rotation /
      incident response procedure (rotating logs everyone out).
- [ ] Review privacy/retention for names, emails, and scan history; document the absence
      of email verification/password reset for support processes.
- [ ] Remove local `plant_health.db`/development `.env` and any real credentials from
      build artifacts; ensure no secrets are committed.
