# Plant Health — Backend

FastAPI backend that adds **online services only** to the Flutter plant-disease app:
health monitoring, a context-aware AI assistant, account/guest authentication with
profile management, and optional cloud scan-history sync for registered users. The
existing on-device TensorFlow Lite detection (MobileNetV2-based, 38 classes / 14 crops) and the app's
local SQLite scan history are **unchanged and fully offline** — nothing in this backend
replaces them. The backend stores scan **results** sent by the app; it never uploads or
analyzes images.

- Flutter reference: https://github.com/hit1363/multi_crop_disease_detector_app
- Model-training reference: https://github.com/hit1363/An-Efficient-Multi-Crop-Leaf-Disease-Detection-System
- Flutter integration contract: [`docs/FLUTTER_INTEGRATION.md`](docs/FLUTTER_INTEGRATION.md)
- Complete API contract (all endpoints/fields/errors): [`docs/FLUTTER_API_CONTRACT.md`](docs/FLUTTER_API_CONTRACT.md)
- Flutter handoff package + checklist: [`docs/HANDOFF_FLUTTER.md`](docs/HANDOFF_FLUTTER.md)
- Postman collection (all endpoints, in `docs/`): [`docs/PlantHealth_Backend.postman_collection.json`](docs/PlantHealth_Backend.postman_collection.json) + [`docs/PlantHealth_Local.postman_environment.json`](docs/PlantHealth_Local.postman_environment.json)
- Production readiness review: [`docs/PRODUCTION_READINESS.md`](docs/PRODUCTION_READINESS.md)
- Database setup (SQLite/PostgreSQL, Alembic): [`docs/DATABASE_SETUP.md`](docs/DATABASE_SETUP.md)
- Authentication / guest / scan API contract: [`docs/AUTHENTICATION_API.md`](docs/AUTHENTICATION_API.md)
- Request/response examples (curl + JSON): [`docs/API_EXAMPLES.md`](docs/API_EXAMPLES.md)
- Phase 1 inspection & implementation plan/status: [`docs/BACKEND_DATABASE_PLAN.md`](docs/BACKEND_DATABASE_PLAN.md)
- Inspection & planning report: [`docs/INSPECTION_REPORT.md`](docs/INSPECTION_REPORT.md)
- Figma screenshots (15/15 visually inspected): [`docs/FIGMA_INSPECTION_CHECKLIST.md`](docs/FIGMA_INSPECTION_CHECKLIST.md)
- Figma-vs-backend gap analysis: [`docs/FIGMA_COMPARISON_REPORT.md`](docs/FIGMA_COMPARISON_REPORT.md)

## Project structure

```
backend/
├── alembic.ini / alembic/       # migrations (0001_initial, 0002_chat_persistence, 0003_farming_types, 0004_scan_client_scan_id)
├── app/
│   ├── main.py                  # app factory, lifespan, CORS, exception handlers, DB engine lifecycle
│   ├── core/                    # config, logging, exceptions, security (Argon2id + JWT), middleware
│   ├── db/                      # SQLAlchemy 2 base/session, models (users, farming_types,
│   │                            #   guest_sessions, scan_records, chat_sessions, chat_messages), seed
│   ├── api/v1/                  # versioned routes: health, assistant, chat_sessions, auth, farming_types, users, scans
│   ├── schemas/                 # Pydantic request/response models
│   ├── services/
│   │   ├── assistant_service.py # prompt building + provider call
│   │   ├── auth_service.py      # register/login/guest/profile/token resolution
│   │   ├── scan_service.py      # owner-scoped cloud scan history
│   │   ├── health_service.py    # dependency checks (never calls the AI provider)
│   │   └── ai_provider/         # base interface, mock, OpenAI-compatible, factory
│   └── utils/                   # language detection, input sanitization, UTC time helpers
├── tests/                       # pytest suite (isolated temp SQLite; mocked providers, no network)
├── docs/                        # Flutter integration + DB/auth/API docs + inspection reports
├── index.py                     # Vercel FastAPI entry point (exports app from app.main)
├── vercel.json                  # Vercel framework configuration
├── chat_demo.html               # legacy chatbot demo page (kept for reference)
├── database/schema.sql          # legacy Supabase chat schema (superseded by Alembic 0002)
├── .env.example
├── requirements.txt             # runtime dependencies
├── requirements-dev.txt         # + pytest
└── README.md
```

## Quick start (local development)

Requires Python 3.10+.

```bash
cd backend
python -m venv .venv

# Windows
.\.venv\Scripts\activate
# macOS/Linux
# source .venv/bin/activate

pip install -r requirements-dev.txt
copy .env.example .env        # Windows  (macOS/Linux: cp .env.example .env)

# Create/upgrade the local SQLite database (default: sqlite:///./plant_health.db)
python -m alembic upgrade head
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Then open:

- Swagger UI: http://127.0.0.1:8000/docs
- OpenAPI JSON: http://127.0.0.1:8000/openapi.json
- Health: http://127.0.0.1:8000/api/v1/health (database check should read `ok`)

With the default `AI_PROVIDER=mock` the assistant answers locally and deterministically,
with no API key and no internet access. `DATABASE_URL` defaults to
`sqlite:///./plant_health.db`; set it to `postgresql+psycopg://...` for PostgreSQL (same
Alembic command). Setting `DATABASE_URL=` (empty) disables DB-backed routes
(`503 DATABASE_NOT_CONFIGURED`) while health/assistant keep working. See
[`docs/DATABASE_SETUP.md`](docs/DATABASE_SETUP.md).

## Run the tests

```powershell
# From backend/ (UTF-8 needed on Windows for Arabic literals in tests)
$env:PYTHONIOENCODING='utf-8'
.\\.venv\\Scripts\\python.exe -m pytest -q
```

The suite uses FastAPI's `TestClient`, isolated temporary SQLite files and mocked
providers — it needs no real credentials and no network access. Current status:
**158 passed** (1 warning: pre-existing Starlette/httpx deprecation warning).

## API reference

All endpoints are versioned under `/api/v1`. Interactive documentation is available at
`/docs`; everything below is also described in the Flutter integration guide.

### GET /api/v1/health/live — liveness

Process-only probe; never depends on external services.

```json
{"status": "ok", "service": "Plant Health Backend",
 "version": "1.0.0", "timestamp": "2026-12-08T09:47:15.279728Z"}
```

### GET /api/v1/health — overall health

HTTP 200 even when a configured dependency is down; check `status`
(`ok` / `degraded`) and the per-check `checks` object. With the default
`DATABASE_URL=sqlite:///./plant_health.db`, migrate first (`alembic upgrade head`);
the database check probes the configured SQLAlchemy engine with `SELECT 1` and
reports `ok` or `unavailable` without exposing the URL. When `DATABASE_URL` is
explicitly empty, it reports `not_configured` (tests/health-only mode).

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-08T09:47:15.325736Z",
  "checks": {
    "api": {"status": "ok"},
    "database": {"status": "ok"},
    "ai_provider": {"status": "ok", "detail": "provider=mock"}
  }
}
```

### GET /api/v1/health/ready — readiness

Same body as `/health`, but returns **503** when a required configured dependency
(e.g. a configured SQLite database file) is unavailable. The AI provider's availability
never affects readiness.

### POST /api/v1/assistant/chat — AI assistant

Requires a registered user Bearer token (`Authorization: Bearer <access_token>`);
guests receive `403 REGISTERED_ACCOUNT_REQUIRED`. Successful exchanges persist to the
supplied `session_id` or a newly created session (see [`docs/CHAT_API.md`](docs/CHAT_API.md)).

```jsonc
// Request
{
  "message": "How can I treat early blight in tomatoes?",
  "language": "en",                    // optional: en | ar | bn | ur (auto-detected if omitted)
  "context": {                         // optional; mirrors the app's ScanRecord/Prediction
    "crop": "Tomato",
    "disease": "Early Blight",
    "disease_id": "tomato_early_blight",
    "confidence": 0.84,                // 0.0–1.0 ("Model Match Score")
    "top_predictions": [               // optional Top-3 from the Preliminary Result screen
      { "disease": "Early Blight", "confidence": 0.84 },
      { "disease": "Septoria Leaf Spot", "confidence": 0.11 },
      { "disease": "Target Spot", "confidence": 0.03 }
    ]
  },
  "conversation_history": [],          // optional, max 20 turns of {role: user|assistant, content}
  "session_id": null                   // optional owned session UUID; omit to start a new session
}
```

```jsonc
// Response (200)
{
  "success": true,
  "data": {
    "reply": "Based on the preliminary on-device visual match (confidence 84%), your Tomato may be affected by \"Early Blight\"....",
    "language": "en",
    "provider": "mock",
    "suggested_questions": [
      "What causes it?",
      "How can I prevent it?",
      "What symptoms should I look for?"
    ],
    "session_id": "uuid",
    "user_message_id": "uuid",
    "assistant_message_id": "uuid"
  }
}
```

Limits: message and each history turn ≤ 2000 characters; history ≤ 20 turns;
request body ≤ 256 KiB (configurable). Unknown JSON fields are rejected.

### Authentication, guest mode, profile and cloud scan history

All new routes use the same success/error envelopes and require
`Authorization: Bearer <access_token>` where protected. Full contracts and examples:
[`docs/AUTHENTICATION_API.md`](docs/AUTHENTICATION_API.md) and
[`docs/API_EXAMPLES.md`](docs/API_EXAMPLES.md).

| Method | Path | Auth | Summary |
|---|---|---|---|
| `GET` | `/api/v1/farming-types` | Public | List active farming types (`mixed_crops`, `fruits`, `vegetables`, `field_crops`) |
| `POST` | `/api/v1/auth/register` | Public (rate-limited) | Register (Full Name, Email, Farming Type, Password, Confirm Password); returns JWT + profile (`201`) |
| `POST` | `/api/v1/auth/login` | Public (rate-limited) | Email/password login; returns JWT + profile (`200`) |
| `GET` | `/api/v1/auth/me` | User or guest Bearer | Registered profile or guest session info/limits |
| `POST` | `/api/v1/auth/guest` | Public (rate-limited) | Create temporary guest session/token (`201`); no registration |
| `GET` | `/api/v1/users/me` | Registered user only | Own profile (never hash); guest → `403 REGISTERED_ACCOUNT_REQUIRED` |
| `PUT` | `/api/v1/users/me` | Registered user only | Update `full_name`, `email`, `farming_type` |
| `POST` | `/api/v1/scans` | Registered user only | Save a locally produced scan result (`201`); `user_id` comes from token only |
| `GET` | `/api/v1/scans` | Registered user only | List own scans newest-first; filters `crop`, `date_from`/`date_to`; `limit`/`offset` |
| `GET` | `/api/v1/scans/{scan_id}` | Owner only | Own scan; missing/foreign → `404 SCAN_NOT_FOUND` |
| `DELETE` | `/api/v1/scans/{scan_id}` | Owner only | Delete own scan; returns `{deleted: true, id}` |
| `POST` | `/api/v1/assistant/sessions` | Registered user only | Create persistent chat session (`201`); guest → `403` |
| `GET` | `/api/v1/assistant/sessions` | Registered user only | List own chat sessions |
| `GET` | `/api/v1/assistant/sessions/{session_id}` | Owner only | Own chat session; missing/foreign → `404 CHAT_SESSION_NOT_FOUND` |
| `GET` | `/api/v1/assistant/sessions/{session_id}/messages` | Owner only | Own chat session message history (oldest-first) |
| `DELETE` | `/api/v1/assistant/sessions/{session_id}` | Owner only | Delete own chat session and cascade messages |

Key behaviors:

- **Passwords:** hashed with Argon2id (`argon2-cffi`); hashes/passwords are never
  stored in plaintext or returned/logged.
- **JWT:** signed with `JWT_SECRET_KEY` (env only; production rejects the development
  placeholder or secrets < 32 chars), issuer/expiry validated; user tokens carry an
  integer user id, guest tokens carry a guest session UUID.
- **Farming types:** extensible `farming_types` table seeded with `mixed_crops` =
  `Mixed Crops (محاصيل متنوعة)` (the registration default), `fruits` = `Fruits (فواكه وبساتين)`,
  `vegetables` = `Vegetables (خضروات)`, and `field_crops` = `Field Crops (محاصيل حقلية)`.
  Clients can retrieve active choices via `GET /api/v1/farming-types` and may send the code
  or matching display name; canonical codes are stored.
- **Registration fields follow the written task spec** (Full Name, Email, Farming Type,
  Password, Confirm Password) because no registration/login/guest Figma screenshots
  exist in the provided 15 reference images.
- **Guest mode** ("Continue as Guest" / "المتابعة كزائر بدون تسجيل"): guests keep using
  offline scanning, guides and local history without any token; the optional guest
  token is temporary (`GUEST_SESSION_EXPIRE_HOURS`, default 24h) and blocked from
  `/users/me` and all `/scans*` routes.
- **Cloud scan history** stores only results sent by the mobile app (crop, disease,
  confidence, optional `image_path` reference, optional `diagnosis_result` JSON). No
  image upload or server-side inference exists; local SQLite remains the source of
  truth offline.

## Database & migrations

SQLAlchemy 2 + Alembic. Default local SQLite at `backend/plant_health.db` (ignored by
Git); PostgreSQL via `DATABASE_URL=postgresql+psycopg://...`. Tables: `users`,
`farming_types`, `guest_sessions`, `scan_records`, `chat_sessions`, `chat_messages` with
indexes, foreign keys (SQLite `PRAGMA foreign_keys=ON`), and check constraints. Schema
details, setup commands and reset instructions are in
[`docs/DATABASE_SETUP.md`](docs/DATABASE_SETUP.md).

```powershell
# From backend/
.\.venv\Scripts\python.exe -m alembic upgrade head
.\.venv\Scripts\python.exe -m alembic current   # 0003_farming_types (head)
```

## AI provider configuration

Providers are selected by environment variable only — no code changes, and routes never
know which provider is active. **API keys exist only on this backend; the Flutter app
must never contain a provider key.**

| Variable | Default | Meaning |
|---|---|---|
| `AI_PROVIDER` | `mock` | `mock` or `openai_compatible` |
| `AI_API_KEY` | *(unset)* | Secret key for the provider (server-side only) |
| `AI_BASE_URL` | `https://api.openai.com/v1` | API base URL |
| `AI_MODEL` | `gpt-4o-mini` | Model name |
| `AI_TIMEOUT_SECONDS` | `30` | Per-request provider timeout |
| `AI_MAX_TOKENS` | `2000` | Max reply tokens |
| `AI_TEMPERATURE` | `0.3` | Sampling temperature |

**Mock provider (default):** deterministic and context-aware; answers in English,
Arabic, Bangla, or Urdu using the detection context; needs no key/network. Ideal for
local development and tests.

**OpenAI-compatible provider:** point `AI_BASE_URL`/`AI_MODEL`/`AI_API_KEY` at any
chat-completions endpoint — OpenAI, OpenRouter, Groq, a local Ollama server
(`http://localhost:11434/v1`), etc. If `AI_PROVIDER=openai_compatible` but no key is
set, the backend logs a warning and falls back to the mock provider.

Example (`.env`):

```ini
AI_PROVIDER=openai_compatible
AI_API_KEY=sk-your-real-key-here
AI_BASE_URL=https://api.openai.com/v1
AI_MODEL=gpt-4o-mini
```

Provider failures are mapped to client-safe errors (see below); provider response
bodies and credentials are never forwarded to the client.

## Configuration reference

All settings come from the environment / `.env` (see `.env.example` for the annotated
list): `APP_NAME`, `APP_VERSION`, `ENVIRONMENT`, `HOST`, `PORT`, `CORS_ORIGINS`
(comma-separated; `"*"` for local dev — restrict in production; wildcard keeps
`allow_credentials` off), `LOG_LEVEL`, the `AI_*` provider settings above, the
protection settings `RATE_LIMIT_REQUESTS` (default 30),
`RATE_LIMIT_WINDOW_SECONDS` (default 60), `MAX_REQUEST_BYTES` (default 262144), and:

| Variable | Default | Notes |
|---|---|---|
| `DATABASE_URL` | `sqlite:///./plant_health.db` | SQLite dev default; `postgresql+psycopg://...` for PostgreSQL; empty → `None`/`not_configured` |
| `JWT_SECRET_KEY` | dev-only placeholder | **Must be a strong 32+ char secret in production**; generate with `python -c "import secrets; print(secrets.token_urlsafe(48))"` |
| `JWT_ALGORITHM` | `HS256` | HS256/HS384/HS512 |
| `JWT_ACCESS_TOKEN_EXPIRE_MINUTES` | `60` | User access token lifetime |
| `JWT_ISSUER` | `plant-health-backend` | Validated on token decode |
| `GUEST_SESSION_EXPIRE_HOURS` | `24` | Guest token and DB session lifetime |

## Errors

Every error uses one envelope:

```json
{"success": false, "error": {"code": "AI_PROVIDER_TIMEOUT",
                              "message": "The assistant took too long to respond. Please try again."}}
```

| HTTP | Code | Meaning |
|---|---|---|
| 401 | `NOT_AUTHENTICATED` / `INVALID_TOKEN` / `TOKEN_EXPIRED` | Missing, malformed/tampered, or expired Bearer token (`WWW-Authenticate: Bearer`) |
| 401 | `INVALID_CREDENTIALS` | Wrong email or password (same generic response for both) |
| 403 | `ACCOUNT_DISABLED` | Inactive account |
| 403 | `REGISTERED_ACCOUNT_REQUIRED` | Guest token on registered-only `/users/me` or `/scans*` |
| 404 | `SCAN_NOT_FOUND` | Scan missing **or** owned by another user (no ID enumeration) |
| 409 | `EMAIL_ALREADY_REGISTERED` | Duplicate email on register/profile update |
| 422 | `INVALID_FARMING_TYPE` | Unknown/inactive farming type |
| 503 | `DATABASE_NOT_CONFIGURED` | `DATABASE_URL` explicitly unset/empty on DB-backed routes |
| 413 | `REQUEST_TOO_LARGE` | Body exceeds `MAX_REQUEST_BYTES` |
| 422 | `VALIDATION_ERROR` | Invalid/missing fields (`error.details[]` lists `loc`/`msg`/`type` only) |
| 429 | `RATE_LIMITED` | Per-IP rate limit exceeded on assistant/auth POST endpoints (see `Retry-After` header) |
| 429 | `AI_PROVIDER_RATE_LIMITED` | Upstream provider rate-limited the request |
| 502 | `AI_PROVIDER_UNAVAILABLE` | Provider unreachable/down |
| 502 | `AI_PROVIDER_AUTH_FAILED` | Provider rejected credentials (details kept server-side) |
| 502 | `AI_PROVIDER_MALFORMED_RESPONSE` | Provider returned an unusable response |
| 504 | `AI_PROVIDER_TIMEOUT` | Provider exceeded `AI_TIMEOUT_SECONDS` |
| 404 / 405 | `NOT_FOUND` / `METHOD_NOT_ALLOWED` | Routing errors |
| 500 | `INTERNAL_ERROR` | Unexpected server error (generic message only) |

Clients should treat any assistant failure as "assistant unavailable" and fall back to
the app's built-in offline disease/treatment content — detection is never affected.

## Security notes

- All input is validated with Pydantic (strict schemas, length caps, unknown-field
  rejection) and sanitized (control characters stripped).
- Passwords use Argon2id; JWTs are validated for signature, algorithm, issuer, expiry
  and role; inactive users are rejected immediately even with an unexpired token.
- Per-IP rate limiting and a hard request-size cap protect the assistant and auth POST
  endpoints (separate counters per endpoint, in-memory per process).
- Authorization is enforced in queries: scan reads/deletes filter by
  `id AND user_id = <authenticated user>`; foreign ids return the same 404 as missing
  ones.
- Secrets (`JWT_SECRET_KEY`, `AI_API_KEY`, database credentials) come only from
  environment variables and are never logged or returned. Health never echoes DB URLs.
- Online assistant chat (`/assistant/chat`), chat sessions (`/assistant/sessions*`),
  profile, and scan routes all require a registered-user token (guests receive `403` and
  continue using on-device/offline guidance). Public lookup `/farming-types` returns only
  active farming-type definitions.
- CORS allows `Authorization` and `GET/POST/PUT/DELETE/OPTIONS`; wildcard-origin
  defaults keep credentials off.

## Limitations

- The rate limiter is in-memory per process (correct for a single instance; swap the
  middleware's store for Redis if ever scaled horizontally).
- No refresh-token endpoint or server-side token revocation list; access tokens expire,
  and disabling a user blocks future requests immediately.
- Cloud scan history stores results only (no image uploads, no server-side inference);
  the app's on-device SQLite history remains the offline source of truth.
- `PUT /users/me` allows updating `email` without a verification email flow; password
  changes are not implemented in this phase.
- With the mock provider, answers are template-based guidance, not a generative model.
- The online Figma URL is JavaScript-only and could not be read programmatically;
  the 15 exported screenshots in `docs/figma-reference/` were later provided and
  visually inspected 15/15 (see `docs/FIGMA_INSPECTION_CHECKLIST.md`). No
  registration/login/guest screenshots exist among them; auth fields follow the
  written task specification.
- **Flutter connectivity was not tested** in this phase; no Flutter files were changed.

## Flutter integration

See [`docs/FLUTTER_INTEGRATION.md`](docs/FLUTTER_INTEGRATION.md) for base URLs per
environment, Windows startup/firewall/LAN instructions, auth/guest flows, cloud
scan-sync mapping, offline/online behavior, duplicate-safe sync recommendations,
timeout guidance, error handling, and a suggested (not applied) Dart client. For the
complete handoff (endpoint contract, verified examples, Postman package, checklist),
see [`docs/HANDOFF_FLUTTER.md`](docs/HANDOFF_FLUTTER.md),
[`docs/FLUTTER_API_CONTRACT.md`](docs/FLUTTER_API_CONTRACT.md), and the Phase 3 Postman
files under `docs/` (the earlier assistant-only files in `postman/` remain unchanged).

**Phase 9.1 verification snapshot:** **158 passed** in the isolated backend pytest suite;
Alembic migrations through `0003_farming_types` verified on fresh SQLite (`upgrade`,
`downgrade`, and offline PostgreSQL SQL generation); `GET /api/v1/farming-types` and all
four Flutter-aligned farming types (`mixed_crops`, `fruits`, `vegetables`, `field_crops`)
verified. Remote Supabase `0002_chat_persistence` was verified in Phase 8.3 (`0003_farming_types`
is pending explicit approval before remote apply), and manual Swagger + Supabase delivery
verification remains preserved for final delivery. See [`docs/PRODUCTION_READINESS.md`](docs/PRODUCTION_READINESS.md)
and [`docs/CHAT_API.md`](docs/CHAT_API.md).
