# Flutter API Integration Contract (Verified Against Implementation)

**Backend version:** 1.0.0 · **API prefix:** `/api/v1` · **Verified:** Phase 3 (2026-12-16)
**Scope:** Backend-only delivery. No Flutter files or TFLite model files were modified.
**Basis:** This contract was checked against the actual route handlers, Pydantic
schemas, error handlers, and live responses from the running FastAPI app. Example values
(tokens, timestamps, IDs, `expires_in`) are illustrative; field names, types, envelopes
and status codes are exact.

Related documents:

- [`API_EXAMPLES.md`](API_EXAMPLES.md) — copy-paste curl/PowerShell requests and responses
- [`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md) — network setup, offline/online
  behavior, registration screen mapping, sync strategy
- [`HANDOFF_FLUTTER.md`](HANDOFF_FLUTTER.md) — developer handoff + checklist
- [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md) — deployment/security checklist
- [`PlantHealth_Backend.postman_collection.json`](PlantHealth_Backend.postman_collection.json)
  — importable Postman collection for all endpoints

---

## 1. Conventions

### 1.1 Base URL

| Environment | Base URL |
|---|---|
| Android emulator (host PC loopback alias) | `http://10.0.2.2:8000` |
| Same machine / iOS simulator / desktop | `http://127.0.0.1:8000` |
| Physical Android device on same Wi-Fi | `http://<PC-LAN-IP>:8000` (example on this machine: `http://192.168.1.2:8000`) |
| Production | `https://<your-domain>` (HTTPS required) |

All API routes below are relative to the base URL and include `/api/v1`.

### 1.2 Required headers

| Request type | Headers |
|---|---|
| `GET` health / `GET /farming-types` | No custom headers required |
| Public `POST` with JSON body (`/auth/register`, `/auth/login`) | `Content-Type: application/json` |
| `POST /auth/guest` | No body required; no headers required |
| Protected routes (`/auth/me`, `/users/me`, `/scans*`, `/assistant/chat`, `/assistant/sessions*`) | `Authorization: Bearer <access_token>`; add `Content-Type: application/json` when sending a JSON body (`PUT /users/me`, `POST /scans`, `POST /assistant/chat`, `POST /assistant/sessions`) |

`Authorization` treats the scheme case-insensitively; send exactly `Bearer <token>`.
An empty/missing/non-Bearer header returns `401 NOT_AUTHENTICATED`.

### 1.3 Response envelopes

Every success response uses:

```json
{
  "success": true,
  "data": {}
}
```

Every error response uses:

```json
{
  "success": false,
  "error": {
    "code": "ERROR_CODE",
    "message": "Client-safe message."
  }
}
```

Validation errors add `error.details` (array of objects with **only** `loc`, `msg`,
`type`; input values are never echoed):

```json
{
  "success": false,
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Request validation failed.",
    "details": [
      {
        "loc": "body.confidence",
        "msg": "Input should be less than or equal to 1",
        "type": "less_than_equal"
      }
    ]
  }
}
```

`loc` is a dot-joined string (for example `"body.email"`,
`"body.context.top_predictions.0.confidence"`, `"query.date_from"`, or `"body"` for a
model-level validation such as password mismatch).

Health endpoints are the only routes that do **not** use the success/error envelopes;
they return the health documents documented in §3.

### 1.4 Timestamps

All server timestamps are UTC ISO-8601 strings ending in `Z` (for example
`"2026-12-16T17:24:38.123512Z"`). Clients should parse them as UTC.

### 1.5 Token lifetime and expiration behavior

- **User access token:** JWT signed with the backend's `JWT_SECRET_KEY` (HS256 by
  default). Default lifetime: `JWT_ACCESS_TOKEN_EXPIRE_MINUTES=60` minutes.
  Claims: `sub` (user id string), `role: "user"`, `type: "user"`, `iss`
  (`plant-health-backend` by default), `iat`, `exp`, `jti`.
- **Guest token:** JWT with `role: "guest"`, `type: "guest"`, and `sub` equal to the
  guest session UUID. Lifetime: `GUEST_SESSION_EXPIRE_HOURS=24` hours; the JWT `exp` is
  aligned with the `guest_sessions.expires_at` row. The backend also checks the DB row
  on every request.
- Response fields `expires_at` (ISO UTC) and `expires_in` (integer seconds remaining;
  typically `3599`–`3600` for users and `86399`–`86400` for guests) describe expiry.
- Every protected request validates signature, algorithm (`JWT_ALGORITHM`), issuer,
  required claims (`exp`, `iat`, `sub`, `iss`), role consistency, expiry, and account /
  guest-session state.
- There is **no refresh-token endpoint and no server-side revocation/denylist**.
  Expired tokens must be discarded; users log in again, guests request a new guest
  session when needed. Disabling a user (`is_active=false`) blocks even unexpired user
  tokens (`403 ACCOUNT_DISABLED`); deleting a user makes the token invalid
  (`401 INVALID_TOKEN`).

Auth failure codes (all include `WWW-Authenticate: Bearer`):

| HTTP | `error.code` | Cause |
|---|---|---|
| 401 | `NOT_AUTHENTICATED` | Missing, empty, or non-Bearer `Authorization` header |
| 401 | `INVALID_TOKEN` | Malformed/tampered token, wrong secret/algorithm/issuer, missing claims, inconsistent role, deleted user, missing guest session |
| 401 | `TOKEN_EXPIRED` | JWT `exp` passed, or guest session row `expires_at` passed |
| 403 | `ACCOUNT_DISABLED` | Valid token for an inactive user |
| 403 | `REGISTERED_ACCOUNT_REQUIRED` | Guest token used on `/users/me` or `/scans*` |

### 1.6 Global / endpoint error codes

| HTTP | `error.code` | Where / meaning |
|---|---|---|
| 401 | `NOT_AUTHENTICATED`, `INVALID_TOKEN`, `TOKEN_EXPIRED` | Any protected route |
| 401 | `INVALID_CREDENTIALS` | `POST /auth/login` (same response for wrong password and unknown email) |
| 403 | `ACCOUNT_DISABLED` | Login or authenticated request for an inactive user |
| 403 | `REGISTERED_ACCOUNT_REQUIRED` | Guest token on `/users/me` or `/scans*` |
| 404 | `SCAN_NOT_FOUND` | `/scans/{scan_id}` missing **or** owned by another user |
| 404 | `NOT_FOUND` | Unknown route |
| 405 | `METHOD_NOT_ALLOWED` | Unsupported method on a known route |
| 409 | `EMAIL_ALREADY_REGISTERED` | Duplicate email on register/profile update |
| 413 | `REQUEST_TOO_LARGE` | Body exceeds `MAX_REQUEST_BYTES` (262144 default) on protected POST routes: `/assistant/chat`, `/auth/register`, `/auth/login`, `/auth/guest` |
| 422 | `VALIDATION_ERROR` | Pydantic body/query/path validation failure |
| 422 | `INVALID_FARMING_TYPE` | Unknown/inactive farming type on register/profile update |
| 429 | `RATE_LIMITED` | Protected POST endpoint exceeded per-IP/per-path limit (`RATE_LIMIT_REQUESTS=30` per `RATE_LIMIT_WINDOW_SECONDS=60` default); includes `Retry-After` header |
| 429 | `AI_PROVIDER_RATE_LIMITED` | Upstream AI provider rate-limited the assistant |
| 502 | `AI_PROVIDER_UNAVAILABLE`, `AI_PROVIDER_AUTH_FAILED`, `AI_PROVIDER_MALFORMED_RESPONSE` | Upstream assistant provider failure |
| 504 | `AI_PROVIDER_TIMEOUT` | Upstream assistant provider timeout |
| 503 | `DATABASE_NOT_CONFIGURED` | `DATABASE_URL` explicitly unset/empty on a DB-backed route |
| 500 | `INTERNAL_ERROR` | Unexpected server error (generic message only) |

Rate limiting and body-size checks apply only to `POST /api/v1/assistant/chat`,
`POST /api/v1/auth/register`, `POST /api/v1/auth/login`, and `POST /api/v1/auth/guest`.
Other routes currently have no rate limit (see `PRODUCTION_READINESS.md`).

---

## 2. Shared data objects

### 2.1 `UserData` (public user profile — never contains password/hash)

| Field | Type | Notes |
|---|---|---|
| `id` | integer | User ID |
| `principal_type` | string | Always `"user"` |
| `full_name` | string | 2–120 chars after cleaning |
| `email` | string | Normalized lowercase, unique |
| `farming_type` | string | Canonical code, e.g. `"mixed_crops"` |
| `farming_type_label` | string | `"<name_en> (<name_ar>)"`, e.g. `"Mixed Crops (محاصيل متنوعة)"` |
| `is_active` | boolean | `true` for active accounts |
| `created_at` | string (ISO UTC) | Account creation time |
| `updated_at` | string (ISO UTC) | Last profile update time |

### 2.2 `ScanData`

| Field | Type | Notes |
|---|---|---|
| `id` | integer | Server-assigned scan record ID |
| `user_id` | integer | Owner ID from the JWT (never from the request body) |
| `crop_name` | string | 1–80 chars |
| `disease_name` | string | 1–120 chars |
| `confidence` | number | `0.0`–`1.0` inclusive |
| `image_path` | string \| null | Optional client reference; no image bytes are uploaded or fetched |
| `diagnosis_result` | any JSON value | Defaults to `{}` when omitted/null; recommended object |
| `created_at` | string (ISO UTC) | Server-assigned creation time |

### 2.3 Guest limits (exact strings current backend returns)

With default `GUEST_SESSION_EXPIRE_HOURS=24`:

```json
[
  "Guests can keep using on-device scanning, disease guides and local scan history without an account.",
  "Guest sessions cannot access cloud scan history, profile management, or any registered user's records.",
  "Guest sessions expire after 24 hour(s); request a new guest session when needed.",
  "Registering an account unlocks optional cloud scan history and profile management."
]
```

The third string changes with `GUEST_SESSION_EXPIRE_HOURS`.

---

## 3. Health endpoints (public, no auth, no envelope)

Health checks never call the external AI provider. The `database` check probes the
configured SQLAlchemy engine with `SELECT 1`; it reports reachability, **not** whether
migrations have been applied (run `alembic upgrade head` before starting).

### 3.1 `GET /api/v1/health/live`

- **Auth:** none. **Headers:** none required.
- **Request body:** none.
- **Status:** `200`.
- **Response body:**

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-16T17:24:37.997269Z"
}
```

Process-only liveness probe; never depends on DB or AI provider.

### 3.2 `GET /api/v1/health`

- **Auth:** none. **Headers:** none required.
- **Request body:** none.
- **Status:** always `200` (even when `status` is `"degraded"`).
- **Response body (database configured and reachable):**

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-16T17:24:38.009932Z",
  "checks": {
    "api": {
      "status": "ok"
    },
    "database": {
      "status": "ok"
    },
    "ai_provider": {
      "status": "ok",
      "detail": "provider=mock"
    }
  }
}
```

- When `DATABASE_URL` is explicitly unset/empty:
  `checks.database` = `{"status": "not_configured", "detail": "No backend database configured (scan history stays on-device)."}` and overall `status` remains `"ok"`.
- When a configured database is unreachable/missing:
  `checks.database` = `{"status": "unavailable", "detail": "Database is not reachable."}` and overall `status` = `"degraded"`.
- The database URL/credentials are never returned. `detail` for `ai_provider` is
  `"provider=<configured provider name>"` (`mock` by default).

### 3.3 `GET /api/v1/health/ready`

- **Auth:** none. **Headers:** none required.
- **Request body:** none.
- **Response body:** identical to `GET /api/v1/health`.
- **Status:** `200` when `checks.database.status` is `"ok"` or `"not_configured"`;
  **`503`** with the same JSON body (overall `status: "degraded"`) when the configured
  database is `"unavailable"`. The AI provider never affects readiness.

---

## 4. Authentication endpoints

All auth endpoints below use the standard `{"success": true, "data": ...}` envelope
and JSON bodies except `/auth/guest`.

### 4.1 `POST /api/v1/auth/register`

- **Auth:** public (no token).
- **Headers:** `Content-Type: application/json`.
- **Protection:** rate-limited per IP (default 30 requests / 60 seconds); body ≤ 256 KiB.
- **Request body fields:**

| Field | Type | Required | Validation / notes |
|---|---|---|---|
| `full_name` | string | **yes** | Max 120 raw; trimmed/cleaned; must be at least 2 chars after cleaning; control chars stripped; whitespace-only rejected |
| `email` | string | **yes** | Valid email (`EmailStr`); leading/trailing whitespace stripped; stored lowercase; unique case-insensitively; max 320 |
| `farming_type` | string \| null | no | Max 120; trimmed; `null`, omitted, or blank → default `mixed_crops`. Accepted if it matches an **active** farming type by canonical `code`, `name_en`, `name_ar`, `"EN (AR)"` label, or UI alias (`Fruits & Orchards`) (case-insensitive). Seeded active codes: `mixed_crops`, `fruits`, `vegetables`, `field_crops` (queryable via `GET /api/v1/farming-types`). Unknown/inactive → `422 INVALID_FARMING_TYPE`. |
| `password` | string | **yes** | 8–128 characters; hashed with Argon2id; never stored/returned/logged in plaintext |
| `confirm_password` | string | **yes** | 1–128 characters; must exactly equal `password` (mismatch → `422 VALIDATION_ERROR`, `loc: "body"`) |

Unknown JSON fields anywhere → `422 VALIDATION_ERROR`. Request body larger than
`MAX_REQUEST_BYTES` → `413 REQUEST_TOO_LARGE` before parsing.

Example request:

```json
{
  "full_name": "Amina Farmer",
  "email": "Amina@Example.com",
  "farming_type": "mixed_crops",
  "password": "StrongPass123!",
  "confirm_password": "StrongPass123!"
}
```

**Responses:**

| Status | Body |
|---|---|
| `201` | Success envelope with auth token data (below) |
| `409` | `EMAIL_ALREADY_REGISTERED` — `"An account with this email already exists."` |
| `422` | `VALIDATION_ERROR` with `details[]` |
| `422` | `INVALID_FARMING_TYPE` — `"The selected farming type is not available."` |
| `413` | `REQUEST_TOO_LARGE` — `"The request is too large."` |
| `429` | `RATE_LIMITED` with `Retry-After` — `"Too many requests. Please slow down and try again shortly."` |
| `503` | `DATABASE_NOT_CONFIGURED` — `"The database is not configured on this server."` |

`201` response body (token/timestamps dynamic):

```json
{
  "success": true,
  "data": {
    "access_token": "<user-jwt>",
    "token_type": "bearer",
    "expires_in": 3600,
    "expires_at": "2026-12-16T18:24:38.144579Z",
    "user": {
      "id": 1,
      "principal_type": "user",
      "full_name": "Amina Farmer",
      "email": "amina@example.com",
      "farming_type": "mixed_crops",
      "farming_type_label": "Mixed Crops (محاصيل متنوعة)",
      "is_active": true,
      "created_at": "2026-12-16T17:24:38.123512Z",
      "updated_at": "2026-12-16T17:24:38.123512Z"
    }
  }
}
```

The response **never** includes `password`, `confirm_password`, or `hashed_password`.

Error examples:

```json
{
  "success": false,
  "error": {
    "code": "EMAIL_ALREADY_REGISTERED",
    "message": "An account with this email already exists."
  }
}
```

```json
{
  "success": false,
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Request validation failed.",
    "details": [
      {
        "loc": "body",
        "msg": "Value error, Passwords do not match.",
        "type": "value_error"
      }
    ]
  }
}
```

```json
{
  "success": false,
  "error": {
    "code": "INVALID_FARMING_TYPE",
    "message": "The selected farming type is not available."
  }
}
```

### 4.2 `POST /api/v1/auth/login`

- **Auth:** public. **Headers:** `Content-Type: application/json`.
- **Protection:** rate-limited per IP; body ≤ 256 KiB.
- **Request body:**

| Field | Type | Required | Notes |
|---|---|---|---|
| `email` | string | **yes** | Valid email; trimmed; matched case-insensitively |
| `password` | string | **yes** | 1–128 chars |

Unknown fields rejected. Example:

```json
{
  "email": "amina@example.com",
  "password": "StrongPass123!"
}
```

**Responses:**

| Status | Body |
|---|---|
| `200` | Same `data` shape as `201` register (`access_token`, `token_type`, `expires_in`, `expires_at`, `user`) |
| `401` | `INVALID_CREDENTIALS` — `"Invalid email or password."` (identical for wrong password and unknown email) |
| `403` | `ACCOUNT_DISABLED` — `"This account is disabled."` (correct credentials for inactive account) |
| `422` | `VALIDATION_ERROR` with `details[]` |
| `413` / `429` / `503` | Same as register |

`200` body:

```json
{
  "success": true,
  "data": {
    "access_token": "<user-jwt>",
    "token_type": "bearer",
    "expires_in": 3600,
    "expires_at": "2026-12-16T18:24:39.000000Z",
    "user": {
      "id": 1,
      "principal_type": "user",
      "full_name": "Amina Farmer",
      "email": "amina@example.com",
      "farming_type": "mixed_crops",
      "farming_type_label": "Mixed Crops (محاصيل متنوعة)",
      "is_active": true,
      "created_at": "2026-12-16T17:24:38.123512Z",
      "updated_at": "2026-12-16T17:24:38.123512Z"
    }
  }
}
```

`401` error:

```json
{
  "success": false,
  "error": {
    "code": "INVALID_CREDENTIALS",
    "message": "Invalid email or password."
  }
}
```

### 4.3 `GET /api/v1/auth/me`

- **Auth:** required — **registered user or guest** Bearer token.
- **Headers:** `Authorization: Bearer <access_token>`. No body.
- **Responses:** `200` success; `401 NOT_AUTHENTICATED` / `INVALID_TOKEN` /
  `TOKEN_EXPIRED` (`WWW-Authenticate: Bearer`); `403 ACCOUNT_DISABLED`; `503`.

Registered user `200` body (`UserData`, same shape as `user` in register/login):

```json
{
  "success": true,
  "data": {
    "id": 1,
    "principal_type": "user",
    "full_name": "Amina Farmer",
    "email": "amina@example.com",
    "farming_type": "mixed_crops",
    "farming_type_label": "Mixed Crops (محاصيل متنوعة)",
    "is_active": true,
    "created_at": "2026-12-16T17:24:38.123512Z",
    "updated_at": "2026-12-16T17:24:38.123512Z"
  }
}
```

Guest token `200` body:

```json
{
  "success": true,
  "data": {
    "principal_type": "guest",
    "session_id": "e5a6c3a0-13e8-419a-b3ab-b450cf335f84",
    "created_at": "2026-12-16T17:24:38.427900Z",
    "expires_at": "2026-12-17T17:24:38.427900Z",
    "limits": [
      "Guests can keep using on-device scanning, disease guides and local scan history without an account.",
      "Guest sessions cannot access cloud scan history, profile management, or any registered user's records.",
      "Guest sessions expire after 24 hour(s); request a new guest session when needed.",
      "Registering an account unlocks optional cloud scan history and profile management."
    ]
  }
}
```

### 4.4 `POST /api/v1/auth/guest`

- **Auth:** public (no token). **Headers:** none required. **Body:** none required
  (do not send registration fields).
- **Protection:** rate-limited per IP; body ≤ 256 KiB.
- **Success `201` body:**

```json
{
  "success": true,
  "data": {
    "principal_type": "guest",
    "access_token": "<guest-jwt>",
    "token_type": "bearer",
    "expires_in": 86399,
    "expires_at": "2026-12-17T17:24:38.427900Z",
    "session_id": "e5a6c3a0-13e8-419a-b3ab-b450cf335f84",
    "limits": [
      "Guests can keep using on-device scanning, disease guides and local scan history without an account.",
      "Guest sessions cannot access cloud scan history, profile management, or any registered user's records.",
      "Guest sessions expire after 24 hour(s); request a new guest session when needed.",
      "Registering an account unlocks optional cloud scan history and profile management."
    ]
  }
}
```

| Status | Body |
|---|---|
| `201` | Guest token + session (above) |
| `413` / `429` / `503` | Same error codes as register |

Guest capabilities/limits:

- `GET /auth/me` works with the guest token.
- `/users/me` (GET/PUT) and all `/scans*` (POST/GET/GET id/DELETE) return
  **`403 REGISTERED_ACCOUNT_REQUIRED`** with message
  `"A registered account is required for this action."`.
- Guests have no `users` row, no email/full name, and cannot access any registered
  user's records. Guest sessions are temporary; no device data is stored in
  `guest_sessions` other than UUID/timestamps.

---

## 5. Profile endpoints (registered users only)

### 5.1 `GET /api/v1/users/me`

- **Auth:** registered user Bearer token only.
- **Headers:** `Authorization: Bearer <user_token>`. No body.
- **Responses:**
  - `200`: `{"success": true, "data": <UserData>}` (same object as §4.3 registered example; never contains hash)
  - `401 NOT_AUTHENTICATED` / `INVALID_TOKEN` / `TOKEN_EXPIRED` (+ `WWW-Authenticate: Bearer`)
  - `403 ACCOUNT_DISABLED` for inactive user
  - `403 REGISTERED_ACCOUNT_REQUIRED` for guest token
  - `503 DATABASE_NOT_CONFIGURED`

### 5.2 `PUT /api/v1/users/me`

- **Auth:** registered user Bearer token only.
- **Headers:** `Authorization: Bearer <user_token>`, `Content-Type: application/json`.
- **Request body:** all fields optional; omitted fields remain unchanged (an empty
  `{}` is valid and returns the current profile unchanged). Unknown fields are rejected
  with `422 VALIDATION_ERROR`.

| Field | Type | Required | Validation |
|---|---|---|---|
| `full_name` | string | no | Trimmed/cleaned; 2–120 chars |
| `email` | string | no | Valid email; trimmed; normalized lowercase; must be unique case-insensitively |
| `farming_type` | string | no | Non-empty (after trim); max 120; must match an active farming type by code/name/label (see §4.1). Invalid → `422 INVALID_FARMING_TYPE` |

Example request:

```json
{
  "full_name": "Amina Updated",
  "farming_type": "mixed_crops"
}
```

- **Success `200` body:** `{"success": true, "data": <UserData with updated values>}`.
  `created_at` stays unchanged; `updated_at` changes.
- **Responses:** `200`; `401` auth errors; `403 ACCOUNT_DISABLED` /
  `REGISTERED_ACCOUNT_REQUIRED`; `409 EMAIL_ALREADY_REGISTERED`; `422 VALIDATION_ERROR`
  / `INVALID_FARMING_TYPE`; `503 DATABASE_NOT_CONFIGURED`.
- **Not supported in this phase:** changing password (unknown field rejected with
  422); email change is immediate with no verification email; account deletion.

---

## 6. Cloud scan-history endpoints (registered users only; owner-scoped)

All `/scans*` routes require a **registered user** Bearer token. Guest tokens get
`403 REGISTERED_ACCOUNT_REQUIRED`. Every query filters by the authenticated `user_id`;
foreign and nonexistent scan IDs return the same `404 SCAN_NOT_FOUND`. The backend
stores only the result fields sent by the app; it never receives image bytes, runs
inference, or analyzes images.

### 6.1 `POST /api/v1/scans`

- **Auth:** registered user Bearer token.
- **Headers:** `Authorization: Bearer <user_token>`, `Content-Type: application/json`.
- **Request body:**

| Field | Type | Required | Validation / notes |
|---|---|---|---|
| `crop_name` | string | **yes** | Raw max 80; trimmed/cleaned; must be non-empty after cleaning |
| `disease_name` | string | **yes** | Raw max 120; trimmed/cleaned; must be non-empty after cleaning (may be `"healthy"`) |
| `confidence` | number | **yes** | Finite number, `0.0 <= confidence <= 1.0`; invalid JSON/NaN/Infinity → 422 |
| `image_path` | string \| null | no | Max 1024; cleaned; blank becomes `null`; reference string only (path/URL), no upload |
| `diagnosis_result` | any JSON value | no | Defaults to `{}`; explicit `null` also becomes `{}`; recommended object carrying `disease_id`, top predictions, local sync metadata |

Unknown JSON fields (including `user_id`, `id`, `created_at`) → `422 VALIDATION_ERROR`.
Ownership always comes from the JWT. `created_at` is server-assigned UTC.

Example request:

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

- **Responses:** `201` success envelope with `ScanData`; `401` auth errors; `403
  ACCOUNT_DISABLED` / `REGISTERED_ACCOUNT_REQUIRED`; `422 VALIDATION_ERROR`; `503
  DATABASE_NOT_CONFIGURED`. (No rate limit middleware currently applies to `/scans`.)

`201` response body:

```json
{
  "success": true,
  "data": {
    "id": 1,
    "user_id": 1,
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
    },
    "created_at": "2026-12-16T17:24:38.493912Z"
  }
}
```

Validation error example:

```json
{
  "success": false,
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Request validation failed.",
    "details": [
      {
        "loc": "body.confidence",
        "msg": "Input should be less than or equal to 1",
        "type": "less_than_equal"
      }
    ]
  }
}
```

### 6.2 `GET /api/v1/scans`

- **Auth:** registered user Bearer token.
- **Headers:** `Authorization: Bearer <user_token>`. No body.
- **Query parameters (all optional):**

| Param | Type | Default | Notes |
|---|---|---|---|
| `crop` | string ≤ 80 | none | Exact, case-insensitive match against `crop_name` (whitespace trimmed; blank ignored) |
| `date_from` | ISO-8601 string | none | `YYYY-MM-DD` → start of that UTC day `00:00:00`; full datetime parsed, naive assumed UTC, `Z` accepted; inclusive lower bound on `created_at` |
| `date_to` | ISO-8601 string | none | `YYYY-MM-DD` → end of that UTC day `23:59:59.999999`; full datetime inclusive upper bound |
| `limit` | integer | `20` | `1`–`100` inclusive |
| `offset` | integer | `0` | `>= 0` |

Compatibility aliases accepted but hidden from OpenAPI: `from_date`/`start_date` for
`date_from`, `to_date`/`end_date` for `date_to`, and `date` (exact single UTC day when
neither from nor to is given). Prefer the canonical names.

Invalid date value → `422 VALIDATION_ERROR` with `loc: "query.date_from"` (or
`"query.date_to"`) and message `"Invalid ISO-8601 date/time value."`.
`date_from > date_to` → `422 VALIDATION_ERROR` with `loc: "query.date_from"` and message
`"date_from must be earlier than or equal to date_to."`. Invalid `limit`/`offset` →
`422 VALIDATION_ERROR`.

- **Ordering:** newest first (`created_at DESC`, then `id DESC`).
- **Response `200` body:**

```json
{
  "success": true,
  "data": {
    "items": [
      {
        "id": 1,
        "user_id": 1,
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
        },
        "created_at": "2026-12-16T17:24:38.493912Z"
      }
    ],
    "total": 1,
    "limit": 20,
    "offset": 0
  }
}
```

`total` is the count of all matching records for the authenticated user, independent of
`limit`/`offset`. `items` contains only the authenticated user's records.

- **Responses:** `200`; `401` auth errors; `403 ACCOUNT_DISABLED` /
  `REGISTERED_ACCOUNT_REQUIRED`; `422` invalid filters/pagination; `503`.

### 6.3 `GET /api/v1/scans/{scan_id}`

- **Auth:** registered user Bearer token; owner only.
- **Headers:** `Authorization: Bearer <user_token>`. Path param `scan_id` integer.
- **Responses:**
  - `200`: `{"success": true, "data": <ScanData>}` exactly like the created object above
  - `401` auth errors; `403 ACCOUNT_DISABLED` / `REGISTERED_ACCOUNT_REQUIRED`
  - `404 SCAN_NOT_FOUND` — record missing **or** owned by another user:

```json
{
  "success": false,
  "error": {
    "code": "SCAN_NOT_FOUND",
    "message": "The requested scan record was not found."
  }
}
```

  - `422 VALIDATION_ERROR` if path `scan_id` is not an integer; `503`.

### 6.4 `DELETE /api/v1/scans/{scan_id}`

- **Auth:** registered user Bearer token; owner only.
- **Headers:** `Authorization: Bearer <user_token>`. No body.
- **Responses:**
  - `200` success:

```json
{
  "success": true,
  "data": {
    "deleted": true,
    "id": 1
  }
}
```

  - `401` auth errors; `403 ACCOUNT_DISABLED` / `REGISTERED_ACCOUNT_REQUIRED`
  - `404 SCAN_NOT_FOUND` for missing **or** foreign record (same body as §6.3)
  - `422 VALIDATION_ERROR` for non-integer path; `503`.

---

## 7. AI assistant endpoint (registered user JWT required)

### 7.1 `POST /api/v1/assistant/chat`

- **Auth:** registered user Bearer token required (`Authorization: Bearer <token>`;
  guests receive `403 REGISTERED_ACCOUNT_REQUIRED`, missing/invalid token → `401`).
  Persists exchanges to owned chat sessions; see [`CHAT_API.md`](CHAT_API.md) for
  `session_id` and `/api/v1/assistant/sessions*`. **Headers:** `Content-Type: application/json`,
  `Authorization: Bearer <token>`.
- **Protection:** rate-limited per IP (default 30/60s); body ≤ 256 KiB
  (`413 REQUEST_TOO_LARGE`).
- **Request body:**

| Field | Type | Required | Constraints |
|---|---|---|---|
| `message` | string | **yes** | 1–2000 chars before cleaning; whitespace-only rejected; trimmed + control chars stripped |
| `language` | `"en" \| "ar" \| "bn" \| "ur"` \| null | no | Omit/null → auto-detected from message script (Arabic → `ar`, Bengali → `bn`, otherwise `en`) |
| `context` | object \| null | no | See `DetectionContext` below; omit for general questions |
| `conversation_history` | array | no (default `[]`) | Max 20 items of `{ "role": "user" \| "assistant", "content": "1–2000 chars" }`; cleaned non-empty content |

`context` fields (all optional, unknown fields rejected):

| Field | Type | Constraints |
|---|---|---|
| `crop` | string \| null | ≤ 80 chars; trimmed/cleaned |
| `disease` | string \| null | ≤ 120 chars; trimmed/cleaned |
| `disease_id` | string \| null | ≤ 120 chars; fallback label if `disease` absent |
| `confidence` | number \| null | 0.0–1.0 |
| `top_predictions` | array | Max 3 items of `{ "disease": required string 1–120, "disease_id": optional string\|null ≤120, "confidence": optional number\|null 0.0–1.0 }` |

Unknown fields anywhere → `422 VALIDATION_ERROR`. Request example:

```json
{
  "message": "Hello",
  "language": "en"
}
```

- **Success `200` body** (`provider` and `reply` depend on configuration/context;
  `language` is the language actually used; `suggested_questions` is a list of strings):

```json
{
  "success": true,
  "data": {
    "reply": "I can help with plant-disease questions — symptoms, causes, prevention, and treatment options. For the most specific answer, scan a clear photo of the leaf in the app first, then ask about that result. Meanwhile: inspect leaves weekly, keep plants well spaced and watered at the base, remove infected leaves promptly, and consult a local agriculture expert for severe or fast-spreading problems.",
    "language": "en",
    "provider": "mock",
    "suggested_questions": [
      "What are common signs of plant disease?",
      "How often should I inspect my crops?",
      "How can I prevent leaf diseases?"
    ]
  }
}
```

Diagnosis-context example request:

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

- **Errors:**
  - `422 VALIDATION_ERROR` with `details[]`
  - `413 REQUEST_TOO_LARGE`
  - `429 RATE_LIMITED` with `Retry-After` header
  - `429 AI_PROVIDER_RATE_LIMITED` — `"The assistant is busy right now. Please try again in a moment."`
  - `502 AI_PROVIDER_UNAVAILABLE` / `AI_PROVIDER_AUTH_FAILED` — `"The assistant is temporarily unavailable. Please try again later."`
  - `502 AI_PROVIDER_MALFORMED_RESPONSE` — `"The assistant returned an unexpected response. Please try again."`
  - `504 AI_PROVIDER_TIMEOUT` — `"The assistant took too long to respond. Please try again."`
  - `500 INTERNAL_ERROR`
- The default `AI_PROVIDER=mock` returns deterministic template-based guidance (not a
  real generative model). Client timeout recommendation: connect 10 s, receive ≥ 40 s
  (backend provider timeout defaults to 30 s).

---

## 8. Non-API informational routes

| Method | Path | Auth | Response |
|---|---|---|---|
| `GET` | `/` | none | `{"service":"Plant Health Backend","version":"1.0.0","docs":"/docs","health":"/api/v1/health"}` |
| `GET` | `/docs` | none | Swagger UI HTML |
| `GET` | `/openapi.json` | none | OpenAPI 3 schema |

## 9. Farming types endpoint (`GET /api/v1/farming-types`, public)

Returns all active farming types (`mixed_crops`, `fruits`, `vegetables`, `field_crops`)
in `{"success": true, "data": {"items": [...]}}` order without requiring auth. Each
item contains `code`, `name_en`, `name_ar`, `label`, and `is_active`. See
[`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md) §3.3 for the exact response JSON.

## 10. Offline behavior summary

All `/api/v1/auth/*`, `/api/v1/users/*`, `/api/v1/scans*`, and
`/api/v1/assistant/chat` calls require network connectivity. On-device detection, local
SQLite history, and offline disease guides do **not** call the backend and must remain
fully functional with no internet, no token, and/or backend outage. Detailed behavior
and a duplicate-safe sync proposal are in
[`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md).
