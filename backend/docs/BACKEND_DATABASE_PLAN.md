# Backend Database, Authentication & Scan History — Inspection Report and Implementation Plan

**Status:** ✅ **Phase 1 (inspection/plan) completed; Phase 2 (implementation) completed; Phase 3 (final verification + Flutter handoff docs/Postman) completed** — see §0 below. Sections 1–10 are retained as the approved Phase 1 plan/historical record; where they use future tense or list open items, the resolved state is recorded in §0 below.
**Scope:** `backend/` only. Flutter, the TFLite model, on-device inference, and on-device scan history were **not modified**.
**Baseline verified:** `60 passed` before Phase 2; **`120 passed`** after Phase 2 and re-verified in Phase 3 (original 60 unchanged + 60 new auth/guest/scan/DB tests).

**Phase 3 final verification & handoff (short status):** Live checks passed for fresh SQLite `alembic upgrade head` (twice/idempotent + seed inspection), persistence of users/profile/scans across full Uvicorn stop/restart, duplicate-email 409, cross-user scan isolation 404, guest 403s on private routes, expired-token 401 + `WWW-Authenticate: Bearer`, and full endpoint response shapes. Added `docs/FLUTTER_API_CONTRACT.md`, `docs/PRODUCTION_READINESS.md`, updated `docs/API_EXAMPLES.md`, `docs/HANDOFF_FLUTTER.md`, `docs/FLUTTER_INTEGRATION.md`, `README.md`, and added importable Postman collection/environment under `docs/` (all 14 `/api/v1` operations + validation cases; existing `postman/` files unchanged). **Not tested:** live PostgreSQL (no server/client/Docker available; only offline PostgreSQL-dialect SQL generation checked) and Flutter emulator/device connectivity. No backend feature code changed in Phase 3 except docs/Postman.

---

## 0. Phase 2 implementation status (final)

### Delivered

- **Dependencies:** `backend/requirements.txt` was restored (the pre-existing working-tree deletion was fixed) with all six original lines preserved plus `sqlalchemy>=2.0,<3.0`, `alembic>=1.13`, `pyjwt>=2.8`, `argon2-cffi>=23.1`, `email-validator>=2.1`, `psycopg[binary]>=3.2`; installed into `backend/.venv`.
- **Configuration:** `Settings.database_url` defaults to `sqlite:///./plant_health.db` and normalizes empty string to `None`; JWT settings (`JWT_SECRET_KEY` as `SecretStr` with a dev-only default, `JWT_ALGORITHM`, `JWT_ACCESS_TOKEN_EXPIRE_MINUTES`, `JWT_ISSUER`) and `GUEST_SESSION_EXPIRE_HOURS` were added. Production rejects the dev default, the `.env.example` placeholder, unsupported algorithms, non-positive expiry, or secrets shorter than 32 characters. Existing tests explicitly pass `database_url=None`, preserving old health semantics.
- **Database layer:** SQLAlchemy 2 synchronous engine/session (`app/db/session.py`), SQLite `check_same_thread=False` + `PRAGMA foreign_keys=ON`, `pool_pre_ping=True`; engine/session factory stored on `app.state` and disposed on shutdown. With `database_url=None` the app still boots for health/assistant; DB endpoints return safe `503 DATABASE_NOT_CONFIGURED`.
- **Tables (Alembic revision `0001_initial`, applied locally):** `farming_types` (seeded `mixed_crops` / `Mixed Crops` / `محاصيل متنوعة`), `users` (unique email index, Argon2id hash, FK to `farming_types.code` RESTRICT/CASCADE, timestamps), `guest_sessions` (unique UUID `session_id`, indexed `expires_at`), `scan_records` (user FK CASCADE, confidence check 0–1, nullable `image_path`, JSON `diagnosis_result`, indexes `(user_id, created_at)` and `(user_id, crop_name)`).
- **Password/JWT security:** Argon2id via `argon2-cffi` (time_cost=2, memory_cost=65536, parallelism=2; `$argon2id$` hashes), dummy verification for unknown-email login timing; PyJWT tokens with `sub`, `role`/`type`, `iss`, `iat`, `exp`, `jti`, strict decode (signature, algorithm, issuer, required claims, consistent role). Guest tokens use `role=guest` and session UUID; user tokens use integer user id and are checked against active user/session state on every request.
- **API (all under `/api/v1`, standard envelopes preserved):**

| Method | Path | Auth | Implementation |
|---|---|---|---|
| POST | `/auth/register` | Public + rate limit/size cap | Validates Full Name/Email/Farming Type/Password/Confirm Password, normalizes email, default `mixed_crops`, Argon2id, duplicate → 409 `EMAIL_ALREADY_REGISTERED`, invalid farming type → 422 `INVALID_FARMING_TYPE`; `201` JWT + profile |
| POST | `/auth/login` | Public + rate limit/size cap | Generic `401 INVALID_CREDENTIALS` for wrong password/unknown email; inactive → 403 `ACCOUNT_DISABLED`; `200` JWT + profile |
| GET | `/auth/me` | User or guest Bearer | User profile or guest session identity/expiry/limits |
| POST | `/auth/guest` | Public + rate limit/size cap | `201` temporary guest session row + guest JWT + limits; no registration |
| GET | `/users/me` | Registered only | Profile (never hash); guest → 403 `REGISTERED_ACCOUNT_REQUIRED` |
| PUT | `/users/me` | Registered only | Update `full_name`, `email` (normalized/unique → 409), `farming_type` |
| POST | `/scans` | Registered only | `201` saves client-sent scan result for token's user; `user_id` forbidden in body |
| GET | `/scans` | Registered only | Own records newest-first; `crop` (case-insensitive exact), `date_from`/`date_to` (ISO-8601 date/UTC datetime, inclusive; aliases `from_date`/`to_date`/`start_date`/`end_date`/`date` hidden), `limit` 1–100, `offset`; returns `{items,total,limit,offset}` |
| GET | `/scans/{scan_id}` | Owner only | Own record; foreign/missing → 404 `SCAN_NOT_FOUND` |
| DELETE | `/scans/{scan_id}` | Owner only | Delete own; returns `{deleted: true, id}`; foreign/missing → 404 |

- **Health:** probes configured SQLAlchemy engine with `SELECT 1`; `database_url=None` → `not_configured`; unreachable/missing DB → `unavailable` + readiness 503; never echoes URL/credentials; never calls AI provider; keys `api`/`database`/`ai_provider` preserved.
- **Protection/CORS:** middleware now accepts multiple protected POST paths (`assistant/chat`, `auth/register`, `auth/login`, `auth/guest`) with per-path+IP counters and the existing size cap; CORS adds `PUT`, `DELETE`, `Authorization` while keeping credentials off for wildcard origins.
- **Migrations:** `backend/alembic.ini`, `backend/alembic/env.py` (reads `Settings.database_url`, SQLite batch mode), `script.py.mako`, `versions/0001_initial.py`. Verified `alembic upgrade head` (idempotent), seed/default indexes, and `downgrade base` in tests; applied to local `backend/plant_health.db` at `0001_initial (head)`.
- **Docs:** created `docs/DATABASE_SETUP.md`, `docs/AUTHENTICATION_API.md`, `docs/API_EXAMPLES.md`; updated `docs/FLUTTER_INTEGRATION.md`, `docs/HANDOFF_FLUTTER.md` (stale no-auth note), `README.md`, `.env.example`, and this status section.
- **Verification:** `pytest -q` → **120 passed** (original 60 + 60 new tests across `test_auth.py`, `test_guest.py`, `test_scans.py`, `test_database.py`). Live Uvicorn smoke test passed for health live/ready (database `ok`), register, login, `/auth/me`, `/users/me` GET/PUT, guest creation/guest `/auth/me`/guest blocked from scans, scan create/list/filter/get/delete, and assistant chat. Flutter files were untouched and **Flutter connectivity was not tested**.

### Resolved open items from §9

1. **Phase gate:** approval was given; implemented as above.
2. **`requirements.txt` deletion:** restored and extended; original lines preserved.
3. **Missing auth Figma screens:** still absent among the 15 reference images; registration fields follow the written task spec and this is documented in `AUTHENTICATION_API.md`/`FLUTTER_INTEGRATION.md`.
4. **Guest scan policy:** registered-only cloud scan history as proposed; guests are blocked from `/scans*` and `/users/me` with `403 REGISTERED_ACCOUNT_REQUIRED`.
5. **Farming type API shape:** stores canonical `code` in `users.farming_type` with FK to `farming_types`; API returns code plus `farming_type_label` (`"EN (AR)"`); registration/profile accept code or matching English/Arabic/display name.
6. **Auth on assistant:** kept public/backward-compatible.
7. **Default DB vs health tests:** default SQLite for dev; existing tests explicitly pass `None` so `not_configured` semantics remain; documented `alembic upgrade head` requirement.

### Remaining integration requirements (Flutter team — not done here)

- Add an HTTP client dependency to the Flutter app (currently none in `pubspec.yaml`), wire register/login/guest/profile/scan-sync API calls and token storage (secure storage recommended), and map local `ScanRecord` fields as described in `FLUTTER_INTEGRATION.md`.
- Confirm UI copy/layout for registration/login/guest if actual Figma screens are later supplied (not present now).
- Configure real deployment secrets (`JWT_SECRET_KEY` ≥ 32 random chars, production `DATABASE_URL`), run `alembic upgrade head` against the target database, and restrict `CORS_ORIGINS`.
- Perform actual emulator/physical-device connectivity testing (including Android cleartext/LAN configuration if using local HTTP); server-side tests do not cover that.
- Note: `PUT /users/me` permits email change without verification email; password change flow and token refresh/revocation remain future work if required.

> **Historical Phase 1 note — working-tree anomaly:** `backend/requirements.txt` existed in `HEAD` but was deleted in the working tree at inspection time. **Resolved in Phase 2:** the file was restored and extended.

---

## 1. Current backend state (as inspected in Phase 1)

### 1.1 Architecture

- **Framework:** FastAPI, Pydantic v2 / pydantic-settings, `create_app(settings, provider)` factory in `app/main.py`. Services are stored on `app.state` and exposed through `app/api/v1/endpoints/dependencies.py`.
- **Existing endpoints** (all under `/api/v1`, except docs/root):

| Method | Path | Current behavior |
|---|---|---|
| `GET` | `/api/v1/health` | Overall health; 200 even when `degraded` |
| `GET` | `/api/v1/health/ready` | Readiness; 503 only when `checks.database.status == "unavailable"` |
| `GET` | `/api/v1/health/live` | Process liveness only |
| `POST` | `/api/v1/assistant/chat` | Context-aware assistant; `AI_PROVIDER=mock` default (deterministic/template, **not** a real generative AI integration); optional `openai_compatible` provider via env |
| `GET` | `/docs`, `/openapi.json`, `/` | Swagger/OpenAPI/service info |

- **Response envelopes (must be preserved):**
  - Success: `{"success": true, "data": ...}`
  - Error: `{"success": false, "error": {"code": "...", "message": "...", "details": [...]?}}`
  - Implemented in `app/schemas/common.py` and `app/core/exceptions.py`; validation errors return 422 with `details[]` entries of `{loc, msg, type}` only.
- **Assistant:** `app/services/assistant_service.py` + `app/services/ai_provider/` (`base.py`, `mock_provider.py`, `openai_compatible_provider.py`, `factory.py`). Assistant is currently public (no auth). Must remain backward compatible.
- **Request protection:** `app/core/middleware.py` (`RequestProtectionMiddleware`) only guards exact path `POST /api/v1/assistant/chat`: 413 size cap (`MAX_REQUEST_BYTES=262144`) and in-memory per-IP fixed-window rate limiting (30/60s). Health routes bypass it.
- **CORS:** `app/main.py` currently allows `GET, POST, OPTIONS` and `Content-Type` header only. This will need `PUT`, `DELETE`, and `Authorization` header for the new endpoints while keeping wildcard-origin behavior safe (`allow_credentials` off when `*`).
- **Exceptions/logging:** centralized client-safe `AppError` hierarchy (`app/core/exceptions.py`) and stdlib logging (`app/core/logging.py`). No secrets/hashes/stack traces should be logged or returned.
- **System:** Python 3.12 virtualenv at `backend/.venv`; current installed packages include FastAPI, httpx, Pydantic, pytest, uvicorn. **No database, auth, or migration libraries are installed or listed in `HEAD` requirements:** no SQLAlchemy, Alembic, PyJWT, Argon2/bcrypt/Passlib, email-validator, or PostgreSQL driver.

### 1.2 Current database state

- `Settings.database_url` defaults to `None` (`app/core/config.py`). It is read **only** by `HealthService._database_check()`.
- `HealthService` semantics that existing tests rely on:
  - unset/empty `DATABASE_URL` -> `checks.database.status == "not_configured"`;
  - `sqlite...` URL -> stdlib `sqlite3` probe; missing parent directory or unopenable file -> `"unavailable"` (readiness 503, overall `degraded` but HTTP 200);
  - any other scheme -> `"skipped"` (no driver configured today);
  - health checks never call the AI provider.
- There is **no persistence**: no models, no engine/session, no Alembic, no users, no guest sessions, no scan records.

### 1.3 Existing tests

- 60 tests across `test_health.py`, `test_assistant.py`, `test_errors.py`, `test_providers.py`.
- `tests/conftest.py` builds `Settings` with `database_url=None` explicitly and injects `MockProvider`; tests need no `.env`, network, or credentials.
- Existing tests verify `/api/v1/health`, `/health/ready`, `/health/live`, `/assistant/chat` routes in OpenAPI, error envelope, rate limiting/size caps, provider failure mapping, health/DB `not_configured` and unavailable behavior.
- New tests must keep all 60 green; integration tests for auth/scans will use an isolated temporary SQLite database.

### 1.4 Flutter reference / Figma

- Flutter detection stays **fully on-device** (EfficientNetB0 TFLite, 67 classes / 16 crops) and local history stays in on-device SQLite. `ScanRecord` fields known from the existing handoff: `disease_name`, `disease_id`, `confidence` (0–1), `crop_name`, `timestamp`, optional image path/bytes; Top-3 predictions exist on the result screen.
- Existing backend does not receive scan images and must not start analyzing images.
- **Figma screenshots:** the 15 files in `docs/figma-reference/` cover splash, onboarding, home, camera, review/analyzing, result/report, disease guide, assistant, history, explore, profile/settings, and key states. **There are no registration, login, or guest-mode screens among them**, and the onboarding copy says "no account or internet required". The auth UI/screens referenced in the new task ("two provided Figma screenshots") were not attached/found; auth field design therefore follows the task text only (Full Name, Email, Farming Type, Password, Confirm Password, and guest mode "Continue as Guest" / "المتابعة كزائر بدون تسجيل"). If visual parity is required, request/confirm those screens in the implementation phase.

---

## 2. Gap analysis against the requested upgrade

| Area | Current | Needed |
|---|---|---|
| Persistence | None (`DATABASE_URL` only health-checked) | SQLAlchemy 2 ORM + engine/session lifecycle, SQLite local dev, PostgreSQL via env |
| Migrations | None | Alembic `env.py`, initial migration, seed data, SQLite batch-mode safety |
| Config | App/AI/protection settings | `DATABASE_URL` dev default, JWT secret/algorithm/expiry, guest expiry; env-only secrets |
| Password security | None | Argon2id (preferred) or bcrypt hashing; never store/return/log plaintext or hashes |
| Users | None | Registration, login, JWT access token, profile retrieval/update, active flag, farming type |
| Farming types | None | Extensible table seeded with default `Mixed Crops (محاصيل متنوعة)` |
| Guest mode | None | Guest session record + short-lived guest JWT, distinct from registered users, documented limits |
| Scan history | On-device only | Owned server-side scan records for registered users with CRUD, filters, owner-only checks |
| Validation & errors | Assistant schemas + generic handlers | Auth/scan Pydantic schemas + typed, client-safe AppError entries and consistent envelopes |
| CORS / protection | Assistant-only, limited CORS | `Authorization` header, `PUT`/`DELETE`, auth rate limiting / body cap where appropriate |
| Docs/tests | Assistant/health docs and 60 tests | New auth/scan/guest/security tests + database/auth/API/Flutter docs; keep existing tests green |

---

## 3. Proposed database design

### 3.1 Technology choices

- **ORM:** SQLAlchemy 2.0 (declarative `Mapped`/`mapped_column`), synchronous engine/session (`Session`), which is sufficient for FastAPI and avoids adding async DB drivers. FastAPI can run sync route handlers in its threadpool.
- **Driver:**
  - SQLite local dev: Python stdlib `sqlite3`; engine option `connect_args={"check_same_thread": False}`; enable `PRAGMA foreign_keys=ON` on connect.
  - PostgreSQL: `psycopg[binary]` (SQLAlchemy URL `postgresql+psycopg://user:pass@host:5432/plant_health`). No credentials hardcoded; only via `DATABASE_URL`.
- **Migrations:** Alembic, configured from `Settings.database_url`; `render_as_batch=True` for SQLite compatibility. Initial migration creates all tables/indexes/constraints and seeds the default farming type. `alembic upgrade head` is the documented initialization step.
- **Password hashing:** `argon2-cffi` (Argon2id) behind a small `PasswordHasher` wrapper (`hash`, `verify`, optional rehash-on-login). Chosen over Passlib/bcrypt to avoid Passlib/bcrypt version friction on Python 3.12 while meeting the Argon2-or-bcrypt requirement.
- **JWT:** `PyJWT` (HS256, secret/expiry from env).
- **Validation:** Pydantic `EmailStr` via `email-validator`.
- **Proposed new runtime dependencies (implementation phase, to be added to `requirements.txt` after restoring it):**
  `sqlalchemy>=2.0,<3.0`, `alembic>=1.13`, `pyjwt>=2.8`, `argon2-cffi>=23.1`, `email-validator>=2.1`, `psycopg[binary]>=3.2` (or a separate optional PostgreSQL extra if desired).

### 3.2 Settings additions (env-only)

| Setting | Default proposal | Notes |
|---|---|---|
| `DATABASE_URL` | `sqlite:///./plant_health.db` | Local dev works out of the box; PostgreSQL via env. `tests/conftest.py` explicitly passes `None` so existing health tests keep `not_configured` semantics. Empty string still normalizes to `None`. |
| `JWT_SECRET_KEY` | development-only placeholder in source, **never** for production | `.env.example` shows a placeholder and generation command (`python -c "import secrets; print(secrets.token_urlsafe(48))"`). A startup validator should reject the placeholder when `ENVIRONMENT=production` (or require explicit env). Never logged/returned. |
| `JWT_ALGORITHM` | `HS256` | |
| `JWT_ACCESS_TOKEN_EXPIRE_MINUTES` | `60` (or `30`) | Positive int; returned as `expires_in` seconds. |
| `JWT_ISSUER` | `plant-health-backend` | Validated if present. |
| `GUEST_SESSION_EXPIRE_HOURS` | `24` | Positive int; guest JWT `exp` and DB `expires_at` aligned. |

Health endpoint behavior after upgrade (preserve existing contract):
- `database_url=None` -> `not_configured`;
- SQLite/PostgreSQL configured -> probe via configured SQLAlchemy engine/connection (`SELECT 1`), or keep stdlib SQLite probe semantics while adding PostgreSQL support; return `ok`/`unavailable` safely without echoing URLs/credentials;
- readiness 503 only when `unavailable`; never call AI provider; keep response keys `api`, `database`, `ai_provider`.

### 3.3 Tables, columns, constraints, indexes

Timestamps are UTC; store timezone-aware datetimes where supported and serialize ISO-8601 with `Z`/offset. SQLite returns naive datetimes, so API serialization should normalize to UTC.

#### `farming_types` (extensible lookup)

| Column | Type | Constraints / notes |
|---|---|---|
| `id` | Integer | PK autoincrement |
| `code` | String(64) | NOT NULL, UNIQUE, lowercase slug (e.g. `mixed_crops`) |
| `name_en` | String(120) | NOT NULL |
| `name_ar` | String(120) | NOT NULL |
| `is_active` | Boolean | NOT NULL default true |
| `created_at` | DateTime(tz) | NOT NULL server default now |

**Seed (in initial migration):** `code="mixed_crops"`, `name_en="Mixed Crops"`, `name_ar="محاصيل متنوعة"`, `is_active=true`. Display label can be composed as `name_en (name_ar)` = `Mixed Crops (محاصيل متنوعة)`. Additional farming types can later be inserted as rows without schema changes (admin/seed migration).

#### `users`

| Column | Type | Constraints / notes |
|---|---|---|
| `id` | Integer | PK autoincrement |
| `full_name` | String(120) | NOT NULL, trimmed; non-empty enforced in schema/service |
| `email` | String(320) | NOT NULL, UNIQUE index; stored normalized lowercase/trimmed; format validated (`EmailStr`) |
| `hashed_password` | String(255) | NOT NULL; Argon2id encoded hash; never exposed by API |
| `farming_type` | String(64) | NOT NULL, default `"mixed_crops"`; FK → `farming_types.code` (ONUPDATE CASCADE, ON DELETE RESTRICT) |
| `is_active` | Boolean | NOT NULL default true; inactive users cannot authenticate/use tokens |
| `created_at` | DateTime(tz) | NOT NULL server default now |
| `updated_at` | DateTime(tz) | NOT NULL server default now, updated on change |

This keeps the requested `farming_type` attribute on the user record while the lookup table makes the set extensible. API may expose `farming_type` as a stable code plus optional display label/object; final contract to be documented in `AUTHENTICATION_API.md`.

#### `guest_sessions`

| Column | Type | Constraints / notes |
|---|---|---|
| `id` | Integer | PK autoincrement |
| `session_id` | String(36) (UUID4 string) | NOT NULL, UNIQUE index; public session identifier embedded in guest JWT `sid` |
| `created_at` | DateTime(tz) | NOT NULL server default now |
| `expires_at` | DateTime(tz) | NOT NULL, indexed; checked on every guest authentication |
| optional `revoked_at` / `last_seen_at` | DateTime(tz) nullable | Optional; only if needed, not required for minimum scope |

No password/email/full name; no link to a user. Expired sessions rejected (and can be cleaned up periodically later). Guest JWT is signed with the same secret but carries `role/type="guest"` and `sid`, and must never be accepted as a registered user token.

#### `scan_records`

| Column | Type | Constraints / notes |
|---|---|---|
| `id` | Integer | PK autoincrement |
| `user_id` | Integer | NOT NULL, FK → `users.id` ON DELETE CASCADE, indexed |
| `crop_name` | String(80) | NOT NULL, non-empty (trimmed) |
| `disease_name` | String(120) | NOT NULL, non-empty (trimmed; may be `"healthy"`) |
| `confidence` | Float | NOT NULL, CHECK `0.0 <= confidence <= 1.0` |
| `image_path` | String(1024) | NULLABLE optional reference (local path or URL sent by client); server does not fetch/upload image bytes in this phase |
| `diagnosis_result` | JSON | NOT NULL (or nullable with explicit handling); flexible structured payload, e.g. `disease_id`, top-3 predictions, informational text; maps to JSONB on PostgreSQL if desired or plain JSON for portability |
| `created_at` | DateTime(tz) | NOT NULL server default now; indexed with `user_id` |

Composite indexes / query support:
- `ix_scan_records_user_created_at (user_id, created_at)` for history newest-first and date ranges;
- `ix_scan_records_user_crop (user_id, crop_name)` for crop filter;
- optional `ix_scan_records_created_at (created_at)`.
- `created_at` is server-generated (client timestamp can be stored inside `diagnosis_result` if needed; avoids trusting client clocks for ordering/filtering).

Relationships: `User.scans` one-to-many `ScanRecord` (`cascade="all, delete-orphan"`, `passive_deletes` with FK CASCADE); `ScanRecord.user` many-to-one; `FarmingType.users` relationship optional.

### 3.4 Data-access design

- `app/db/base.py`: declarative `Base`.
- `app/db/session.py`: engine creation from settings (`create_engine`, SQLite `check_same_thread=False`, FK pragma listener), `SessionLocal`/sessionmaker, `dispose()` hook on app shutdown. If `database_url` is `None`, app still boots for health/assistant tests; DB-dependent endpoints return a safe `503 DATABASE_NOT_CONFIGURED`.
- `app/db/models/`: `farming_type.py`, `user.py`, `guest_session.py`, `scan_record.py` (re-exported from `__init__.py`).
- `app/api/v1/dependencies.py` (or new `app/api/v1/endpoints/dependencies.py`): `get_db()` yields a session and closes it; `get_current_principal()` parses `Authorization: Bearer`, verifies JWT, then resolves registered user (active) or valid guest session; `get_current_user()` additionally requires registered role and raises `403 REGISTERED_ACCOUNT_REQUIRED` for guests.
- Store engine/session factory on `app.state` during `create_app` for test injection; tests can point `database_url` at a temporary SQLite file and create schema via `Base.metadata.create_all` or run Alembic upgrade.

---

## 4. Proposed API contract

All new endpoints are under `/api/v1`, use the existing success/error envelopes, reject unknown JSON fields, and return safe errors. `Authorization: Bearer <token>` is used for protected routes.

| Method | Path | Auth | Status / behavior |
|---|---|---|---|
| `POST` | `/api/v1/auth/register` | Public (rate-limited) | `201`; validates Full Name, Email, Farming Type, Password, Confirm Password; normalizes email; unique email (case-insensitive); hashes password; stores user; returns user + JWT access token + token metadata. Duplicate email -> `409 EMAIL_ALREADY_REGISTERED`. |
| `POST` | `/api/v1/auth/login` | Public (rate-limited) | `200`; email + password -> verify Argon2 hash; returns user + JWT + `expires_in`. Wrong email or password -> same generic `401 INVALID_CREDENTIALS`; inactive -> `403 ACCOUNT_DISABLED` (or generic; no hash/secret leakage). |
| `GET` | `/api/v1/auth/me` | User or guest Bearer | `200`; registered user -> profile; guest -> `principal_type="guest"` + session id/expiry + limits (no user data). Invalid/expired/missing token -> `401` with `WWW-Authenticate: Bearer`. |
| `POST` | `/api/v1/auth/guest` | Public (rate-limited) | `201` (or `200`); creates `guest_sessions` row + guest JWT without any registration fields; returns guest token/session id/expiry and explicit limits. |
| `GET` | `/api/v1/users/me` | Registered user only | `200`; returns own profile (never hash). Guest token -> `403 REGISTERED_ACCOUNT_REQUIRED`. |
| `PUT` | `/api/v1/users/me` | Registered user only | `200`; updates allowed profile fields (`full_name`, `farming_type`; email/password omitted or handled separately to avoid unverified changes). Validates farming type exists/active. |
| `POST` | `/api/v1/scans` | Registered user only | `201`; saves a scan for the authenticated user (`user_id` from token only; never accepted in body). Validates crop/disease/confidence/diagnosis result/image reference. Guests -> `403`. |
| `GET` | `/api/v1/scans` | Registered user only | `200`; own scans newest-first; filters `crop` (case-insensitive exact or documented semantics) and `date_from`/`date_to` (ISO-8601 date/datetime, UTC); pagination `limit`/`offset` (bounded, e.g. max 100). Returns `items`, `total`, `limit`, `offset` under `data`. |
| `GET` | `/api/v1/scans/{scan_id}` | Owner only | `200` own scan; missing **or another user's** scan -> `404 SCAN_NOT_FOUND` (avoids leaking record existence). Guest -> `403`/`401` per auth contract. |
| `DELETE` | `/api/v1/scans/{scan_id}` | Owner only | `200` success envelope `{deleted: true, id}` (or documented equivalent); missing/other user's -> `404`; guest -> `403`. |

### 4.1 Registration validation rules (proposed)

- `full_name`: required, trimmed, 2–120 chars, control chars stripped/rejected.
- `email`: required, valid email format, max 320, normalized lowercase; unique -> 409.
- `farming_type`: optional with default `mixed_crops` **or** required per UI; accepts code from active `farming_types`; invalid/inactive -> 422 (validation) or 400; response includes display names. Default satisfies "initial default Mixed Crops (محاصيل متنوعة)".
- `password`: required, min 8 (consider max 128 to bound hashing), no plaintext storage/logging.
- `confirm_password`: required, must exactly equal `password` (Pydantic model validator -> 422 `VALIDATION_ERROR`); never persisted.
- Response user object: `id`, `full_name`, `email`, `farming_type` (code + label/object as finalized), `is_active`, `created_at`, `updated_at`; **never** `hashed_password`.
- Token response data proposal: `access_token`, `token_type: "bearer"`, `expires_in`, `user` (or `principal` for guest).

### 4.2 Guest mode behavior and limits

- `POST /auth/guest` creates an anonymous session with no personal data and returns a signed guest JWT; guests are distinct from registered users (`role/type="guest"`, no user row).
- Limits to document in API docs and Flutter UI:
  - no saved cloud scan history, no profile edits, no access to `/users/me` or `/scans*` (registered only);
  - guest session/token expires (`GUEST_SESSION_EXPIRE_HOURS`), after which the app can request a new guest session;
  - no access to any other user's data: guest tokens have no `user_id` and registered-only dependency rejects them; scan queries always filter by authenticated `user_id`;
  - on-device scanning, guides, and local history remain fully functional offline without any account or token; backend persistence is opt-in for registered users.
- Guest token is validated for signature/expiry/issuer/role and existence/non-expiry of the `guest_sessions` row.

### 4.3 Error codes to add (client-safe, existing envelope)

- `EMAIL_ALREADY_REGISTERED` (409)
- `INVALID_CREDENTIALS` (401)
- `NOT_AUTHENTICATED` / `TOKEN_EXPIRED` / `INVALID_TOKEN` (401; include `WWW-Authenticate: Bearer`)
- `ACCOUNT_DISABLED` (403)
- `REGISTERED_ACCOUNT_REQUIRED` (403, guest on registered-only routes)
- `SCAN_NOT_FOUND` (404, includes IDOR/non-existent cases)
- `DATABASE_NOT_CONFIGURED` (503 if explicitly unset in tests/dev)
- Auth endpoints rate-limited (e.g. extend/reuse `RequestProtectionMiddleware` or small dependency) to slow credential stuffing; keep assistant-specific limits and health behavior unchanged.

---

## 5. Security plan

- Argon2id hashing; verify via constant-time library routine; never log/return `hashed_password` or passwords; exclude hashes from all schemas/responses and exception messages.
- JWT signing secret/expiry/algorithm from env (`SecretStr`); token includes only opaque identifiers/role/iat/exp/iss; validate signature, algorithm allowlist, expiry, issuer, and role; reject malformed/tampered/expired tokens with generic 401.
- Email/password login failures return identical generic message and avoid email enumeration timing where practical (dummy verify for unknown email).
- Authorization is enforced in queries (`WHERE scan.id = :id AND scan.user_id = :current_user_id`), plus role check for registered-only endpoints; return 404 for foreign/nonexistent scans.
- All DB access through SQLAlchemy ORM/parameterized queries; Pydantic strict schemas (`extra="forbid"`), length limits, text sanitization (`clean_text`), confidence range check both schema and DB check constraint.
- SQLite `PRAGMA foreign_keys=ON`; PostgreSQL FKs enforced natively.
- Never expose DB URLs, credentials, JWT secrets, hashes, or internal stack traces in responses/logs/health; `AppError` handler continues safe messages.
- CORS updated minimally: allow `Authorization` header and `PUT`/`DELETE`; keep wildcard-origin credentials off.
- Rate limiting for register/login/guest to mitigate abuse; consider shared store only if horizontally scaled (existing in-memory limitation remains documented).
- Flutter side (documentation only): store JWT in secure storage, not logs; send Bearer header; clear token on 401; never embed backend secrets; use HTTPS outside local dev.
- Images: no image upload/binary storage in this phase; only optional `image_path` string reference; existing on-device privacy promise ("photo never uploaded automatically") preserved.

---

## 6. Implementation phases (next phase, pending approval)

1. **Dependencies & config**
   - Restore/confirm `backend/requirements.txt` (fix the current working-tree deletion), add SQLAlchemy, Alembic, PyJWT, argon2-cffi, email-validator, psycopg; install into venv; update `requirements-dev.txt` unaffected.
   - Extend `app/core/config.py` with DB default/JWT/guest settings + production secret validation; update `.env.example` with DB/JWT comments and generation command; keep existing app/AI/protection settings compatible.
2. **Database layer & migrations**
   - Add `app/db/` (`base.py`, `session.py`, models), Alembic config (`alembic.ini`, `alembic/env.py`, initial revision with tables/indexes/checks + farming-type seed), SQLite FK pragma, engine lifecycle on app startup/shutdown.
   - Update health check carefully to use new DB configuration while preserving existing tests/semantics (`database_url=None` -> `not_configured`).
3. **Auth & guest**
   - Add password hashing/JWT helpers, auth/guest services, Pydantic schemas (register/login/user/guest/token), dependencies for current principal/user, routers `/auth/*` and `/users/me`; add exceptions/status mappings and `WWW-Authenticate` header support.
4. **Scan history**
   - Add scan schemas/service/router for create/list (filters + pagination)/get/delete with owner-only queries.
5. **App wiring & protection**
   - Register new routers in `app/api/v1/router.py`; update CORS headers/methods; apply rate limiting/body caps to auth routes without affecting assistant/health; update root/service docs metadata if useful.
6. **Tests**
   - Add fixtures for isolated temporary SQLite DB + dependency/app settings; keep existing 60 tests green; add all required tests listed below; add migration smoke test and security/IDOR tests.
7. **Documentation**
   - Create `docs/DATABASE_SETUP.md` (SQLite/PostgreSQL, env vars, `alembic upgrade head`, reset/seed notes), `docs/AUTHENTICATION_API.md` (flows, token/guest/limits, error table), `docs/API_EXAMPLES.md` (curl/JSON examples EN/AR where useful), update `docs/FLUTTER_INTEGRATION.md` (base URLs Android emulator `10.0.2.2:8000`, physical device LAN IP with `--host 0.0.0.0`, auth token handling, scan-sync mapping, offline preservation, explicit "not connectivity-tested with Flutter"), update `README.md`, `.env.example`, and optionally handoff/Postman docs.
8. **Verification**
   - Run `alembic upgrade head` on fresh local SQLite; run full pytest; live Uvicorn smoke test (Swagger `/docs`, register/login/guest, `/auth/me`, `/users/me`, scan create/list/get/delete/filter, IDOR check, health endpoints). No Flutter files touched; do not claim Flutter integration tested.

---

## 7. Test plan (new tests, in addition to preserving all 60)

### Auth
- Successful registration returns 201, success envelope, user fields, JWT; DB row has Argon2 hash (not plaintext) and response/logs never contain password/hash; default farming type `mixed_crops` + label `Mixed Crops (محاصيل متنوعة)`.
- Duplicate email (including different case/whitespace) -> 409 `EMAIL_ALREADY_REGISTERED`.
- Invalid email, missing required fields, whitespace-only names, password too short, password != confirm_password -> 422 `VALIDATION_ERROR` with safe details.
- Invalid / inactive farming type rejected; updating to valid farming type works.
- Login success returns JWT + user; wrong password -> 401 generic; unknown email -> same 401; inactive user rejected.
- JWT required: missing/malformed/expired/wrong-signature/wrong-role token -> 401 safe envelope.
- `GET /auth/me` and `GET /users/me` return own profile without hash; `PUT /users/me` updates full_name/farming_type and persists.

### Guest
- `POST /auth/guest` creates a `guest_sessions` row + token without registration; token works on `/auth/me` as guest with session/expiry/limits.
- Expired/revoked guest session rejected; tampered guest token rejected.
- Guest token cannot call `/users/me`, create/list/get/delete scans, or access any registered user's scan (403/401 as documented); guest identity exposes no user data.

### Scans
- Registered user creates scan -> 201, stored with authenticated `user_id`; validation errors for confidence outside 0–1, empty names, unknown fields, oversized fields, invalid `user_id` attempt rejected.
- List returns only own scans, newest-first; pagination; crop filter; date_from/date_to filter; invalid date/filter params -> 422.
- Get/delete own scan succeeds; other user's scan ID returns 404 (not data); nonexistent ID 404; guest blocked.
- Deleting user (if tested at service/DB level) cascades scans; FK/check constraints verified.

### Regression/security
- Existing 60 tests pass unchanged (health `not_configured`/`unavailable`, assistant behavior, provider errors, rate limit/size caps, CORS/error envelope).
- Health check reflects configured DB availability without exposing credentials and never calls AI provider.
- Alembic upgrade on fresh temp SQLite creates expected tables/indexes and seeds default farming type.
- OpenAPI includes all new paths and security scheme; unknown routes/methods still use envelope.
- SQL-injection-like strings in email/crop treated as data via ORM; logs/responses contain no JWT secret/hash/password.

---

## 8. Flutter readiness notes (documentation only — no Flutter changes)

- Base URLs to document: Android emulator `http://10.0.2.2:8000`; iOS simulator/desktop/local web `http://127.0.0.1:8000`; physical device on same Wi-Fi `http://<PC-LAN-IP>:8000` with backend bound `--host 0.0.0.0`; production HTTPS.
- Registration screen maps: Full Name -> `full_name`, Email -> `email`, Farming Type -> `farming_type` (default `mixed_crops`), Password/Confirm Password -> request-only fields (`password`, `confirm_password`); client validates match/format for UX and displays server 422 field errors (`error.details[].loc`).
- Login screen maps email/password; store JWT securely; attach `Authorization: Bearer <token>` to protected calls; on 401 clear session/fall back to guest or login.
- "Continue as Guest" / "المتابعة كزائر بدون تسجيل" calls `POST /auth/guest`; clearly indicate guest limits (no cloud history/profile) while offline scanning/history/guides continue locally.
- Scan sync (optional, registered users only): map local `ScanRecord` (`cropName`, `diseaseName`, `diseaseId`, `confidence`, image path, Top-3 predictions) to `POST /scans` fields; keep local SQLite as source of truth offline; backend never required for detection/history; explicitly note no automatic image upload.
- The app still has no HTTP client dependency; integration snippets remain suggested handover only. **Backend test results do not constitute Flutter connectivity testing** — real-device/emulator connectivity must be verified separately by the Flutter team.

---

## 9. Decisions / open items before implementation

1. **Phase gate:** The task contains both a full upgrade specification and an explicit "first phase only — inspect, do not implement yet" instruction. Per that instruction, this report is the only deliverable now; implementation starts only after approval.
2. **`backend/requirements.txt` deletion:** confirm/restore before adding dependencies.
3. **Missing auth Figma screens:** no registration/login/guest screens were provided; field/UI parity beyond the task text needs screenshots/confirmation if required.
4. **Guest scan policy:** proposed as registered-only cloud scan history (simplest and matches `scan_records.user_id NOT NULL`); if guests should have temporary server-side scans, schema/dependency design must change (e.g., nullable `user_id` + `guest_session_id`), so confirm before implementation.
5. **Farming type API shape:** propose storing code + FK to `farming_types` (`mixed_crops` default) and returning code + localized display names; confirm whether the Flutter registration dropdown should send code or numeric ID (supporting code is recommended).
6. **Auth on assistant:** keep `/assistant/chat` public/backward-compatible by default (existing Flutter/tests depend on it); optional auth context can be added later without breaking existing requests.
7. **Default DB vs health tests:** default `DATABASE_URL=sqlite:///./plant_health.db` for out-of-box local dev; existing test helper explicitly passes `None`, preserving current health `not_configured` tests. Verify production startup fails clearly (or health reports unavailable) if migrations have not been applied.

---

## 10. Files expected to be created/modified in the implementation phase

**New (proposed):**
- `backend/alembic.ini`, `backend/alembic/env.py`, `backend/alembic/script.py.mako`, `backend/alembic/versions/0001_initial.py`
- `backend/app/db/__init__.py`, `base.py`, `session.py`, `models/__init__.py`, `models/farming_type.py`, `models/user.py`, `models/guest_session.py`, `models/scan_record.py`
- `backend/app/core/security.py` (password hashing + JWT create/decode)
- `backend/app/schemas/auth.py`, `user.py`, `scan.py`
- `backend/app/services/auth_service.py`, `guest_service.py` (or combined `auth_service.py`), `scan_service.py`
- `backend/app/api/v1/endpoints/auth.py`, `users.py`, `scans.py`
- `backend/tests/test_auth.py`, `test_guest.py`, `test_scans.py`, `test_database.py` (plus conftest fixture additions)
- `backend/docs/DATABASE_SETUP.md`, `AUTHENTICATION_API.md`, `API_EXAMPLES.md`

**Modified (later, not now):**
- `backend/requirements.txt` (restore + add deps), `backend/.env.example`, `backend/README.md`
- `backend/app/core/config.py`, `exceptions.py`, `middleware.py` (auth protections as needed)
- `backend/app/main.py` (engine lifecycle, CORS, dependencies/wiring), `app/api/v1/router.py`, `app/api/v1/endpoints/dependencies.py`
- `backend/app/services/health_service.py` (DB probe update preserving contract)
- `backend/docs/FLUTTER_INTEGRATION.md`, optionally `HANDOFF_FLUTTER.md` / Postman collection
