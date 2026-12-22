# Authentication API

All authentication endpoints are under `/api/v1` and use the project's standard
envelopes:

```json
{"success": true, "data": { ... }}
```

```json
{"success": false, "error": {"code": "...", "message": "...", "details": [...]}}
```

Protected endpoints require:

```http
Authorization: Bearer <access_token>
```

## Registration fields (from task specification)

The task requested registration fields mapped from the auth UI design. No
registration/login/guest Figma screenshots exist in the current reference folder
(the 15 reference images cover the main offline app screens); the fields below
follow the written task specification:

- **Full Name** → `full_name`
- **Email** → `email`
- **Farming Type** → `farming_type` (optional; defaults to `mixed_crops` /
  `Mixed Crops (محاصيل متنوعة)`)
- **Password** → `password`
- **Confirm Password** → `confirm_password`

Validation rules:

- `full_name`: cleaned, at least 2 characters, max 120.
- `email`: valid email format, max 320, normalized to lowercase, unique
  case-insensitively.
- `farming_type`: active code from `farming_types` (default `mixed_crops`). For client
  convenience the backend also accepts the matching English/Arabic display name, UI
  alias (`Fruits & Orchards`), or full `"EN (AR)"` label and stores the canonical code.
  Seeded active values:
  - `mixed_crops` — `Mixed Crops (محاصيل متنوعة)` (default)
  - `fruits` — `Fruits (فواكه وبساتين)`
  - `vegetables` — `Vegetables (خضروات)`
  - `field_crops` — `Field Crops (محاصيل حقلية)`
- Active options can be retrieved publicly before registration via `GET /api/v1/farming-types`.
- `password`: 8–128 characters; hashed with **Argon2id** (`$argon2id$...`), never
  stored or logged in plaintext.
- `confirm_password`: must exactly equal `password`; never stored.
- Unknown JSON fields are rejected with `422 VALIDATION_ERROR`.

## Token model

- **JWT** signed with `JWT_SECRET_KEY` (env only), algorithm from `JWT_ALGORITHM`
  (default HS256), issuer `JWT_ISSUER`, expiration `JWT_ACCESS_TOKEN_EXPIRE_MINUTES`
  (default 60 minutes).
- Claims include `sub` (user id or guest session UUID), `role` (`user` or `guest`),
  `type`, `iss`, `iat`, `exp`, `jti`. Tokens are rejected if signature, expiry,
  issuer or role is invalid.
- Expired/invalid tokens return `401` with `WWW-Authenticate: Bearer`; clients should
  discard the token and re-login (or recreate a guest session).
- No refresh-token endpoint or server-side token revocation list is implemented in
  this phase. Access tokens expire automatically; user `is_active=false` is rejected
  immediately even if the token has not expired.

## Endpoints

### `GET /api/v1/farming-types` — `200` (public)

Returns active farming-type options for registration and profile forms without
requiring authentication or exposing user data:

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

### `POST /api/v1/auth/register` — `201`

Request:

```json
{
  "full_name": "Amina Farmer",
  "email": "amina@example.com",
  "farming_type": "mixed_crops",
  "password": "StrongPass123!",
  "confirm_password": "StrongPass123!"
}
```

Response `data`:

```json
{
  "access_token": "<jwt>",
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
```

Duplicate email (case-insensitive/whitespace-trimmed) → `409 EMAIL_ALREADY_REGISTERED`.
Invalid/unknown/inactive farming type → `422 INVALID_FARMING_TYPE`.
Validation errors → `422 VALIDATION_ERROR` with `error.details[]` (`loc`/`msg`/`type`,
never input values).

### `POST /api/v1/auth/login` — `200`

Request:

```json
{"email": "amina@example.com", "password": "StrongPass123!"}
```

Success returns the same `AuthTokenData` shape as registration. Wrong password and
unknown email both return the same generic `401 INVALID_CREDENTIALS`
(`"Invalid email or password."`). Inactive accounts return `403 ACCOUNT_DISABLED`.
Unknown-email attempts perform a dummy Argon2 verification to reduce timing leaks.

### `GET /api/v1/auth/me` — `200` (registered user or guest)

Requires `Authorization: Bearer <token>`.

Registered user `data`:

```json
{
  "id": 1,
  "principal_type": "user",
  "full_name": "Amina Farmer",
  "email": "amina@example.com",
  "farming_type": "mixed_crops",
  "farming_type_label": "Mixed Crops (محاصيل متنوعة)",
  "is_active": true,
  "created_at": "...",
  "updated_at": "..."
}
```

Guest `data`:

```json
{
  "principal_type": "guest",
  "session_id": "2f0e...-uuid",
  "created_at": "...",
  "expires_at": "...",
  "limits": [
    "Guests can keep using on-device scanning, disease guides and local scan history without an account.",
    "Guest sessions cannot access cloud scan history, profile management, or any registered user's records.",
    "Guest sessions expire after 24 hour(s); request a new guest session when needed.",
    "Registering an account unlocks optional cloud scan history and profile management."
  ]
}
```

### `POST /api/v1/auth/guest` — `201`

No body/registration required. Creates a `guest_sessions` row and returns:

```json
{
  "principal_type": "guest",
  "access_token": "<guest-jwt>",
  "token_type": "bearer",
  "expires_in": 86399,
  "expires_at": "2026-12-17T17:24:38.427900Z",
  "session_id": "2f0e...-uuid",
  "limits": ["..."]
}
```

**Guest mode / "Continue as Guest" / "المتابعة كزائر بدون تسجيل":**

- Guests can keep using **all local app functionality** offline without any token:
  on-device TFLite detection, disease guides, and local SQLite scan history.
- The guest token is a temporary online identity only; it is distinct from registered
  users (`role=guest`, no user row) and expires after
  `GUEST_SESSION_EXPIRE_HOURS`.
- Guests **cannot** access `GET/PUT /users/me` or any `/scans*` endpoint → `403
  REGISTERED_ACCOUNT_REQUIRED`. They cannot access any registered user's records.
- Guests cannot create cloud scan records in this phase; scanning/history stays local
  until the user registers/logs in. Registering unlocks optional cloud history.
- Expired/deleted guest sessions return `401 TOKEN_EXPIRED`/`INVALID_TOKEN`; the app
  can request a new guest session.

### `GET /api/v1/users/me` — `200` (registered users only)

Returns the same public `UserData` shape (includes `principal_type: "user"`), never
`hashed_password`. Guest token → `403 REGISTERED_ACCOUNT_REQUIRED`.

### `PUT /api/v1/users/me` — `200` (registered users only)

Updates any of:

- `full_name` (2–120 chars)
- `email` (valid email; normalized lowercase; duplicate → `409 EMAIL_ALREADY_REGISTERED`)
- `farming_type` (active code/name; invalid → `422 INVALID_FARMING_TYPE`)

Returns updated `UserData`. Unknown fields (including `password`/`hashed_password`)
are rejected with `422`. Omitted fields remain unchanged.

## Scan history authentication rules

All `/scans*` routes require a registered user token:

| Method | Path | Behavior |
|---|---|---|
| `POST` | `/api/v1/scans` | Save a locally produced detection result; `user_id` always comes from token |
| `GET` | `/api/v1/scans` | List only the authenticated user's records, newest first; optional `crop` and `date_from`/`date_to` (ISO-8601 date or UTC datetime) plus `limit`/`offset` |
| `GET` | `/api/v1/scans/{scan_id}` | Own record; missing **or another user's** id → `404 SCAN_NOT_FOUND` |
| `DELETE` | `/api/v1/scans/{scan_id}` | Own record; missing/foreign → `404 SCAN_NOT_FOUND`; success → `200 {"deleted": true, "id": ...}` |

Guest tokens get `403 REGISTERED_ACCOUNT_REQUIRED`. Foreign-record access uses the
same 404 as a missing record so scan IDs cannot be enumerated. Full request/response
examples are in [API_EXAMPLES.md](API_EXAMPLES.md).

## Error codes

| HTTP | `error.code` | Meaning |
|---|---|---|
| 401 | `NOT_AUTHENTICATED` | Missing/empty Bearer header |
| 401 | `INVALID_TOKEN` | Malformed, tampered, wrong-issuer/secret, missing session/user |
| 401 | `TOKEN_EXPIRED` | JWT expired or guest session expired |
| 401 | `INVALID_CREDENTIALS` | Wrong email or password (generic) |
| 403 | `ACCOUNT_DISABLED` | `is_active=false` user |
| 403 | `REGISTERED_ACCOUNT_REQUIRED` | Guest token on user/scan endpoints |
| 404 | `SCAN_NOT_FOUND` | Scan does not exist or belongs to another user |
| 409 | `EMAIL_ALREADY_REGISTERED` | Duplicate email on register/profile update |
| 422 | `VALIDATION_ERROR` | Pydantic/body/query validation failure |
| 422 | `INVALID_FARMING_TYPE` | Unknown/inactive farming type |
| 503 | `DATABASE_NOT_CONFIGURED` | `DATABASE_URL` explicitly unset/empty |

Existing assistant/health error codes remain unchanged.

## Security notes

- Argon2id password hashes; hashes/passwords/tokens/secrets never returned or logged.
- All DB access is ORM/parameterized; strict Pydantic schemas (`extra="forbid"`), text
  cleaning and length caps; SQLite FK enforcement enabled.
- Per-IP rate limiting and body-size cap apply to `POST /auth/register`, `/auth/login`,
  `/auth/guest` (plus the existing assistant endpoint), with separate counters per
  endpoint.
- CORS allows `Authorization` header and `GET/POST/PUT/DELETE/OPTIONS`.
- Production startup rejects the built-in JWT secret, the `.env.example` placeholder,
  or any secret shorter than 32 characters.
- Create a real secret: `python -c "import secrets; print(secrets.token_urlsafe(48))"`.
