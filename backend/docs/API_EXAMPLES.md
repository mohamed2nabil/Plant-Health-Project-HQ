# API Request & Response Examples (Verified)

All examples below were generated and checked against the running FastAPI app
(`backend/`, version 1.0.0) during Phase 3 verification. Field names, envelopes, status
codes and error codes are exact; **tokens, IDs, timestamps and `expires_in` are
illustrative** and vary per request. Never commit real tokens or production secrets.

- Local base URL: `http://127.0.0.1:8000`
- Android emulator base URL: `http://10.0.2.2:8000`
- Physical device on same Wi-Fi: `http://<PC-LAN-IP>:8000` (example on the dev PC:
  `http://192.168.1.2:8000`)
- API prefix: `/api/v1`
- Machine-readable collection:
  [`PlantHealth_Backend.postman_collection.json`](PlantHealth_Backend.postman_collection.json)
  + [`PlantHealth_Local.postman_environment.json`](PlantHealth_Local.postman_environment.json)
- Complete field/constraint contract: [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md)

These examples use PowerShell (`curl.exe`, available on Windows 10/11). On macOS/Linux,
use `curl` with the same arguments. Register with a fresh email if you reuse a local
database.

## 0. Health (public, no auth, no envelope)

```powershell
curl.exe http://127.0.0.1:8000/api/v1/health/live
curl.exe http://127.0.0.1:8000/api/v1/health
curl.exe http://127.0.0.1:8000/api/v1/health/ready
```

`GET /api/v1/health/live` — `200`:

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-16T17:24:37.997269Z"
}
```

`GET /api/v1/health` — `200` (with migrated SQLite/PostgreSQL configured):

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-16T17:24:38.009932Z",
  "checks": {
    "api": {"status": "ok"},
    "database": {"status": "ok"},
    "ai_provider": {"status": "ok", "detail": "provider=mock"}
  }
}
```

`GET /api/v1/health/ready` returns the same body with `200` while the configured
database is reachable. If a configured database is unavailable, `/health/ready` returns
`503` with overall `status: "degraded"` and
`checks.database: {"status": "unavailable", "detail": "Database is not reachable."}`.
If `DATABASE_URL` is explicitly empty, `checks.database` is
`{"status": "not_configured", "detail": "No backend database configured (scan history stays on-device)."}`
and `/health/ready` stays `200`.

## 0.5 Farming Types — `GET /api/v1/farming-types` (public)

```powershell
curl.exe -i http://127.0.0.1:8000/api/v1/farming-types
```

`200 OK`:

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

## 1. Register — `POST /api/v1/auth/register`

```powershell
$body = @'
{
  "full_name": "Amina Farmer",
  "email": "amina@example.com",
  "farming_type": "mixed_crops",
  "password": "StrongPass123!",
  "confirm_password": "StrongPass123!"
}
'@
Set-Content -Path register.json -Value $body -Encoding utf8
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/auth/register `
  -H "Content-Type: application/json" --data-binary "@register.json"
```

`201 Created`:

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

- `email` is trimmed and normalized to lowercase; stored unique case-insensitively.
- Accepted `farming_type` values (trimmed, case-insensitive): `mixed_crops`,
  `Mixed Crops`, `محاصيل متنوعة`, `Mixed Crops (محاصيل متنوعة)`; omitted/null/blank
  defaults to `mixed_crops`.
- `password` is 8–128 characters and hashed with Argon2id; never returned or logged.
- Unknown JSON fields are rejected with `422 VALIDATION_ERROR`.

Duplicate email `409 Conflict`:

```json
{
  "success": false,
  "error": {
    "code": "EMAIL_ALREADY_REGISTERED",
    "message": "An account with this email already exists."
  }
}
```

Password/confirm mismatch `422` (validation details contain only `loc`, `msg`, `type`):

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

Invalid farming type `422`:

```json
{
  "success": false,
  "error": {
    "code": "INVALID_FARMING_TYPE",
    "message": "The selected farming type is not available."
  }
}
```

## 2. Login — `POST /api/v1/auth/login`

```powershell
$login = '{"email":"amina@example.com","password":"StrongPass123!"}'
Set-Content -Path login.json -Value $login -Encoding utf8
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/auth/login `
  -H "Content-Type: application/json" --data-binary "@login.json"
```

`200 OK` — same `data` shape as registration (`access_token`, `token_type`, `expires_in`,
`expires_at`, `user`). Wrong password or unknown email returns the same generic response
(`401`):

```json
{
  "success": false,
  "error": {
    "code": "INVALID_CREDENTIALS",
    "message": "Invalid email or password."
  }
}
```

Correct credentials for a disabled account return `403` `ACCOUNT_DISABLED`
(`"This account is disabled."`).

## 3. Current identity & profile

```powershell
curl.exe -i http://127.0.0.1:8000/api/v1/auth/me -H "Authorization: Bearer <TOKEN>"
curl.exe -i http://127.0.0.1:8000/api/v1/users/me -H "Authorization: Bearer <TOKEN>"

$update = '{"full_name":"Amina Updated","farming_type":"mixed_crops"}'
Set-Content -Path update.json -Value $update -Encoding utf8
curl.exe -i -X PUT http://127.0.0.1:8000/api/v1/users/me `
  -H "Authorization: Bearer <TOKEN>" `
  -H "Content-Type: application/json" --data-binary "@update.json"
```

- `GET /auth/me` works with a **user or guest** token.
- `GET /users/me` and `PUT /users/me` require a **registered user** token; guests get
  `403 REGISTERED_ACCOUNT_REQUIRED`.
- `PUT /users/me` accepts any subset of `full_name`, `email`, `farming_type`; omitted
  fields stay unchanged. Unknown fields (including `password`) → `422 VALIDATION_ERROR`;
  duplicate email → `409 EMAIL_ALREADY_REGISTERED`.

`GET /api/v1/users/me` (and user `GET /api/v1/auth/me`) — `200`:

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

`PUT /api/v1/users/me` — `200`:

```json
{
  "success": true,
  "data": {
    "id": 1,
    "principal_type": "user",
    "full_name": "Amina Updated",
    "email": "amina@example.com",
    "farming_type": "mixed_crops",
    "farming_type_label": "Mixed Crops (محاصيل متنوعة)",
    "is_active": true,
    "created_at": "2026-12-16T17:24:38.123512Z",
    "updated_at": "2026-12-16T17:25:10.000000Z"
  }
}
```

Missing token `401` (response also includes header `WWW-Authenticate: Bearer`):

```json
{
  "success": false,
  "error": {
    "code": "NOT_AUTHENTICATED",
    "message": "Authentication is required."
  }
}
```

Other auth failures (all `401` + `WWW-Authenticate: Bearer`, except the `403`):
`INVALID_TOKEN` (malformed/tampered/unknown user/missing guest session),
`TOKEN_EXPIRED` (expired JWT or guest session), `403 ACCOUNT_DISABLED`,
`403 REGISTERED_ACCOUNT_REQUIRED`.

## 4. Guest session — `POST /api/v1/auth/guest`

Send no body and no Authorization header.

```powershell
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/auth/guest
```

`201 Created`:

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

`GET /api/v1/auth/me` with the guest token — `200`:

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

Guest token on `/users/me` (GET/PUT) or any `/scans*` route — `403`:

```json
{
  "success": false,
  "error": {
    "code": "REGISTERED_ACCOUNT_REQUIRED",
    "message": "A registered account is required for this action."
  }
}
```

Guest sessions expire after `GUEST_SESSION_EXPIRE_HOURS` (default 24). There is no
refresh endpoint; request a new guest session when needed. Local scanning/history/guides
need no token at all and keep working offline.

## 5. Cloud scan history (registered user only)

### 5.1 Create scan — `POST /api/v1/scans`

```powershell
$scan = @'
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
      {"disease": "Septoria Leaf Spot", "confidence": 0.11},
      {"disease": "Target Spot", "confidence": 0.03}
    ]
  }
}
'@
Set-Content -Path scan.json -Value $scan -Encoding utf8
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/scans `
  -H "Authorization: Bearer <TOKEN>" `
  -H "Content-Type: application/json" --data-binary "@scan.json"
```

Required: `crop_name` (1–80 chars), `disease_name` (1–120 chars), `confidence`
(`0.0`–`1.0` inclusive). Optional: `image_path` (string/null, max 1024 chars; reference
only, no upload), `diagnosis_result` (any JSON, default `{}`; explicit `null` becomes
`{}`). Ownership comes only from the Bearer token; unknown fields such as `user_id` are
rejected with `422 VALIDATION_ERROR`.

`201 Created`:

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
        {"disease": "Septoria Leaf Spot", "confidence": 0.11},
        {"disease": "Target Spot", "confidence": 0.03}
      ]
    },
    "created_at": "2026-12-16T17:24:38.493912Z"
  }
}
```

Validation example (`confidence: 1.5`) — `422`:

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

### 5.2 List / filter — `GET /api/v1/scans`

```powershell
# All own scans (default limit=20, newest first)
curl.exe -i "http://127.0.0.1:8000/api/v1/scans" -H "Authorization: Bearer <TOKEN>"

# Crop filter (case-insensitive exact) + inclusive UTC date range
curl.exe -i "http://127.0.0.1:8000/api/v1/scans?crop=Tomato&date_from=2026-12-01&date_to=2026-12-31" `
  -H "Authorization: Bearer <TOKEN>"

# Pagination
curl.exe -i "http://127.0.0.1:8000/api/v1/scans?limit=10&offset=0" -H "Authorization: Bearer <TOKEN>"
```

Query parameters (all optional): `crop` (max 80, case-insensitive exact match),
`date_from` / `date_to` (ISO-8601; `YYYY-MM-DD` bounds cover the whole UTC day
inclusively; naive datetimes assumed UTC), `limit` (1–100, default 20), `offset`
(≥ 0, default 0). Hidden compatibility aliases are also accepted: `from_date` /
`start_date` for `date_from`, `to_date` / `end_date` for `date_to`, and `date` for an
exact single UTC day. Invalid values or `date_from > date_to` → `422 VALIDATION_ERROR`.

`200 OK`:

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
            {"disease": "Early Blight", "confidence": 0.84}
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

Ordering is newest first (`created_at DESC`, then `id DESC`). `total` counts all matching
records for the authenticated user independent of `limit`/`offset`.

### 5.3 Get one — `GET /api/v1/scans/{scan_id}`

```powershell
curl.exe -i http://127.0.0.1:8000/api/v1/scans/1 -H "Authorization: Bearer <TOKEN>"
```

`200 OK` returns the same `ScanData` object shape as the create response. A nonexistent
ID **or** a scan owned by another user returns the same `404` (no ID enumeration):

```json
{
  "success": false,
  "error": {
    "code": "SCAN_NOT_FOUND",
    "message": "The requested scan record was not found."
  }
}
```

### 5.4 Delete one — `DELETE /api/v1/scans/{scan_id}`

```powershell
curl.exe -i -X DELETE http://127.0.0.1:8000/api/v1/scans/1 -H "Authorization: Bearer <TOKEN>"
```

`200 OK`:

```json
{
  "success": true,
  "data": {
    "deleted": true,
    "id": 1
  }
}
```

Missing/foreign ID → `404 SCAN_NOT_FOUND` (same body as above). No server-side duplicate
detection or idempotency key exists; see duplicate-avoiding sync recommendations in
[`FLUTTER_INTEGRATION.md`](FLUTTER_INTEGRATION.md).

## 6. AI Assistant — `POST /api/v1/assistant/chat` (registered user Bearer token required)

Requires `Authorization: Bearer <TOKEN>` (registered user; guests receive `403 REGISTERED_ACCOUNT_REQUIRED`).
Responses include additive `session_id`, `user_message_id`, and `assistant_message_id` fields; see [`CHAT_API.md`](CHAT_API.md) for persistent session endpoints.

### 6.1 Minimal request

```powershell
$chat = '{"message":"Hello","language":"en"}'
Set-Content -Path chat.json -Value $chat -Encoding utf8
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/assistant/chat `
  -H "Authorization: Bearer <TOKEN>" `
  -H "Content-Type: application/json" --data-binary "@chat.json"
```

`200 OK` (mock provider; `provider` is `"mock"` locally):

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
    ],
    "session_id": "11111111-2222-3333-4444-555555555555",
    "user_message_id": "22222222-3333-4444-5555-666666666666",
    "assistant_message_id": "33333333-4444-5555-6666-777777777777"
  }
}
```

### 6.2 Request with diagnosis context and Top-3 predictions

```powershell
$chat = @'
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
'@
Set-Content -Path chat.json -Value $chat -Encoding utf8
curl.exe -i -X POST http://127.0.0.1:8000/api/v1/assistant/chat `
  -H "Authorization: Bearer <TOKEN>" `
  -H "Content-Type: application/json" --data-binary "@chat.json"
```

Request fields: `message` required (1–2000 chars, non-blank); `language` optional
(`en` | `ar` | `bn` | `ur`; auto-detected from script if omitted); `context` optional
(`crop` ≤ 80, `disease` ≤ 120, `disease_id` ≤ 120, `confidence` 0.0–1.0,
`top_predictions` max 3 of `{disease, disease_id?, confidence?}`); `conversation_history`
optional (max 20 turns of `{role: "user" | "assistant", content: 1–2000 chars}`).
Unknown fields → `422 VALIDATION_ERROR`.

Full verbatim English and Arabic replies and all assistant failure modes are in
[`HANDOFF_FLUTTER.md`](HANDOFF_FLUTTER.md) and the complete schema/error contract is in
[`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md).

## 7. Common error envelope & limits

Every non-health error uses:

```json
{
  "success": false,
  "error": {
    "code": "ERROR_CODE",
    "message": "Client-safe message."
  }
}
```

- Validation errors add `error.details: [{loc, msg, type}]` (no input values echoed).
- `POST /assistant/chat`, `POST /auth/register`, `POST /auth/login`, and
  `POST /auth/guest` are rate-limited per client IP (default 30 requests / 60 s) and
  capped at `MAX_REQUEST_BYTES` (default 262144 bytes / 256 KiB). Exceeding the limit
  returns `413 REQUEST_TOO_LARGE` or `429 RATE_LIMITED` with a `Retry-After` header.
- Other protected endpoints have no rate limit yet and rely on HTTP server/proxy limits
  in production.
- Full error-code table: [`FLUTTER_API_CONTRACT.md`](FLUTTER_API_CONTRACT.md) §1.5–1.6.
