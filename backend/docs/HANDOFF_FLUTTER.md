# Plant Health Backend — Flutter Handoff Package (Phase 3 Final)

**Audience:** Flutter integration team · **Backend version:** 1.0.0 · **API prefix:** `/api/v1`
**Verified:** Phase 3 (2026-12-16) · **Backend-only work:** no Flutter or TFLite files were modified.

**Document map (no source inspection required):**

- [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md) — complete endpoint contract:
  methods, paths, headers, exact request/response fields, validation limits, envelopes,
  status codes, error codes, token expiry behavior.
- [`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md) — registration mapping, farming-type
  gap, mobile network/firewall setup, offline/online behavior, duplicate-safe sync
  strategy, suggested Dart client.
- [`API_EXAMPLES.md`](API_EXAMPLES.md) — copy-paste PowerShell/curl examples with verified
  JSON responses for every endpoint.
- [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md) — PostgreSQL, environment/secrets,
  HTTPS, backups, rate limiting, CORS, and account/auth limitations.
- [`PlantHealth_Backend.postman_collection.json`](PlantHealth_Backend.postman_collection.json)
  + [`PlantHealth_Local.postman_environment.json`](PlantHealth_Local.postman_environment.json)
  — importable Phase 3 Postman collection covering all endpoints (31 requests) with
  auto token extraction and validation tests. The earlier assistant-only collection in
  `backend/postman/` is preserved unchanged.
- Also: [`AUTHENTICATION_API.md`](AUTHENTICATION_API.md),
  [`DATABASE_SETUP.md`](DATABASE_SETUP.md), [`BACKEND_DATABASE_PLAN.md`](BACKEND_DATABASE_PLAN.md),
  [`FIGMA_INSPECTION_CHECKLIST.md`](FIGMA_INSPECTION_CHECKLIST.md),
  [`FIGMA_COMPARISON_REPORT.md`](FIGMA_COMPARISON_REPORT.md).

> ⚠️ **Provider status (read first):** the backend runs with `AI_PROVIDER=mock` by default.
> Responses therefore say `"provider": "mock"` and are deterministic, template-based
> guidance generated locally — **this is not a real generative-AI integration**, and no
> internet or API key is needed to develop against it. To use a real provider later,
> only the backend `.env` changes (§10); the Flutter contract does not change.
> On-device plant detection (TFLite), diagnosis reports, disease guides, and local scan
> history stay **100% local** in the app. The backend adds online services only: AI
> assistant, optional account/guest auth, profile, and optional cloud scan-history sync.

---

## 0. Verification status (what is verified vs. not tested)

| Item | Result |
|---|---|
| Automated tests (`pytest -q`) | **Verified: 158 passed** (isolated SQLite + mock provider; 1 Starlette deprecation warning) |
| Fresh SQLite migrations | **Verified:** `alembic upgrade head` on new temp DB files twice (idempotent), schema/tables/indexes/seed checked, downgrade/upgrade tested in tests |
| Persistence across backend restart | **Verified:** live Uvicorn started twice on a temp SQLite DB; registered user, profile update, and scan record survived full stop/restart; login and token validation still worked after restart |
| Duplicate email rejection | **Verified:** 409 `EMAIL_ALREADY_REGISTERED` (case/whitespace-insensitive) before and after restart |
| Cross-user scan isolation (IDOR) | **Verified:** second user GET/DELETE of first user's scan → 404 `SCAN_NOT_FOUND`; list is empty for second user; owner still has scan |
| Expired token rejection | **Verified:** crafted expired valid-signature JWT → 401 `TOKEN_EXPIRED` + `WWW-Authenticate: Bearer` (also covered by tests) |
| Guest blocked from private records | **Verified:** guest `/auth/me` 200; `/users/me` and all `/scans*` → 403 `REGISTERED_ACCOUNT_REQUIRED` |
| Live endpoint smoke run (all routes, error cases, exact JSON) | **Verified** against running app; examples in `API_EXAMPLES.md`/`FLUTTER_API_CONTRACT.md` captured from actual responses |
| PostgreSQL **live** migration/CRUD | **NOT tested:** no `psql`/`pg_isready`/Docker/PostgreSQL service, `localhost:5432` unreachable. Only offline `alembic upgrade head --sql` for the PostgreSQL `psycopg` dialect generated PostgreSQL DDL. Must be validated on a real PostgreSQL instance before production. |
| Flutter app / emulator / physical device connectivity | **NOT tested:** no Flutter code or device run was performed. Flutter team must verify. |
| Real AI provider | **NOT tested** in this phase; `mock` is default. |

## 1. Run the backend locally (exact commands)

Prerequisites: Python 3.10+. From the repository's `backend/` folder:

**Windows (PowerShell):**
```powershell
cd "C:\Users\MAHDI\Documents\Default Project\backend"

# First-time setup only
if (-not (Test-Path .\.venv\Scripts\python.exe)) { python -m venv .venv }
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
if (-not (Test-Path .\.env)) { Copy-Item .env.example .env }

# Apply database migrations (default SQLite: sqlite:///./plant_health.db)
.\.venv\Scripts\python.exe -m alembic upgrade head

# Start bound to all interfaces so emulator/phone on the LAN can reach it
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

For development auto-reload add `--reload` (do not use `--reload` in production).
No `.env` edits are required for local development (`AI_PROVIDER=mock`,
`DATABASE_URL=sqlite:///./plant_health.db` are defaults).

**macOS / Linux:**
```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env
python -m alembic upgrade head
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Verify it is up (on the PC):
```powershell
curl.exe http://127.0.0.1:8000/api/v1/health/live
curl.exe http://127.0.0.1:8000/api/v1/health/ready
```
Health should show `"database": {"status": "ok"}` after migrations.

Swagger UI: `http://127.0.0.1:8000/docs` · OpenAPI JSON: `http://127.0.0.1:8000/openapi.json`

Run tests (offline, temporary SQLite, no credentials):
```powershell
$env:PYTHONIOENCODING='utf-8'
.\.venv\Scripts\python.exe -m pytest -q   # 158 passed
```

## 2. Mobile connectivity (emulator, physical device, firewall)

### 2.1 Base URLs for Flutter

| Environment | Base URL |
|---|---|
| **Android emulator (AVD)** | **`http://10.0.2.2:8000`** (special alias for host PC loopback) |
| iOS simulator / Windows desktop / local web | `http://127.0.0.1:8000` |
| **Physical Android/iOS device on same Wi-Fi** | **`http://<PC-LAN-IP>:8000`** — on the dev PC used for this handoff: **`http://192.168.1.2:8000`** (DHCP may change it; re-check with `ipconfig`) |
| Production | `https://<your-domain>` (HTTPS required) |

The API prefix `/api/v1` is appended by the client (full health URL:
`http://<base>/api/v1/health/live`). Inject the base URL (e.g.
`--dart-define=API_BASE_URL=http://10.0.2.2:8000`) instead of hardcoding per build.

Find the current LAN IPv4 on Windows:
```powershell
ipconfig
# Look under the active Wi-Fi/Ethernet adapter for "IPv4 Address"
# Or:
Get-NetIPConfiguration |
  Where-Object { $_.IPv4DefaultGateway -ne $null -and $_.NetAdapter.Status -eq 'Up' } |
  ForEach-Object { "$($_.InterfaceAlias): $($_.IPv4Address.IPAddress)" }
```
On this handoff machine: Wi-Fi `192.168.1.2`, gateway `192.168.1.1`.

### 2.2 Windows Firewall (manual, scoped, reversible — never disable the firewall)

The backend does **not** modify firewall rules automatically. On a trusted **Private**
network, in an **Administrator PowerShell**, add an inbound allow rule scoped to the
Private profile and local subnet only:

```powershell
New-NetFirewallRule `
  -DisplayName "Plant Health Backend (Local Dev TCP 8000)" `
  -Direction Inbound `
  -Action Allow `
  -Protocol TCP `
  -LocalPort 8000 `
  -Profile Private `
  -RemoteAddress LocalSubnet
```

Check / remove the rule:
```powershell
Get-NetFirewallRule -DisplayName "Plant Health Backend (Local Dev TCP 8000)" |
  Format-Table DisplayName, Enabled, Direction, Action, Profile
# Later, when done:
Remove-NetFirewallRule -DisplayName "Plant Health Backend (Local Dev TCP 8000)"
```

- Ensure the Wi-Fi/Ethernet network profile is **Private** (Settings → Network &
  Internet → adapter properties → Network profile type → Private). On Public networks
  the Private-profile rule will not apply — do not disable the firewall or expose the
  dev server publicly / configure router port forwarding for it.
- Do **not** disable Windows Defender Firewall.

### 2.3 Same-Wi-Fi API test from a phone/emulator

1. Start backend with `--host 0.0.0.0 --port 8000` (§1) and keep it running.
2. On the PC confirm binding and LAN reachability:
   ```powershell
   Get-NetTCPConnection -LocalPort 8000 -State Listen |
     Select-Object LocalAddress, LocalPort, State, OwningProcess
   # Expect LocalAddress 0.0.0.0 (or ::), not only 127.0.0.1
   curl.exe http://192.168.1.2:8000/api/v1/health/live
   ```
3. On the phone (same Wi-Fi, not mobile data/VPN), open a browser to
   `http://192.168.1.2:8000/api/v1/health/live` → expect JSON with `"status":"ok"`;
   `http://192.168.1.2:8000/docs` → Swagger UI.
4. Android emulator: `http://10.0.2.2:8000/api/v1/health/live`.
5. Set the Flutter `baseUrl` accordingly.

If unreachable, check in order: same network; PC and phone on same subnet; network
profile Private; firewall rule exists/enabled for Private+LocalSubnet; Uvicorn bound to
`0.0.0.0`; LAN-IP curl works on the PC; router/AP client isolation disabled; `http://`
(not `https://`) for local dev; Android cleartext policy (below). Uvicorn console logs
each request, showing whether traffic arrives.

**Android cleartext HTTP:** release Android builds block cleartext by default. For local
development only, add a **debug-only** cleartext exception (e.g. debug manifest /
`network_security_config.xml` allowing `10.0.2.2` and the PC LAN IP). Never enable
cleartext globally for release/production; use HTTPS there.

**HTTPS in production:** terminate TLS at a reverse proxy (Caddy/Nginx/Traefik) or
managed platform; bind Uvicorn to loopback behind it; valid cert (ACME/managed),
HTTP→HTTPS redirect, HSTS, TLS 1.2+, expose only 443; set `ENVIRONMENT=production` and
a strong `JWT_SECRET_KEY`. See [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md).

## 3. Endpoints (complete list — there are no others)

| Method | Path | Auth | Success | Purpose |
|---|---|---|---|---|
| GET | `/api/v1/health/live` | Public | 200 | Liveness only |
| GET | `/api/v1/health` | Public | 200 | Overall status + `checks` (`api`, `database`, `ai_provider`); 200 even when degraded |
| GET | `/api/v1/health/ready` | Public | 200 / 503 | Readiness; 503 when configured DB unavailable |
| GET | `/api/v1/farming-types` | Public | 200 | List active farming types (`mixed_crops`, `fruits`, `vegetables`, `field_crops`) |
| POST | `/api/v1/auth/register` | Public + rate limit | 201 | Create account; returns JWT + `UserData` |
| POST | `/api/v1/auth/login` | Public + rate limit | 200 | Email/password login; returns JWT + `UserData` |
| GET | `/api/v1/auth/me` | User **or** guest Bearer | 200 | Current user or guest session info/limits |
| POST | `/api/v1/auth/guest` | Public + rate limit | 201 | Create temporary guest session/token (no body) |
| GET | `/api/v1/users/me` | Registered user | 200 | Own profile (guest → 403) |
| PUT | `/api/v1/users/me` | Registered user | 200 | Update `full_name`, `email`, `farming_type` (all optional) |
| POST | `/api/v1/scans` | Registered user | 201 | Save client-produced scan result |
| GET | `/api/v1/scans` | Registered user | 200 | List/filter own scans newest-first |
| GET | `/api/v1/scans/{scan_id}` | Owner (registered) | 200 | Own scan; missing/foreign → 404 |
| DELETE | `/api/v1/scans/{scan_id}` | Owner (registered) | 200 | Delete own scan; missing/foreign → 404 |
| POST | `/api/v1/assistant/chat` | Registered user + rate limit | 200 | AI Plant Assistant (persisted; guest → 403; see [`CHAT_API.md`](CHAT_API.md)) |
| POST | `/api/v1/assistant/sessions` | Registered user | 201 | Create persistent chat session |
| GET | `/api/v1/assistant/sessions` | Registered user | 200 | List own chat sessions |
| GET | `/api/v1/assistant/sessions/{session_id}` | Owner (registered) | 200 | Own chat session; missing/foreign → 404 |
| GET | `/api/v1/assistant/sessions/{session_id}/messages` | Owner (registered) | 200 | Own session message history |
| DELETE | `/api/v1/assistant/sessions/{session_id}` | Owner (registered) | 200 | Delete own chat session and cascade messages |
| GET | `/`, `/docs`, `/openapi.json` | Public | 200 | Service info / Swagger / OpenAPI (dev aids) |

**No image upload or inference endpoint exists** (detection stays on-device). **No
refresh/revoke/delete-account endpoints exist.**

### 3.1 Envelopes, errors, and token expiry (summary)

Success: `{"success": true, "data": ...}`. Error:
`{"success": false, "error": {"code": "...", "message": "...", "details"?: [...]}}`.
Validation errors add `details[]` entries with **only** `loc`, `msg`, `type` (`loc` is
dot-joined, e.g. `"body.confidence"`, `"query.date_from"`, or `"body"` for password
mismatch); input values are never echoed. Health endpoints are the only ones without
these envelopes. All timestamps are UTC ISO-8601 ending in `Z`.

| HTTP | `error.code` | Cause |
|---|---|---|
| 401 | `NOT_AUTHENTICATED` | Missing/empty/non-Bearer `Authorization` header |
| 401 | `INVALID_TOKEN` | Malformed/tampered/wrong-secret/issuer/claims, inconsistent role, deleted user, missing guest session |
| 401 | `TOKEN_EXPIRED` | JWT `exp` passed or guest session `expires_at` passed |
| 401 | `INVALID_CREDENTIALS` | Wrong email or password on login (identical generic response) |
| 403 | `ACCOUNT_DISABLED` | Inactive account with valid token/credentials |
| 403 | `REGISTERED_ACCOUNT_REQUIRED` | Guest token on `/users/me` or `/scans*` |
| 404 | `SCAN_NOT_FOUND` | Scan missing **or** owned by another user (same body) |
| 404 / 405 | `NOT_FOUND` / `METHOD_NOT_ALLOWED` | Unknown route / unsupported method |
| 409 | `EMAIL_ALREADY_REGISTERED` | Duplicate email on register or profile update |
| 413 | `REQUEST_TOO_LARGE` | Body > `MAX_REQUEST_BYTES` (262144 default) on protected POST routes |
| 422 | `VALIDATION_ERROR` | Pydantic validation failure (`details[]`) |
| 422 | `INVALID_FARMING_TYPE` | Unknown/inactive farming type |
| 429 | `RATE_LIMITED` | Per-IP/per-path limit exceeded on assistant/auth POSTs; includes `Retry-After` |
| 429 / 502 / 504 | `AI_PROVIDER_RATE_LIMITED`, `AI_PROVIDER_UNAVAILABLE`, `AI_PROVIDER_AUTH_FAILED`, `AI_PROVIDER_MALFORMED_RESPONSE`, `AI_PROVIDER_TIMEOUT` | Upstream assistant provider failures (only when using a real provider) |
| 503 | `DATABASE_NOT_CONFIGURED` | `DATABASE_URL` explicitly empty on DB-backed routes |
| 500 | `INTERNAL_ERROR` | Unexpected server error (generic message only) |

- `401` responses include `WWW-Authenticate: Bearer`.
- **User token:** JWT HS256 signed with server `JWT_SECRET_KEY`, claims `sub` (user id),
  `role: "user"`, `type: "user"`, `iss`, `iat`, `exp`, `jti`; default lifetime 60 min
  (`JWT_ACCESS_TOKEN_EXPIRE_MINUTES`). Response includes `expires_in` (seconds) and
  `expires_at` (UTC).
- **Guest token:** `role: "guest"`, `type: "guest"`, `sub` = guest session UUID; lifetime
  24 h (`GUEST_SESSION_EXPIRE_HOURS`), aligned with the `guest_sessions` row checked on
  every request.
- **No refresh token, no server-side revocation/denylist.** Expired/invalid tokens must
  be discarded; login again / request new guest session. Disabling a user blocks
  unexpired tokens immediately; deleting a user invalidates tokens.
- Rate limiting/body cap apply only to `POST /assistant/chat`, `/auth/register`,
  `/auth/login`, `/auth/guest` (default 30 req/60 s per IP per path; in-memory per
  process). There is no app rate limit on `/scans*`.
- Full per-endpoint fields and examples: [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md).

## 4. Registration, login, guest, profile

### 4.1 Registration field mapping (`POST /api/v1/auth/register`)

| UI field | JSON field | Required | Rules |
|---|---|---|---|
| Full Name | `full_name` | yes | Trimmed/cleaned; 2–120 chars after cleaning; whitespace-only rejected |
| Email Address | `email` | yes | Valid email; trimmed; stored lowercase; unique case-insensitively; duplicate → 409 |
| Farming Type | `farming_type` | no | Default `mixed_crops` if omitted/null/blank; must match an active type (see §4.2); invalid → 422 `INVALID_FARMING_TYPE` |
| Password | `password` | yes | 8–128 chars; Argon2id hashed server-side; never returned/logged |
| Confirm Password | `confirm_password` | yes | Must exactly equal `password`; mismatch → 422 `VALIDATION_ERROR` with `loc: "body"` |

Unknown fields are rejected with 422 (`extra="forbid"`). Registration logs the user in:
`201` returns `data.access_token`, `token_type: "bearer"`, `expires_in`, `expires_at`,
and `data.user` (`id`, `principal_type: "user"`, `full_name`, `email`, `farming_type`,
`farming_type_label`, `is_active`, `created_at`, `updated_at`). No password/hash fields
are ever returned.

Example request:
```json
{
  "full_name": "Amina Farmer",
  "email": "amina@example.com",
  "farming_type": "mixed_crops",
  "password": "StrongPass123!",
  "confirm_password": "StrongPass123!"
}
```

`POST /auth/login` body `{"email": "...", "password": "..."}` → `200` with the same
`data` shape. Wrong email/password → generic `401 INVALID_CREDENTIALS`. Disabled account
→ `403 ACCOUNT_DISABLED`.

### 4.2 Accepted farming types and `GET /api/v1/farming-types`

Four farming types are seeded in `farming_types` (matching Flutter's registration options):

| Canonical code | `name_en` | `name_ar` | `farming_type_label` |
|---|---|---|---|
| `mixed_crops` | `Mixed Crops` | `محاصيل متنوعة` | `Mixed Crops (محاصيل متنوعة)` |
| `fruits` | `Fruits` | `فواكه وبساتين` | `Fruits (فواكه وبساتين)` |
| `vegetables` | `Vegetables` | `خضروات` | `Vegetables (خضروات)` |
| `field_crops` | `Field Crops` | `محاصيل حقلية` | `Field Crops (محاصيل حقلية)` |

Accepted values for `farming_type` (trimmed, case-insensitive — matched against active
`farming_types` rows by canonical `code`, `name_en`, `name_ar`, `"EN (AR)"` label, or
UI alias `Fruits & Orchards`): stored canonical value is always the row's `code`.
`mixed_crops` is the registration default when omitted/null/blank. On `PUT /users/me`,
omitted keeps current; blank/invalid → 422.

Public `GET /api/v1/farming-types` returns all active farming types in
`{"success": true, "data": {"items": [...]}}` order without requiring auth.

### 4.3 Guest mode and profile

- `POST /api/v1/auth/guest` (no body, no auth) → `201`:
  `principal_type: "guest"`, `access_token`, `token_type: "bearer"`, `expires_in`,
  `expires_at`, `session_id` (UUID), `limits` (four exact human-readable strings — see
  contract §2.3).
- `GET /api/v1/auth/me`: user token → `UserData`; guest token → `{principal_type:
  "guest", session_id, created_at, expires_at, limits}`.
- `GET /api/v1/users/me` → `UserData`; `PUT /api/v1/users/me` accepts any subset of
  `full_name` (2–120), `email` (valid, normalized, unique; duplicate → 409),
  `farming_type` (active type); empty `{}` is valid; unknown fields including `password`
  → 422. Returns updated `UserData` (`created_at` unchanged, `updated_at` changes).
- Guest token on `/users/me` (GET/PUT) and every `/scans*` route → `403
  REGISTERED_ACCOUNT_REQUIRED` (`"A registered account is required for this action."`).
- Guests can always use **all local offline functionality with no token at all**.
- Store tokens in platform secure storage (e.g. `flutter_secure_storage`, not added by
  this backend task), never log them, clear on 401/403-disabled, keep user and guest
  tokens separate.

## 5. Cloud scan history (registered users only)

The app runs TFLite inference locally; the backend only stores the result fields sent.
No image upload, no server-side inference, no file storage. Ownership always comes from
the JWT; sending `user_id` (or any unknown field) → 422.

`POST /api/v1/scans` request fields:

| Field | Type | Required | Rules |
|---|---|---|---|
| `crop_name` | string | yes | Trimmed/cleaned; 1–80 chars |
| `disease_name` | string | yes | Trimmed/cleaned; 1–120 chars (may be `"healthy"`) |
| `confidence` | number | yes | `0.0`–`1.0` inclusive |
| `image_path` | string \| null | no | Max 1024; reference string only; blank → null |
| `diagnosis_result` | any JSON | no | Defaults to `{}`; explicit `null` → `{}`; recommended object |

`ScanData` response fields: `id`, `user_id`, `crop_name`, `disease_name`, `confidence`,
`image_path`, `diagnosis_result`, `created_at` (server UTC).

Examples:
```json
{
  "crop_name": "Tomato",
  "disease_name": "Early Blight",
  "confidence": 0.84,
  "image_path": "/local/scans/leaf1.jpg",
  "diagnosis_result": {
    "disease_id": "tomato_early_blight",
    "client_scan_id": "local-uuid-001",
    "top_predictions": [
      {"disease": "Early Blight", "confidence": 0.84},
      {"disease": "Septoria Leaf Spot", "confidence": 0.11}
    ]
  }
}
```

- `GET /api/v1/scans` query params: `crop` (case-insensitive exact match, max 80),
  `date_from`/`date_to` (ISO-8601; `YYYY-MM-DD` covers whole UTC day inclusively; naive
  datetimes assumed UTC; `date_from > date_to` → 422), `limit` (1–100, default 20),
  `offset` (≥ 0, default 0). Hidden aliases accepted: `from_date`, `start_date`,
  `to_date`, `end_date`, `date` (exact day). Response `data`:
  `{items: [ScanData...], total, limit, offset}`; newest first (`created_at DESC`,
  `id DESC`); only own items.
- `GET /api/v1/scans/{scan_id}` → `ScanData` or `404 SCAN_NOT_FOUND` (missing or foreign
  scan, same response). Non-integer ID → 422.
- `DELETE /api/v1/scans/{scan_id}` → `{"success": true, "data": {"deleted": true, "id": <id>}}`
  or `404 SCAN_NOT_FOUND` (missing or foreign). No rate limit currently.
- **No server-side idempotency/deduplication:** two identical `POST /scans` calls create
  two rows. Recommended client-side duplicate-safe sync (not implemented in Flutter) is
  specified in [`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md) §6.2: local SQLite is
  source of truth; add `sync_status`/`cloud_id`/stable `client_scan_id`; send
  `client_scan_id` inside `diagnosis_result`; mark synced only after `201`; on ambiguous
  timeout reconcile via `GET /scans` before re-posting; serialize per user.

## 6. AI Assistant (`POST /api/v1/assistant/chat`, registered user JWT required; see [`CHAT_API.md`](CHAT_API.md))

### 6.1 Schemas

Request:

| Field | Type | Required | Constraints |
|---|---|---|---|
| `message` | string | **yes** | 1–2000 chars; whitespace-only rejected; trimmed/control chars stripped |
| `language` | `"en" \| "ar" \| "bn" \| "ur"` \| null | no | Omit/null → auto-detect from script (Arabic→`ar`, Bengali→`bn`, else `en`) |
| `context` | object \| null | no | Optional diagnosis context (below) |
| `conversation_history` | array | no (default `[]`) | max 20 items of `{role: "user"\|"assistant", content: 1–2000 chars}` |

`context` fields (unknown fields rejected): `crop` ≤ 80; `disease` ≤ 120; `disease_id`
≤ 120; `confidence` 0.0–1.0; `top_predictions` max 3 of
`{disease: required 1–120, disease_id?: ≤120, confidence?: 0.0–1.0}`.

Global: unknown JSON fields anywhere → `422 VALIDATION_ERROR`; request body > 256 KiB →
`413 REQUEST_TOO_LARGE`; rate limit default 30/min/IP → `429 RATE_LIMITED` +
`Retry-After`.

Response `200`:
```json
{
  "success": true,
  "data": {
    "reply": "string",
    "language": "en | ar | bn | ur (language actually used)",
    "provider": "mock | openai_compatible",
    "suggested_questions": ["string", "..."]
  }
}
```

### 6.2 Verbatim examples (captured from running mock backend)

**English with diagnosis context + Top‑3** — request:
```json
{
  "message": "Explain this diagnosis in simple language. Should I remove the spotted leaves?",
  "language": "en",
  "context": {
    "crop": "Tomato",
    "disease": "Early Blight",
    "disease_id": "tomato_early_blight",
    "confidence": 0.84,
    "top_predictions": [
      { "disease": "Early Blight", "confidence": 0.84 },
      { "disease": "Septoria Leaf Spot", "confidence": 0.11 },
      { "disease": "Target Spot", "confidence": 0.03 }
    ]
  },
  "conversation_history": []
}
```
Response `200`:
```json
{
  "success": true,
  "data": {
    "reply": "Based on the preliminary on-device visual match (confidence 84%), your Tomato may be affected by \"Early Blight\". A practical plan:\n1) Confirm in the field: look for the symptoms described on the disease page (spots, lesions, wilting, or discoloration) and check neighboring plants.\n2) Cultural steps: remove and destroy heavily infected leaves (do not compost them), avoid wetting the foliage when watering, improve airflow/pruning, and clean tools between plants.\n3) Biological/low-risk options: neem-based or microbial products sold locally for this disease may help slow spread when applied early.\n4) Chemical control: only if needed, use a fungicide/bactericide registered locally for Tomato and this disease, strictly following the label dose, safety intervals, and protective equipment.\n5) Prevention next season: rotate crops, use certified seed/seedlings, space plants well, and monitor weekly so problems are caught early.\nIf the disease spreads fast or you are unsure, take samples to a local agriculture expert before spraying.\nOther preliminary visual matches: Septoria Leaf Spot (11%), Target Spot (3%). These are model predictions, not confirmed diagnoses.",
    "language": "en",
    "provider": "mock",
    "suggested_questions": [
      "What causes it?",
      "How can I prevent it?",
      "What symptoms should I look for?"
    ]
  }
}
```

**Arabic with diagnosis context** — request:
```json
{
  "message": "اشرح لي هذا التشخيص بلغة بسيطة. هل أزيل الأوراق المبقعة؟",
  "language": "ar",
  "context": {
    "crop": "Tomato",
    "disease": "Early Blight",
    "confidence": 0.84,
    "top_predictions": [
      { "disease": "Early Blight", "confidence": 0.84 },
      { "disease": "Septoria Leaf Spot", "confidence": 0.11 }
    ]
  }
}
```
Response `200`:
```json
{
  "success": true,
  "data": {
    "reply": "بناءً على الفحص المحلي على الجهاز (الثقة 84%)، يبدو أن Tomato مصاب بـ«Early Blight». إليك خطة عملية:\n١) تحقّق في الحقل: ابحث عن الأعراض المذكورة في صفحة المرض (بقع أو آفات أو ذبول أو تغيّر لون) وافحص النباتات المجاورة.\n٢) إجراءات زراعية: أزل الأوراق شديدة الإصابة وأتلفها (لا تضعها في السماد)، وتجنّب تبليل الأوراق عند الري، وحسّن التهوية والتقليم، ونظّف الأدوات بين النباتات.\n٣) خيارات بيولوجية منخفضة المخاطر: منتجات النيم أو المنتجات الميكروبية المتوفرة محليًا لهذا المرض قد تساعد في إبطاء الانتشار عند استخدامها مبكرًا.\n٤) المكافحة الكيميائية: عند الحاجة فقط، استخدم مبيدًا فطريًا أو بكتيريًا مسجلًا محليًا لهذا المحصول والمرض، مع الالتزام الصارم بتعليمات الملصق (الجرعة، فترة الأمان قبل الحصاد، ومعدات الوقاية).\n٥) الوقاية في الموسم القادم: تدوير المحاصيل، واستخدام بذور/شتول معتمدة، ومسافات زراعة مناسبة، ومراقبة أسبوعية للاكتشاف المبكر.\nإذا انتشر المرض بسرعة أو لم تكن متأكدًا، خذ عينات إلى خبير زراعي محلي قبل الرش.\nتطابقات بصرية أولية أخرى: Septoria Leaf Spot (11%). هذه تنبؤات نموذج وليست تشخيصات مؤكدة.",
    "language": "ar",
    "provider": "mock",
    "suggested_questions": [
      "ما أسباب هذا المرض؟",
      "كيف يمكنني الوقاية منه؟",
      "ما الأعراض التي أبحث عنها؟"
    ]
  }
}
```

Omitting `language` works (script auto-detection); sending the UI language explicitly is
recommended for consistent follow-ups. Minimal backward-compatible request
`{"message": "Hello", "language": "en"}` returns a reply plus general
`suggested_questions` (verified; see `API_EXAMPLES.md` §6).

### 6.3 Top‑3, suggested questions, and failure handling

- **Top‑3 mapping:** from model predictions (highest first, do not re-sort), split each
  label like `Tomato___Early_Blight` on `___` → `crop` (underscores→spaces) and
  `disease`; build `top_predictions: [{disease, confidence}, ...]` (include `disease_id`
  only if stable normalized id exists). Set top-level `context.crop/disease/confidence`
  (and `disease_id` if available) from the first prediction. Max 3; omit if only one.
  Do **not** restrict to the Figma “Version 1” 4 crops/19 classes subset — the shipped
  model has 67 classes over 16 crops and the backend accepts any strings in range.
- **Suggested questions:** render `data.suggested_questions` as tappable chips (never
  hardcode texts). On tap send chip text as next `message` with the same `context`, and
  append previous user/assistant turns to `conversation_history`; cap at last 20 turns.
- **Errors:** `422` developer payload error; `413` trim history/message; `429
  RATE_LIMITED` respect `Retry-After`; `429 AI_PROVIDER_RATE_LIMITED` busy; `502
  AI_PROVIDER_UNAVAILABLE`/`AI_PROVIDER_AUTH_FAILED`/`AI_PROVIDER_MALFORMED_RESPONSE`
  or `504 AI_PROVIDER_TIMEOUT` → show offline guide + retry; socket/DNS/timeout →
  offline card. Keep built-in `DiseaseInfo` visible beneath the assistant and never lose
  scan results. Client timeouts: connect ~10 s, receive ≥ 40 s (server provider timeout
  default 30 s).
- Replies frame predictions as preliminary visual matches, chemical advice as general
  (“follow the local label; consult a local expert”). Show the disclaimer that AI
  responses are informational and not a certified diagnosis.

## 7. Offline / online behavior and sync (summary)

Local TFLite detection, local SQLite history (`ScanRecord`), disease guides, and Explore
content must keep working with **no network, no token, and/or backend outage**. Auth,
profile, cloud sync, and assistant are optional online layers. Key rules (full scenario
table in [`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md) §6):

- **No internet / backend down:** scanning/history/guides fully functional; assistant
  shows offline card (“Open Offline Disease Guide”); auth/cloud show retry notice
  without blocking or clearing local data.
- **Offline scan while registered:** save locally exactly as today; mark pending for
  optional cloud sync (app-level queue — **not yet implemented in Flutter**); no backend
  call until online.
- **Guest offline scan:** local only; guests never auto-sync and cannot call `/scans*`
  (`403`).
- **Reconnect:** non-blocking; optionally check `/health/live`/`ready`; refresh profile
  via `/auth/me`; upload pending scans one-by-one for the currently logged-in user,
  storing returned cloud `id`; stop and prompt login on `401`; never delete local data.
- **Token expiry:** clear invalid token, suspend sync, keep local history/queue; allow
  scanning/guest/offline; re-login then retry uploads. Guest token expiry: request new
  guest session only when needed.
- **Duplicate-safe sync on current backend (client-side, not implemented):** stable
  `client_scan_id` per local row stored inside `diagnosis_result`; SQLite sync metadata
  (`sync_status`, `cloud_id`, attempts, error); single in-flight upload per user, oldest
  first; mark synced only on `201`; on ambiguous timeout, reconcile by paging
  `GET /scans?limit=100&offset=...` and matching `diagnosis_result.client_scan_id`
  before retrying; backoff on network errors; don’t retry `422` unchanged; isolate state
  per user. Future server-side idempotency (`client_scan_id` column/unique
  `(user_id, client_scan_id)`) requires approval — not implemented.

## 8. Postman package

Primary Phase 3 collection (inside `backend/docs/`):

| File | Purpose |
|---|---|
| `docs/PlantHealth_Backend.postman_collection.json` | Complete API collection (v2.1, 31 requests in 5 folders): Health, Auth, Profile & guest restrictions, Scans, AI Assistant. Includes negative/validation cases. |
| `docs/PlantHealth_Local.postman_environment.json` | Environment `Plant Health - Local (Phase 3)` with `base_url=http://127.0.0.1:8000` |

Usage: start the server (§1) → Postman → Import both files (`docs/` collection +
environment) → select environment → adjust `base_url` (`http://127.0.0.1:8000` desktop,
`http://10.0.2.2:8000` Android emulator, `http://<PC-LAN-IP>:8000` device) → run folders
in order.

Behavior:
- Collection variables: `base_url`, `user_token`, `guest_token`, `scan_id`, `user_id`,
  `registered_email`, `registered_password`. No real credentials/secrets are stored;
  `registered_password` is a local example value.
- Register pre-request generates a unique `farmer_<id>@example.com` email; test scripts
  assert envelopes and automatically save `user_token`/`user_id`. Login extracts
  `user_token`; Guest extracts `guest_token`; Create Scan extracts `scan_id`; Delete
  verifies deletion and the follow-up GET expects 404.
- Separate `{{user_token}}` and `{{guest_token}}` variables are used to verify guest
  403s and missing/invalid token 401s.
- The earlier assistant-only `backend/postman/PlantHealth_Backend.postman_collection.json`
  + `PlantHealth_Local.postman_environment.json` (`baseUrl` variable) remain unchanged
  for backward compatibility.

## 9. Production readiness (summary — full checklist in `PRODUCTION_READINESS.md`)

- **PostgreSQL:** configure `DATABASE_URL=postgresql+psycopg://...` and run `alembic
  upgrade head` as a release step. **Live PostgreSQL was not tested here** — validate on
  real PostgreSQL before production. Backups/PITR, TLS to DB, least-privilege role.
- **Secrets/env:** `ENVIRONMENT=production` requires a strong 32+ char `JWT_SECRET_KEY`
  (startup rejects dev placeholders/short secrets). Never embed secrets in Flutter.
  Restrict `CORS_ORIGINS` in production (wildcard keeps credentials off; mobile native
  calls are not affected by CORS).
- **HTTPS:** terminate TLS at proxy/managed platform; Uvicorn on loopback single worker;
  valid cert, redirect, HSTS, TLS 1.2+; no direct DB/app port exposure; no `--reload`.
- **Rate limiting:** in-memory, per-process, only on assistant/auth POSTs (30/60 s
  default); add edge/gateway rate limits for all routes (including `/scans*`) and plan a
  shared store before multiple workers/instances. Body cap 256 KiB on protected POSTs.
- **Auth limitations:** no email verification, no password reset, no refresh token /
  server-side revocation, no account deletion, no audit/MFA; email change on
  `PUT /users/me` is immediate/unverified; rotating `JWT_SECRET_KEY` invalidates all
  tokens. Plan support/operational processes accordingly.
- **Data/ops:** store only results (no images), health probes `/health/live` and
  `/health/ready`, central logs without tokens/bodies, NTP clock sync, monitoring/alerts
  for 5xx/readiness, privacy/retention for name/email/scans.

## 10. Real AI provider (later, backend-only change)

Set in backend `.env` only — Flutter code and this contract do not change:
```ini
AI_PROVIDER=openai_compatible
AI_API_KEY=<server-side-secret>
AI_BASE_URL=https://api.openai.com/v1   # or any OpenAI-compatible endpoint
AI_MODEL=gpt-4o-mini
AI_TIMEOUT_SECONDS=30
```
If `AI_PROVIDER=openai_compatible` with no key, backend logs a warning and falls back to
mock. Do not present mock replies as real AI output; `data.provider` tells which engine
answered.

## 11. Flutter developer checklist

- [ ] Add an HTTP client (`http` or `dio`) to `pubspec.yaml`; inject `baseUrl`
      (emulator `http://10.0.2.2:8000`; physical device `http://<PC-LAN-IP>:8000`; prod
      `https://...`) and append `/api/v1`.
- [ ] Store JWTs in OS secure storage; keep user/guest tokens distinct; never log tokens
      or embed server secrets/API keys.
- [ ] Registration screen maps Full Name/Email/Farming Type/Password/Confirm Password to
      `full_name`/`email`/`farming_type`/`password`/`confirm_password`; send only active
      accepted farming values (currently hardcode `mixed_crops`; request
      `GET /farming-types` only after backend approval/implementation); show backend
      field errors from `error.details[].loc/msg`.
- [ ] Handle responses via envelopes; parse UTC timestamps; on `401`
      (`NOT_AUTHENTICATED`/`INVALID_TOKEN`/`TOKEN_EXPIRED`) clear token and prompt
      login/guest without blocking offline use; on `403 ACCOUNT_DISABLED` show disabled
      message; on `403 REGISTERED_ACCOUNT_REQUIRED` explain account requirement; on `409`
      duplicate email; on `429` respect `Retry-After`; on `413` trim payload; on `503` treat
      as server/db unavailable.
- [ ] Guest button (“Continue as Guest” / “المتابعة كزائر بدون تسجيل”) works without
      registration; guest token optional; all local features work with no token at all.
- [ ] Keep TFLite detection, local SQLite `ScanRecord`, and guides 100% offline; backend
      never uploads/analyzes images and stores results only.
- [ ] Implement optional cloud scan sync for registered users: send result fields +
      `diagnosis_result` (including stable `client_scan_id` and Top‑3); queue offline
      scans; drain with retry/backoff; don’t duplicate on ambiguous timeouts (reconcile
      via list); on delete treat 404 as already deleted; keep sync state per user.
- [ ] Assistant: pass crop/disease/confidence/disease_id/top_predictions; use language
      code (or let backend auto-detect); render `suggested_questions` from server; cap
      history at 20 turns/2000 chars; timeout ≥ 40 s receive; fall back to offline
      disease guide with Retry on any failure.
- [ ] Local dev on physical device: start backend `--host 0.0.0.0 --port 8000`, same
      Wi-Fi, Private network profile, scoped firewall rule (§2.2), test
      `http://<PC-LAN-IP>:8000/api/v1/health/live` in phone browser; Android debug-only
      cleartext exception (never in release). Verify emulator `10.0.2.2` path too.
- [ ] Verify real device/emulator end-to-end in the Flutter project once integrated
      (not tested by backend Phase 3).
- [ ] Coordinate with backend/deployment owner to validate PostgreSQL live, configure
      production env/secret/TLS/CORS/rate-limits, and remove any local debug artifacts.

## 12. Known limitations (final)

- Default assistant uses deterministic `mock` templates, not generative AI and not a
  confirmed diagnosis.
- No farming-types listing endpoint; only `mixed_crops` is seeded (proposed minimal
  `GET /api/v1/farming-types` not implemented).
- No server-side scan deduplication/idempotency; Flutter must implement duplicate-safe
  sync.
- No email verification, password reset, refresh token, server-side revocation/logout,
  account deletion, or password change; `PUT /users/me` email change is unverified.
- Rate limiting is in-memory per process and applies only to assistant/auth POSTs; no
  rate limit on `/scans*`.
- No image upload or server-side inference by design.
- Live PostgreSQL and real AI provider are unverified in this environment; Flutter
  network connectivity is unverified because no Flutter changes/device runs were done.
