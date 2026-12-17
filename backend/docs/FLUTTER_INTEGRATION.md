# Flutter Integration Guide (Phase 3 Handoff)

Contract for integrating the Flutter app with the FastAPI backend. **No Flutter files
or TFLite model files were modified by the backend work** — this document is the
handover specification for the Flutter team.

**Related documents (all verified against the implemented backend):**

- [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md) — complete endpoint-by-endpoint
  contract (methods, paths, headers, exact request/response JSON, field tables, status
  codes, error examples, auth requirements)
- [`API_EXAMPLES.md`](API_EXAMPLES.md) — copy-paste curl/PowerShell examples
- [`HANDOFF_FLUTTER.md`](HANDOFF_FLUTTER.md) — handoff package and Flutter checklist
- [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md) — deployment/security checklist
- [`PlantHealth_Backend.postman_collection.json`](PlantHealth_Backend.postman_collection.json)
  — importable Postman collection for all endpoints (auto token extraction)
- [`AUTHENTICATION_API.md`](AUTHENTICATION_API.md),
  [`DATABASE_SETUP.md`](DATABASE_SETUP.md), [`BACKEND_DATABASE_PLAN.md`](BACKEND_DATABASE_PLAN.md)

## Key facts about the app and backend (verified)

- **Backend adds online services only:** AI Plant Assistant, optional account/guest
  authentication, profile management, and optional cloud scan-history sync for
  registered users. It never performs disease inference.
- **Detection stays on-device (TFLite)** and **local history stays on-device (SQLite via
  `ScanRecord`:** `disease_name`, `disease_id`, `confidence`, `crop_name`, `timestamp`,
  optional image path/bytes). Local scanning, history, and guides must keep working
  offline with no internet and no account. Cloud scan history is an optional online sync
  for registered users only.
- **No HTTP client is currently in `pubspec.yaml`** (no `http`/`dio`). The Flutter team
  must add one — a suggested snippet is included below.
- App languages: English (`en`), Bangla (`bn`), Urdu (`ur`); backend additionally
  supports Arabic (`ar`) and auto-detects when `language` is omitted. Arabic guest-mode
  copy from the task: **"المتابعة كزائر بدون تسجيل"**.
- Labels look like `Tomato___Early_Blight`, `Invalid`, `Apple___healthy`. Sending label
  pieces as `context.crop` / `context.disease` works as-is; `disease_id` is also
  accepted as a fallback.
- The 15 Figma reference screenshots cover existing offline app screens (see
  `FIGMA_INSPECTION_CHECKLIST.md`). **No registration/login/guest Figma screenshots
  were provided**; auth fields follow the written specification (Full Name, Email,
  Farming Type, Password, Confirm Password).
- ⚠️ Do **not** restrict backend context values to the Figma “Version 1” subset
  (4 crops / 19 classes on Explore). The shipped app detects 67 classes over 16 crops;
  the backend accepts any crop/disease strings within its length limits.

### Verification status (what is verified vs. not verified)

| Item | Status |
|---|---|
| Existing + new automated tests | **Verified:** `pytest -q` → **120 passed** (60 original + 60 auth/guest/scan/DB tests) |
| Fresh-database migrations | **Verified:** `alembic upgrade head` on new SQLite files, tables/indexes/seed checked, `downgrade base` tested |
| Persistence across backend restart | **Verified:** registered user + scan record survived stop/restart of Uvicorn (temp SQLite DB); login and data retrieval succeeded after restart |
| Duplicate email / IDOR / guest isolation / expired token | **Verified:** automated tests + live server checks (409 / 404 / 403 / 401) |
| PostgreSQL live compatibility | **NOT verified:** no PostgreSQL server/client/Docker available in this environment (`psql` absent, localhost:5432 unreachable). Only offline Alembic SQL generation for the PostgreSQL dialect was checked. Test on real PostgreSQL before production use. |
| Flutter/emulator/physical-device connectivity | **NOT tested:** Flutter files were not touched; no device or emulator connectivity was run. Must be verified by the Flutter team. |
| Real AI provider | **NOT tested** in this phase; default `AI_PROVIDER=mock` is deterministic template guidance. |

## What stays local vs. what needs the backend

| Stays entirely on-device (offline) | Requires this backend (online, optional) |
|---|---|
| Camera capture & gallery pick (Review Photo: 224×224 RGB) | **AI Plant Assistant chat** (`POST /api/v1/assistant/chat`, public) |
| On-device EfficientNet analysis (“Running Locally”) | **Optional account auth** (register/login), guest session, profile management |
| Preliminary Result: Model Match Score, Top‑3 predictions | **Optional cloud scan-history sync** (`/api/v1/scans*`) — registered users only; never required for local history |
| Diagnostic Report, Disease Guide (offline guide) | — |
| Scan History (local SQLite), Explore Crops guides | — |
| Profile & Settings (language, privacy, model status) | — |

Guest mode (`POST /api/v1/auth/guest`) gives the app a temporary online identity without
registration; guests keep scanning/using local history/guides but cannot access cloud
scan history, profile endpoints, or any registered user's records. Registering is
optional and unlocks cloud sync/profile.

Assistant-screen states to mirror in the UI: when the assistant is unreachable show its
offline card (“Open Offline Disease Guide”) — scanning, guides, and history keep
working. Result wording matters: the app calls the score a **Model Match Score /
preliminary visual match**, “not a guaranteed agricultural diagnosis”; the backend
prompts the assistant the same way and never claims images were uploaded or analyzed
server-side.

---

## 1. Mobile network connectivity (Windows development PC → Android)

The backend must bind to `0.0.0.0` so devices on the LAN can reach it. **Do not** disable
the Windows firewall and **do not** expose the development server to the public
internet or configure router port-forwarding for it.

### 1.1 Exact backend startup commands (Windows PowerShell)

Run from the `backend/` folder of the repository:

```powershell
cd "C:\Users\MAHDI\Documents\Default Project\backend"

# First-time setup only
if (-not (Test-Path .\.venv\Scripts\python.exe)) { python -m venv .venv }
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
if (-not (Test-Path .\.env)) { Copy-Item .env.example .env }

# Create/upgrade the local SQLite database (default: sqlite:///./plant_health.db)
.\.venv\Scripts\python.exe -m alembic upgrade head

# Start the API bound to all interfaces for emulator/device access
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

For development auto-reload add `--reload` (`... --host 0.0.0.0 --port 8000 --reload`).
No `.env` edits are required for local development: `AI_PROVIDER=mock` and
`DATABASE_URL=sqlite:///./plant_health.db` are defaults. Keep the terminal open while
testing from a phone/emulator.

Confirm it is listening on all interfaces (optional):

```powershell
Get-NetTCPConnection -LocalPort 8000 -State Listen |
  Select-Object LocalAddress, LocalPort, State, OwningProcess
# Expect LocalAddress 0.0.0.0 or :: (not only 127.0.0.1)
```

Local checks on the PC:

```powershell
curl.exe http://127.0.0.1:8000/api/v1/health/live
curl.exe http://127.0.0.1:8000/api/v1/health/ready
```

Swagger UI: `http://127.0.0.1:8000/docs` · OpenAPI JSON: `http://127.0.0.1:8000/openapi.json`

macOS/Linux equivalent:

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env
python -m alembic upgrade head
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

### 1.2 Find the computer's LAN IPv4 address (Windows)

```powershell
ipconfig
```

Look under the active adapter (`Wireless LAN adapter Wi-Fi` or `Ethernet adapter`) for
**`IPv4 Address`**, for example `192.168.1.2`. Or use PowerShell:

```powershell
Get-NetIPConfiguration |
  Where-Object { $_.IPv4DefaultGateway -ne $null -and $_.NetAdapter.Status -eq 'Up' } |
  ForEach-Object { "$($_.InterfaceAlias): $($_.IPv4Address.IPAddress)" }
```

On the machine used for this handoff, the detected Wi-Fi IPv4 was **`192.168.1.2`**
(gateway `192.168.1.1`). That address is an example — DHCP may change it; always check
with `ipconfig` on the current network.

Requirements: PC and phone on the **same Wi-Fi/LAN**, network profile set to
**Private** on Windows (trusted home/office network, not Public), and router/AP client
isolation disabled.

### 1.3 Base URLs for Flutter

| Environment | Base URL |
|---|---|
| **Android emulator** (AVD, standard Android emulator) | **`http://10.0.2.2:8000`** — special alias for the host PC's `127.0.0.1` |
| **Physical Android device** on same Wi-Fi | **`http://<PC-LAN-IP>:8000`** — on this machine example: `http://192.168.1.2:8000` |
| iOS simulator / desktop / local web | `http://127.0.0.1:8000` |
| Production | `https://<your-production-domain>` (HTTPS required) |

Keep the base URL injectible (e.g. `--dart-define=API_BASE_URL=http://192.168.1.2:8000`)
so emulator/device/production can be switched without code edits. The API prefix is
`/api/v1` (so full health URL is `http://<base>/api/v1/health/live`).

### 1.4 Windows Firewall configuration (manual, scoped, reversible)

Do **not** turn off Windows Defender Firewall. Instead, on a trusted network add an
inbound rule for TCP 8000 limited to the **Private** profile and **LocalSubnet**. Run
in an **Administrator PowerShell**:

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

Check the rule:

```powershell
Get-NetFirewallRule -DisplayName "Plant Health Backend (Local Dev TCP 8000)" |
  Format-Table DisplayName, Enabled, Direction, Action, Profile
```

Remove it when finished (reversible):

```powershell
Remove-NetFirewallRule -DisplayName "Plant Health Backend (Local Dev TCP 8000)"
```

Also verify the Wi-Fi/Ethernet network profile is **Private**: Settings → Network &
Internet → Wi-Fi/Ethernet → network properties → Network profile type → Private. If the
adapter is on a Public network, the Private-profile firewall rule will not apply (do
not disable the firewall to work around this). The backend work did **not** modify
firewall rules automatically.

### 1.5 Testing the API from another device on the same Wi-Fi

1. Start the backend with `--host 0.0.0.0 --port 8000` (§1.1) and keep it running.
2. On the PC, confirm the LAN IP (`ipconfig`) and test via that IP (not just localhost):
   ```powershell
   curl.exe http://192.168.1.2:8000/api/v1/health/live
   ```
   (Replace `192.168.1.2` with the current IPv4 address.)
3. On the phone/tablet (same Wi-Fi), open a browser to:
   - `http://192.168.1.2:8000/api/v1/health/live` → expect
     `{"status":"ok","service":"Plant Health Backend",...}`
   - `http://192.168.1.2:8000/docs` → Swagger UI
4. From Android emulator, the same check is `http://10.0.2.2:8000/api/v1/health/live`;
   no firewall/network rule is needed for the emulator alias, but the server must still
   bind `0.0.0.0`.
5. In the Flutter app set the base URL accordingly (e.g.
   `--dart-define=API_BASE_URL=http://192.168.1.2:8000` for a physical device,
   `http://10.0.2.2:8000` for the emulator).

If another device cannot connect, check in this order: PC and phone on the same network;
phone not on mobile data/VPN; network profile Private; firewall rule exists and is
enabled for Private/LocalSubnet; server started with `--host 0.0.0.0`; `curl.exe` via
the LAN IP works on the PC; router/AP client isolation disabled; `http://` (not
`https://`) for local dev; Android cleartext policy (below). The Uvicorn console logs
each request, which helps confirm whether traffic arrives.

**Android cleartext HTTP:** Android blocks plain HTTP cleartext traffic by default in
release builds and may also block it depending on manifest/API level. For local
development the Flutter team must add a **debug-only** cleartext exception (e.g. a
`network_security_config.xml` allowing `10.0.2.2` and the PC LAN IP, referenced from
the debug manifest, or `android:usesCleartextTraffic="true"` on the debug manifest
only). Never enable cleartext globally for production; use HTTPS there.

### 1.6 Production HTTPS recommendations

- Terminate TLS at a reverse proxy (Caddy, Nginx, Traefik) or a managed platform
  (Render/Railway/Fly.io/Azure App Service/AWS ALB/etc.); run Uvicorn on localhost
  behind it and do **not** expose port 8000 directly to the internet.
- Use a valid certificate (Let's Encrypt via ACME or managed cert), redirect HTTP → HTTPS,
  enable HSTS, and keep TLS 1.2+.
- Set `ENVIRONMENT=production` and a unique strong `JWT_SECRET_KEY` (32+ random chars);
  startup rejects the dev/placeholder secret in production. See
  [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md) for the full checklist.
- Firewall exposes only 443 (and 80 for ACME/redirect if used); restrict `CORS_ORIGINS`
  if serving a web build; keep PostgreSQL/DB ports private; do not run with `--reload`;
  configure proxy headers/timeouts appropriately.
- The app should use the HTTPS base URL; no cleartext exceptions in release builds.

---

## 2. Endpoints overview

Complete request/response schemas, field constraints, examples, and error responses are
in [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md). Copy-paste examples are in
[`API_EXAMPLES.md`](API_EXAMPLES.md).

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `GET` | `/api/v1/health/live` | Public | Liveness only — settings/pre-flight indicator |
| `GET` | `/api/v1/health` | Public | Overall health + checks (`api`, `database`, `ai_provider`); 200 even when degraded |
| `GET` | `/api/v1/health/ready` | Public | Readiness; 503 when a configured database is unavailable |
| `GET` | `/api/v1/farming-types` | Public | List active farming types (`mixed_crops`, `fruits`, `vegetables`, `field_crops`) |
| `POST` | `/api/v1/auth/register` | Public + rate limit | Create account; returns JWT + profile (`201`) |
| `POST` | `/api/v1/auth/login` | Public + rate limit | Email/password login; returns JWT + profile (`200`) |
| `GET` | `/api/v1/auth/me` | User **or** guest Bearer | Current user profile or guest session info/limits |
| `POST` | `/api/v1/auth/guest` | Public + rate limit | Create temporary guest session/token (`201`) |
| `GET` | `/api/v1/users/me` | Registered user | Own profile (never password hash); guest → 403 |
| `PUT` | `/api/v1/users/me` | Registered user | Update `full_name`, `email`, `farming_type` |
| `POST` | `/api/v1/scans` | Registered user | Save client-produced scan result (`201`); guest → 403 |
| `GET` | `/api/v1/scans` | Registered user | List/filter own scans newest-first; guest → 403 |
| `GET` | `/api/v1/scans/{scan_id}` | Owner (registered) | Own scan; missing/foreign → 404; guest → 403 |
| `DELETE` | `/api/v1/scans/{scan_id}` | Owner (registered) | Delete own scan; missing/foreign → 404; guest → 403 |
| `POST` | `/api/v1/assistant/chat` | Registered user + rate limit | AI Plant Assistant chat (persisted; guest → 403) |
| `POST` | `/api/v1/assistant/sessions` | Registered user | Create persistent chat session (`201`) |
| `GET` | `/api/v1/assistant/sessions` | Registered user | List own chat sessions |
| `GET` | `/api/v1/assistant/sessions/{session_id}` | Owner (registered) | Own chat session; missing/foreign → 404 |
| `GET` | `/api/v1/assistant/sessions/{session_id}/messages` | Owner (registered) | Own session message history (oldest-first) |
| `DELETE` | `/api/v1/assistant/sessions/{session_id}` | Owner (registered) | Delete own chat session and cascade messages |
| `GET` | `/docs`, `/openapi.json`, `/` | Public | Swagger, OpenAPI schema, service info (dev aids) |

Standard success envelope: `{"success": true, "data": ...}`.
Standard error envelope: `{"success": false, "error": {"code": "...", "message": "...", "details": [...]?}}`.
Validation errors include `details[]` entries with only `loc`, `msg`, `type`.
Auth failures (`401`) include `WWW-Authenticate: Bearer`. See contract §1.5–1.6 for all
status/error codes and token-expiry behavior.

---

## 3. Registration screen integration

### 3.1 Request mapping (`POST /api/v1/auth/register`)

| UI field | JSON field | Required | Backend rules |
|---|---|---|---|
| Full Name | `full_name` | **yes** | Trimmed/cleaned; 2–120 chars after cleaning; control chars stripped; whitespace-only rejected |
| Email Address | `email` | **yes** | Valid email format; leading/trailing spaces trimmed; stored lowercase; unique case-insensitively; duplicate → `409 EMAIL_ALREADY_REGISTERED` |
| Farming Type | `farming_type` | no (default `mixed_crops`) | Must match an active `farming_types` row by code, English name, Arabic name, or `"EN (AR)"` label (case-insensitive, trimmed); unknown/inactive → `422 INVALID_FARMING_TYPE` |
| Password | `password` | **yes** | 8–128 characters; sent over HTTPS in production; backend hashes with Argon2id and never returns it |
| Confirm Password | `confirm_password` | **yes** | Must exactly equal `password`; mismatch → `422 VALIDATION_ERROR` with `loc: "body"` (client should also validate before sending) |

Send only these fields (`extra="forbid"` rejects any unknown JSON field with 422).
The client should also validate locally for UX, but must display server `422`
`error.details[].loc`/`msg` errors next to fields when returned.

Exact request example:

```json
{
  "full_name": "Amina Farmer",
  "email": "amina@example.com",
  "farming_type": "mixed_crops",
  "password": "StrongPass123!",
  "confirm_password": "StrongPass123!"
}
```

Response `201` includes `data.access_token`, `token_type: "bearer"`, `expires_in`,
`expires_at`, and `data.user` (`UserData`: `id`, `principal_type: "user"`, `full_name`,
`email`, `farming_type`, `farming_type_label`, `is_active`, `created_at`,
`updated_at`). Full exact JSON and error examples are in
[`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md) §4.1. Store `access_token` securely
and use it as `Authorization: Bearer <token>`; `auth/register` already logs the user in
(no separate login call needed unless you prefer it).

### 3.2 Accepted farming type values (exact)

The backend seeds four active rows in `farming_types` (matching the four options in
Flutter's registration screen):

| Code (canonical) | `name_en` | `name_ar` | `farming_type_label` |
|---|---|---|---|
| `mixed_crops` | `Mixed Crops` | `محاصيل متنوعة` | `Mixed Crops (محاصيل متنوعة)` |
| `fruits` | `Fruits` | `فواكه وبساتين` | `Fruits (فواكه وبساتين)` |
| `vegetables` | `Vegetables` | `خضروات` | `Vegetables (خضروات)` |
| `field_crops` | `Field Crops` | `محاصيل حقلية` | `Field Crops (محاصيل حقلية)` |

For `farming_type` in `POST /auth/register` and `PUT /users/me`, the backend accepts
(trimmed, case-insensitive) any active row's canonical `code`, `name_en`, `name_ar`, or
`"EN (AR)"` `farming_type_label`, plus the Flutter UI alias `Fruits & Orchards` → `fruits`.

Absent, `null`, or blank string → defaults to `mixed_crops` on registration. On
`PUT /users/me`, omitting `farming_type` keeps the current value; sending blank is a
validation error (`VALIDATION_ERROR`). Any unknown or inactive value returns
`422 INVALID_FARMING_TYPE` (`"The selected farming type is not available."`). The
stored canonical value is always the row's `code`.

### 3.3 `GET /api/v1/farming-types` (implemented in Phase 9.1)

Public endpoint returning active `farming_types` rows in display order:

```json
{
  "success": true,
  "data": {
    "items": [
      {
        "code": "mixed_crops",
        "name_en": "Mixed Crops",
        "name_ar": "محاصيل متنوعة",
        "label": "Mixed Crops (محاصيل متنوعة)",
        "is_active": true
      },
      {
        "code": "fruits",
        "name_en": "Fruits",
        "name_ar": "فواكه وبساتين",
        "label": "Fruits (فواكه وبساتين)",
        "is_active": true
      },
      {
        "code": "vegetables",
        "name_en": "Vegetables",
        "name_ar": "خضروات",
        "label": "Vegetables (خضروات)",
        "is_active": true
      },
      {
        "code": "field_crops",
        "name_en": "Field Crops",
        "name_ar": "محاصيل حقلية",
        "label": "Field Crops (محاصيل حقلية)",
        "is_active": true
      }
    ]
  }
}
```

---

## 4. Authentication, guest mode, and profile flows

### 4.1 Login

`POST /api/v1/auth/login` with `{"email": "...", "password": "..."}` → `200` same
`data` shape as registration (JWT + `UserData`). Wrong email or password → generic
`401 INVALID_CREDENTIALS` (identical message for both). Disabled account with correct
credentials → `403 ACCOUNT_DISABLED`. On `401 TOKEN_EXPIRED`/`INVALID_TOKEN`, clear the
stored token, don't block offline scanning, and route the user to login or guest mode
when online.

### 4.2 Current identity and profile

- `GET /api/v1/auth/me` — works with user or guest token; returns `UserData`
  (`principal_type: "user"`) or guest `{principal_type: "guest", session_id,
  created_at, expires_at, limits}`.
- `GET /api/v1/users/me` — registered only; returns `UserData`. Guest token →
  `403 REGISTERED_ACCOUNT_REQUIRED`.
- `PUT /api/v1/users/me` — registered only; body may include any of `full_name`
  (2–120), `email` (valid, normalized, unique; duplicate → 409), `farming_type`
  (active type). Omitted fields unchanged. Returns updated `UserData`. Unknown fields
  (including `password`) → 422.
- Guest tokens on `/users/me` and all `/scans*` → `403 REGISTERED_ACCOUNT_REQUIRED`.

### 4.3 Guest mode ("Continue as Guest" / "المتابعة كزائر بدون تسجيل")

`POST /api/v1/auth/guest` (no body) → `201` with `access_token`, `token_type:
"bearer"`, `expires_in`, `expires_at`, `session_id`, `principal_type: "guest"`, and
`limits[]` (four exact human-readable strings; see contract §2.3). Guests:

- can keep using **all local functionality offline with no token at all** (TFLite
  scanning, local history, guides);
- can call `/auth/me` with their guest token to see session info/limits;
- are blocked with `403 REGISTERED_ACCOUNT_REQUIRED` on `/users/me` and all `/scans*`
  endpoints and can never read/delete any registered user's records;
- have no user row, email, or full name; guest session rows expire after
  `GUEST_SESSION_EXPIRE_HOURS` (default 24h) and the JWT expires at the same time.
  On `401 TOKEN_EXPIRED`/`INVALID_TOKEN` for a guest token, request a new guest session
  when online; never block local features.

Because registration is optional, UI should make clear that cloud history/profile
require an account while guest/offline still works.

### 4.4 Token storage and handling recommendations

- Keep JWTs in platform secure storage (e.g. `flutter_secure_storage`, not added by this
  backend task), never in logs/shared preferences.
- Attach `Authorization: Bearer <token>` to protected calls; keep user and guest tokens
  separate (never send a guest token to `/scans*` expecting success).
- On `401` (`NOT_AUTHENTICATED`, `INVALID_TOKEN`, `TOKEN_EXPIRED`) clear the stored
  token and prompt login / guest continuation; do not delete local scan history or
  block scanning.
- On network/socket exception treat as offline: keep local behavior; retry later.
- Never embed `JWT_SECRET_KEY`, AI provider keys, or database credentials in the app.

---

## 5. Cloud scan history (optional sync — registered users only)

The mobile app runs inference locally. The backend only stores the result fields the
client sends; it never uploads/analyzes images unless the app explicitly sends a path
reference string (`image_path`, optional, max 1024 chars; there is no binary image
upload API). `user_id` always comes from the JWT; sending `user_id` in the body is
rejected with 422.

Mapping from the app's local `ScanRecord`:

| Flutter local data | `POST /api/v1/scans` field | Notes |
|---|---|---|
| `cropName` | `crop_name` | required, 1–80 chars |
| `diseaseName` | `disease_name` | required, 1–120 chars (e.g. `Early Blight`, `healthy`) |
| `confidence` (0–1) | `confidence` | required, `0.0`–`1.0` inclusive |
| local image path (optional) | `image_path` | optional string reference only; never auto-upload image bytes |
| `diseaseId`, Top-3 predictions, local IDs/timestamps | `diagnosis_result` | optional JSON value; omitted/`null` stored as `{}`; recommended object e.g. `{"disease_id":"tomato_early_blight","client_scan_id":"<local-uuid>","top_predictions":[...]}` |
| local `timestamp` | *(not sent as a top-level field)* | server assigns UTC `created_at`; store local timestamp inside `diagnosis_result` if needed for reconciliation |

Example create request (`201` returns stored `ScanData` with server `id`, `user_id`,
`created_at`):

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

- `GET /api/v1/scans` — own records newest-first (`created_at DESC`, `id DESC`),
  response `data: {items, total, limit, offset}`. Optional query params: `crop`
  (case-insensitive exact match), `date_from`/`date_to` (ISO-8601 `YYYY-MM-DD` or UTC
  datetime; date-only bounds cover whole UTC days inclusively), `limit` (1–100, default
  20), `offset` (default 0). Invalid dates/ranges/limits → `422 VALIDATION_ERROR`.
- `GET /api/v1/scans/{scan_id}` — own record; another user's ID returns the same
  `404 SCAN_NOT_FOUND` as a missing record (no ID enumeration).
- `DELETE /api/v1/scans/{scan_id}` — own record; returns
  `{"success": true, "data": {"deleted": true, "id": <id>}}`; foreign/missing → 404.
- No server-side deduplication exists today (see §6.2 sync strategy); do not retry a
  create blindly after an ambiguous response without reconciliation.

---

## 6. Offline and online behavior (required behavior)

Local detection, local SQLite scan history, disease guides, and Explore content must
**never** depend on the network, a token, or the backend being reachable. Auth/cloud
sync is an optional enhancement layered on top.

### 6.1 Scenario behavior

| Scenario | Expected app behavior | Backend/API facts |
|---|---|---|
| **Device has no internet connection** | App remains fully usable offline. On-device TFLite detection, result screen, built-in disease/treatment guide, local SQLite scan history, Explore guides all work. Assistant shows offline state/card (“Open Offline Disease Guide”); auth/cloud screens show offline/retry notice without blocking. Do not clear local data. | All backend calls fail at transport level (socket/DNS/timeout); no special offline API. |
| **Backend is unavailable** (server stopped/down, wrong base URL, firewall blocks, 5xx) | Treat like offline for scanning/history/guides. Assistant falls back to built-in guide + one-line notice + Retry. Auth/cloud operations fail non-blocking; keep queued work locally. Don't show raw stack traces; show friendly retry message. | `GET /health/live` fails if unreachable; if reachable but DB down, `/health/ready` returns 503 with `checks.database.status="unavailable"`; `/health` returns 200 `status="degraded"`. Assistant remains available if server is up (doesn't require DB). |
| **Registered user performs an offline scan** | Run detection and save scan locally in SQLite exactly as today, with no network call required. Mark it as pending for optional cloud sync (app-level flag/queue, not yet implemented in Flutter). Show result normally; if the user tries cloud actions while offline, show offline notice and queue/retry later. Local scan remains even if upload never happens. | No backend request occurs while offline. On later `POST /scans`, backend assigns UTC `created_at` and owner from JWT; it stores only the result fields sent. |
| **Guest performs an offline scan** | Same local detection + local SQLite save; no account/token needed. Guest scans stay local only and are never uploaded automatically. UI can note that cloud history/profile need registration. If the guest later registers, do not silently upload old scans unless the app adds an explicit opt-in import (not implemented). | `POST /auth/guest` is only for an optional online temporary token; it requires network. Without a token, local features still work. Guest tokens cannot call `/scans*` (`403 REGISTERED_ACCOUNT_REQUIRED`). |
| **Device reconnects to the backend** | Do not block UI on sync. Optionally call `GET /health/live`/`ready` to show connectivity; refresh profile via `/auth/me` if logged in; upload pending local scans for the **currently logged-in registered user** one by one, non-blocking, with retry/backoff; drain queue only after confirmed `201` (store returned cloud `id`). Guests stay local; they are never synced as if they were users. If session expired, prompt login before uploading (keep queue intact). | Uploads need valid user Bearer token. Server does not automatically pull local scans. Current API has no bulk upload or idempotency key (see §6.2). |
| **Authentication token expires** | On any protected call returning `401 TOKEN_EXPIRED` (or `INVALID_TOKEN`/`NOT_AUTHENTICATED`), stop/suspend sync, keep all local scans/queue, clear the invalid stored token, show login again (or continue as guest/offline). Never delete local history or block scanning. After login, retry pending uploads with the new token. If a guest token expires, request a new guest session only when needed; local features unaffected. | User JWT default lifetime 60 min (`JWT_ACCESS_TOKEN_EXPIRE_MINUTES`). Guest token/session default 24h (`GUEST_SESSION_EXPIRE_HOURS`). `401` responses include `WWW-Authenticate: Bearer`; error codes: `TOKEN_EXPIRED`, `INVALID_TOKEN`, `NOT_AUTHENTICATED`. No refresh-token endpoint exists yet. |
| **Account disabled or token belongs to deleted user** | Clear token, show account-disabled/login message; keep local data. | `403 ACCOUNT_DISABLED` (inactive user) or `401 INVALID_TOKEN` (deleted user); immediately enforced even for unexpired tokens. |

Other guidance:

- Assistant calls on failure (offline, timeout, 429, 5xx) must keep showing the offline
  `DiseaseInfo` content with a notice and Retry; never lose or overwrite the scan result.
- Use timeouts: connect ~10 s, receive ≥ 40 s for assistant (backend provider timeout
  default 30 s). For auth/scans use sensible shorter timeouts (e.g. 10–20 s) and retry
  only idempotent GETs; never blindly auto-retry POST `/scans` without dedupe handling.
- Network errors should be distinguished from HTTP errors in UI (offline vs. server
  error vs. validation error), but both should preserve local functionality.

### 6.2 Recommended synchronization strategy that avoids duplicate cloud scans

**Current state:** synchronization is **not implemented in Flutter**. The backend has
no server-side duplicate detection and no idempotency key endpoint: calling
`POST /api/v1/scans` twice with identical content creates two records. The app must own
queue/reconciliation logic.

Recommended Flutter-side design:

1. **Local SQLite remains the source of truth.** Add sync metadata to local scan rows
   (schema change by Flutter team, not done here): nullable `cloud_id` (server `id`),
   `sync_status` (`local_only` / `pending` / `synced` / `failed`), `sync_attempts`,
   `last_sync_error`, and a stable `client_scan_id` (UUID generated once when the scan
   is saved locally).
2. **Upload only after local save succeeds**, and only when a registered user is logged
   in and connectivity is available. Guest scans remain `local_only`.
3. **Send a stable `client_scan_id` now inside `diagnosis_result`** (for example
   `"diagnosis_result": {"client_scan_id": "<local-uuid>", "disease_id": "...",
   "top_predictions": [...]}`). The backend stores and returns it as part of the JSON,
   so the client can reconcile records even though the server does not enforce
   uniqueness yet.
4. **One in-flight upload per scan; don't mark synced until a `201` response arrives.**
   On `201`, save the returned `data.id` as `cloud_id` and set `sync_status="synced"`.
   On transport timeout/ambiguous failure (request may have reached server), **do not
   blindly POST again**. Mark for reconciliation.
5. **Reconciliation without duplicates on current backend:** before re-posting an
   ambiguous item, the client can page through `GET /api/v1/scans?limit=100&offset=...`
   and look for an existing item whose `diagnosis_result.client_scan_id` equals the
   local UUID; if found, store its `id` as `cloud_id`/`synced`, otherwise retry once with
   the same payload. This is O(n) and not race-free if two upload loops run at once, so
   serialize sync per user and use idempotent UI actions.
6. **Queue ordering/status:** process pending scans oldest-first; add exponential backoff
   (e.g. 2s/5s/15s/60s, cap) for network errors, stop queue on `401`/`403` and prompt
   re-login (keep pending items), do not retry `422` unchanged (fix payload first), and
   ignore `404` on delete by treating it as already deleted server-side.
7. **Account separation:** store/queue sync state per authenticated user id; on logout
   stop sync and do not upload one user's pending scans under another account. On
   reconnect/login, only sync pending scans belonging to the same user. A guest's local
   scans should only be imported after explicit user opt-in post-registration (not
   implemented now).
8. **Timestamps:** backend `created_at` is server time; include local timestamp inside
   `diagnosis_result` (e.g. `local_created_at`) if local history needs alignment; list
   ordering is by server `created_at`.
9. **Proposed future backend hardening (not implemented — requires approval):** add a
   nullable `client_scan_id` column on `scan_records` with unique constraint
   `(user_id, client_scan_id)` and make `POST /scans` accept it as a top-level
   idempotency key (return existing record or upsert on duplicate). Until approved, use
   steps 1–8.

Do **not** claim sync/dedupe exists in Flutter; it must be implemented and tested by
the Flutter team.

---

## 7. Assistant chat

### 7.1 Request (`POST /api/v1/assistant/chat`, registered user JWT required; see [`CHAT_API.md`](CHAT_API.md))

```json
{
  "message": "How can I treat early blight in tomatoes?",
  "language": "en",
  "context": {
    "crop": "Tomato",
    "disease": "Early Blight",
    "disease_id": "tomato_early_blight",
    "confidence": 0.84,
    "top_predictions": [
      {"disease": "Early Blight", "confidence": 0.84},
      {"disease": "Septoria Leaf Spot", "confidence": 0.11},
      {"disease": "Target Spot", "confidence": 0.03}
    ]
  },
  "conversation_history": []
}
```

| Field | Type | Required | Notes |
|---|---|---|---|
| `message` | string, 1–2000 chars | yes | Whitespace-only rejected |
| `language` | `"en" \| "ar" \| "bn" \| "ur"` | no | Omit to auto-detect from message script |
| `context.crop` | string ≤ 80 | no | e.g. `ScanRecord.cropName` |
| `context.disease` | string ≤ 120 | no | e.g. display name of `ScanRecord.diseaseName` |
| `context.disease_id` | string ≤ 120 | no | `ScanRecord.diseaseId` (fallback label) |
| `context.confidence` | number 0.0–1.0 | no | Model Match Score |
| `context.top_predictions` | array ≤ 3 of `{disease, disease_id?, confidence?}` | no | Top-3, highest first; fully backward-compatible (omit if unavailable) |
| `conversation_history` | array ≤ 20 of `{role, content}` | no | `role`: `"user"`/`"assistant"`; each `content` ≤ 2000 chars |

Unknown fields rejected with 422. `context`/`conversation_history` may be omitted or
null (context) / default [] (history). Example Arabic request:

```json
{
  "message": "كيف أعالج اللفحة المبكرة في الطماطم؟",
  "language": "ar",
  "context": {"crop": "Tomato", "disease": "Early Blight", "confidence": 0.94}
}
```

### 7.2 Response (`200`)

```json
{
  "success": true,
  "data": {
    "reply": "Early blight is a fungal disease...",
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

`language` echoes the language actually used (after auto-detection). `provider` names
the configured backend provider (`mock` locally, `openai_compatible` if configured).
`suggested_questions` holds localized follow-up chips chosen from the context; tapping a
chip sends it as the next `message` with the same context and updated history (cap at
last 20 turns). Replies always frame predictions as preliminary visual matches and never
claim the backend analyzed an image.

### 7.3 Errors and timeouts

| HTTP | `error.code` | Suggested app behavior |
|---|---|---|
| 422 | `VALIDATION_ERROR` | Developer error — check payload; show generic message |
| 413 | `REQUEST_TOO_LARGE` | Trim history/message before retrying |
| 429 | `RATE_LIMITED` | Wait `Retry-After` seconds, then allow retry |
| 429 | `AI_PROVIDER_RATE_LIMITED` | “Assistant busy” + keep offline content visible |
| 502 | `AI_PROVIDER_UNAVAILABLE` / `AI_PROVIDER_AUTH_FAILED` / `AI_PROVIDER_MALFORMED_RESPONSE` | Show offline disease info; offer retry |
| 504 | `AI_PROVIDER_TIMEOUT` | “Assistant took too long”; offer retry |
| — | socket/timeout/DNS exception | Device offline → offline fallback |

Provider timeout default is 30 s; client timeout recommended connect 10 s, receive 40 s.

---

## 8. Suggested Dart client snippet (not applied — Flutter team)

This backend task did not modify Flutter sources. A minimal assistant client the Flutter
team can adapt (requires adding `http` to `pubspec.yaml`; auth/scan calls follow the same
pattern with `Authorization: Bearer <token>` as documented in
[`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md)):

```dart
// Suggested only — not part of the current app codebase.
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.code, this.message, [this.statusCode]);
  final String code;
  final String message;
  final int? statusCode;
  @override
  String toString() => 'ApiException($code, $statusCode): $message';
}

class AssistantApiService {
  AssistantApiService({required this.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl; // e.g. http://10.0.2.2:8000 (emulator) or http://<PC-LAN-IP>:8000
  final http.Client _client;

  Future<Map<String, dynamic>> fetchHealthLive() async {
    final res = await _client
        .get(Uri.parse('$baseUrl/api/v1/health/live'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw ApiException('HEALTH_CHECK_FAILED', 'Health check failed', res.statusCode);
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<String> chat({
    required String message,
    String? languageCode, // 'en' | 'bn' | 'ur' | 'ar'
    String? crop,
    String? disease,
    double? confidence,
    List<Map<String, Object?>> topPredictions = const [],
    List<Map<String, String>> history = const [],
  }) async {
    final res = await _client
        .post(
          Uri.parse('$baseUrl/api/v1/assistant/chat'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': message,
            if (languageCode != null) 'language': languageCode,
            'context': {
              if (crop != null) 'crop': crop,
              if (disease != null) 'disease': disease,
              if (confidence != null) 'confidence': confidence,
              if (topPredictions.isNotEmpty) 'top_predictions': topPredictions,
            },
            'conversation_history': history,
          }),
        )
        .timeout(const Duration(seconds: 40)); // > backend provider timeout (30s)

    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode != 200 || body['success'] != true) {
      final error = (body['error'] as Map?) ?? const {};
      throw ApiException(
        (error['code'] as String?) ?? 'UNKNOWN',
        (error['message'] as String?) ?? 'Assistant request failed',
        res.statusCode,
      );
    }
    return (body['data'] as Map)['reply'] as String;
  }
}
```

Suggested integration points (Flutter team's decision):

- **Result screen**: “Ask assistant” button passing the displayed scan's
  crop/disease/confidence/top predictions as context, with offline `DiseaseInfo` shown
  beneath.
- **General chat screen** (optional): no context; keep history in memory and send at
  most the last 20 turns.
- **Settings/About**: optional server-status row from `/api/v1/health/live`.
- **Registration/Login/Guest/Profile/Cloud sync**: implement per contract; keep local
  detection/history independent and offline-first (§6).

---

## 9. Security reminders for the mobile client

- Never ship provider API keys, `JWT_SECRET_KEY`, or database credentials in the app;
  all secrets stay server-side in backend `.env`.
- Store JWTs in secure platform storage, never log them, and clear them on 401.
- Guest mode is temporary and cannot access cloud history/profile/user records.
- Use HTTPS for any non-local deployment (Android cleartext blocks HTTP by default in
  release builds — local `10.0.2.2`/LAN dev needs a debug-only exception, Flutter
  team's call; never in release).
- Physical-device testing requires backend bound to `0.0.0.0`, the PC LAN IP base URL
  (`http://<PC-LAN-IP>:8000`), and a scoped Private-profile firewall rule (§1.4). Do not
  disable the firewall or expose the dev server publicly.
- **Verification status:** 120 automated tests pass; fresh migrations, persistence after
  server restart, duplicate-email rejection, owner-only scan access, guest restriction,
  and expired-token rejection were verified server-side. Flutter code was not modified
  and **no actual Flutter emulator/device connectivity test was performed** — the Flutter
  team must verify real connectivity before claiming integration tested. PostgreSQL live
  compatibility has **not** been tested in this environment.
- Treat assistant replies as advice to read alongside the built-in disease guide, not as
  a replacement diagnosis; chemical-treatment answers are intentionally general (“follow
  the local label”) — keep expert-consultation guidance visible near treatment advice.
