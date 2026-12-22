# Phase 6 — Real Supabase PostgreSQL Integration Report

**Date:** 2026-12-16
**Branch:** `feature/flutter-backend-integration` (HEAD `23a580e3efe57258e858b6e7185ecfebb8740c7e`)
**Overall status:** **COMPLETED — PASS.** Real Supabase PostgreSQL connectivity, read-only schema/security verification, live FastAPI checks, controlled real API integration tests (103 checks), and restart persistence verification all passed. The local isolated regression suite still passes (`120 passed`). Phase 7 was **not** started.

> No secrets were printed, documented, or committed. `DATABASE_URL`, database password, JWT secret, JWT access tokens, and password hashes are omitted from this report.

---

## 0. Acceptance summary

| Step | Result |
|---|---|
| Real Supabase PostgreSQL connection / TLS / `SELECT 1` | **PASS** |
| Read-only remote schema verification (`SUPABASE_VERIFY.sql`, 11 queries) | **PASS** |
| Schema/model/migration/constraint/index/seed/Alembic comparison | **PASS** |
| RLS and effective Data API role privilege verification | **PASS** (one non-blocking platform default-ACL note in §3) |
| FastAPI live health/readiness/Swagger/OpenAPI against Supabase | **PASS** |
| Real API integration tests (auth, Argon2id, profile, guest, scans, ownership) | **PASS — 103/103 checks** |
| Restart persistence verification (API + direct read-only DB queries) | **PASS — 22/22 post-restart checks** |
| Local regression suite (isolated SQLite, cannot reach Supabase) | **PASS — `120 passed`** |
| Local SQLite untouched (hash equals backup) | **PASS** |
| No commit/push, no Phase 7 work | **Confirmed** |

---

## 1. Safety, backup, and environment checks

### Git and branches

- Current branch and commit: `feature/flutter-backend-integration` at `23a580e3efe57258e858b6e7185ecfebb8740c7e`.
- Existing backup branches preserved unchanged:
  - `backup/phase4-flutter-import` → `23a580e3efe57258e858b6e7185ecfebb8740c7e`
  - `backup/backend-before-flutter-integration` → `8a7c5e379e2579b22c14b34f57bdb63f618554f3`
  - `main` → `8a7c5e379e2579b22c14b34f57bdb63f618554f3`
- No commits or pushes were made.

### `.env` protection and credentials

- `backend/.env` is ignored by `backend/.gitignore:5:.env` and is untracked (`git ls-files backend/.env` returns nothing).
- The previous Phase 6 attempt was blocked by PostgreSQL authentication failure. The database password in the local ignored `backend/.env` was corrected by the user outside this session; the corrected configuration was used as-is.
- `DATABASE_URL` was **not modified** by the integration work.
- The local `.env` `JWT_SECRET_KEY` had been replaced in the earlier attempt with a freshly generated random 64-character secret (not equal to `.env.example` placeholder, not in `INSECURE_JWT_SECRETS`, accepted by `Settings()`). It was preserved and never printed or committed.
- No credentials, JWT secrets, access tokens, or password hashes were printed in tool output or written to repository files.

### SQLite backup and preservation

- Backup directory: `C:\Users\MAHDI\Documents\Backups\plant_health_pre_phase6_20261216-212047`
- Contains a byte-for-byte copy of `plant_health.db` plus `manifest.json`.
- SHA-256 source = backup = `e097bf9d4a9bcaac92a3421790ef34e02bcd729e233a601c2e7859edfc5d7a2f`.
- `PRAGMA integrity_check`: `ok`.
- Snapshot rows: `alembic_version` = 1 (`0001_initial`), `farming_types` = 1 (`mixed_crops`), `users` = 0, `guest_sessions` = 0, `scan_records` = 0.
- The local SQLite file remained byte-identical to the backup before and after all live Supabase tests and after the final pytest run.

### Phase 5 deliverables inspected

- `backend/docs/SUPABASE_SCHEMA.sql` — transactional, guard against existing app tables, no `DROP`/`TRUNCATE`, RLS enabled on all five tables without policies, revokes table/sequence privileges from `PUBLIC`/`anon`/`authenticated`/`service_role`, revokes future default privileges, grants `postgres` access, inserts `0001_initial` last.
- `backend/docs/SUPABASE_VERIFY.sql` — 11 read-only `SELECT`/`WITH` queries with role guards; does not select user rows or password hashes.
- `backend/docs/SUPABASE_SETUP.md` and `backend/.env.example` present.
- `SUPABASE_SCHEMA.sql` was **not rerun**. No Alembic migration, `alembic stamp`, permission change, or remote schema modification was executed.

---

## 2. Real database connection results

| Check | Result |
|---|---|
| Load `backend/.env` from `backend/` | PASS — configured `DATABASE_URL` loaded by `Settings()`; no process-level override |
| SQLAlchemy URL scheme | PASS — `postgresql+psycopg://` |
| SQLAlchemy dialect / driver | PASS — dialect `postgresql`, driver `psycopg` (v3) |
| Engine options | PASS — `pool_pre_ping=True`; engine created successfully |
| Connection type | Session Pooler — host suffix `*.pooler.supabase.com`, port `5432`, database `postgres`, username form `postgres.<project-ref>` |
| SSL mode configured | `sslmode=require` |
| DNS resolution | PASS — resolved 3 IPv4 addresses in ~0.13s |
| Database authentication | PASS — after the local `.env` password correction |
| `SELECT 1` via SQLAlchemy | PASS — returned `1` in ~1.32s |
| Server identity | PostgreSQL `17.12`; `current_user=postgres`; `current_database=postgres`; role `postgres` has `rolsuper=false` (`is_superuser=off`) |
| Client TLS status | PASS — psycopg `pgconn.ssl_in_use = True` (TLS negotiated with the Session Pooler) |
| Verification transaction mode | `BEGIN` + `SET TRANSACTION READ ONLY` → `transaction_read_only=on` |

Note: PostgreSQL `pg_stat_ssl` for the backend PID reported `ssl=false` because the TLS session is terminated at the Supabase Session Pooler before reaching the backend session. Client-side psycopg confirms TLS is in use on the application connection.

---

## 3. Remote schema and security verification

**Method:** All 11 read-only queries in `backend/docs/SUPABASE_VERIFY.sql` were executed inside an explicit read-only transaction, plus SQLAlchemy reflection, constraint/index inspection, and effective-privilege/ACL queries. No remote writes were made during this step.

### Tables and completeness

`public` contains exactly 5 tables and 0 views:

- `alembic_version`
- `farming_types`
- `guest_sessions`
- `scan_records`
- `users`

No `chat_sessions` or `chat_messages` tables exist.

### Columns, types, nullability, defaults

The remote schema matches the SQLAlchemy models and Alembic `0001_initial` (27 columns total):

| Table | Columns | Notable checks |
|---|---|---|
| `alembic_version` | 1 | `version_num varchar(32) NOT NULL` PK |
| `farming_types` | 6 | `id integer` identity sequence; `code varchar(64)` unique; `name_en`/`name_ar varchar(120)`; `is_active boolean DEFAULT true`; `created_at timestamptz DEFAULT CURRENT_TIMESTAMP` |
| `guest_sessions` | 4 | `id integer` identity sequence; `session_id varchar(36)` unique; `expires_at timestamptz NOT NULL`; `created_at timestamptz DEFAULT CURRENT_TIMESTAMP` |
| `scan_records` | 8 | `id integer` identity sequence; `user_id integer NOT NULL`; `crop_name varchar(80)`; `disease_name varchar(120)`; `confidence double precision NOT NULL`; `image_path varchar(1024)` nullable; `diagnosis_result json NOT NULL`; `created_at timestamptz DEFAULT CURRENT_TIMESTAMP` |
| `users` | 8 | `id integer` identity sequence; `full_name varchar(120)`; `email varchar(320)` unique; `hashed_password varchar(255)`; `farming_type varchar(64) DEFAULT 'mixed_crops'`; `is_active boolean DEFAULT true`; `created_at`/`updated_at timestamptz DEFAULT CURRENT_TIMESTAMP` |

SQLAlchemy generic reflection labels PostgreSQL `timestamptz` as generic `datetime`; `information_schema.columns` confirms `timestamp with time zone` (`timestamptz`), matching `DateTime(timezone=True)` in the models and migration. No real column/type/nullability/default mismatch was found.

### Constraints and indexes

All 9 constraints match the models/migration:

- Primary keys on all 5 tables (`alembic_version_pkc`, `farming_types_pkey`, `guest_sessions_pkey`, `scan_records_pkey`, `users_pkey`).
- Unique: `uq_farming_types_code` on `farming_types(code)`.
- Check: `ck_scan_records_confidence_range` (`confidence >= 0.0 AND confidence <= 1.0`).
- Foreign key: `fk_scan_records_user_id` (`scan_records.user_id → users.id ON DELETE CASCADE`).
- Foreign key: `fk_users_farming_type` (`users.farming_type → farming_types.code ON UPDATE CASCADE ON DELETE RESTRICT`).

All 14 indexes are present: `uq_farming_types_code`; `ix_guest_sessions_expires_at`, `ix_guest_sessions_session_id` (unique); `ix_scan_records_created_at`, `ix_scan_records_user_created_at`, `ix_scan_records_user_crop`, `ix_scan_records_user_id`; `ix_users_email` (unique), `ix_users_farming_type`; plus the primary-key indexes for the five tables.

### Seed data and Alembic state

- `farming_types` has 1 seeded row: `id=1`, `code=mixed_crops`, `name_en=Mixed Crops`, `name_ar=محاصيل متنوعة`, `is_active=true`.
- `alembic_version` contains `version_num=0001_initial`.
- Read-only `alembic current` reported `0001_initial (head)`.

### RLS, ownership, and privileges

- Row Level Security is **enabled on all 5 tables**; each has **0 policies** (`relforcerowsecurity=false`).
- All tables and sequences are owned by `postgres`.
- Explicit ACLs on all 5 tables and 4 sequences grant privileges only to `postgres`; no `PUBLIC` ACL entries exist.
- Effective privileges for `anon`, `authenticated`, and `service_role` are **false for every privilege checked**:
  - Table privileges: `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE`, `REFERENCES`, `TRIGGER` — false on all 5 tables for all three roles.
  - Sequence privileges: `USAGE`, `SELECT`, `UPDATE` — false on all 4 sequences for all three roles.
- Schema `public` ACL grants only `USAGE` to `PUBLIC`/`anon`/`authenticated`/`service_role` (standard Supabase schema usage, with zero table/sequence privileges).
- Default privileges in schema `public`:
  - Creating role `postgres`: object defaults grant only to `postgres`; no Data API roles.
  - **Non-blocking platform note:** creating role `supabase_admin` retains Supabase's platform default ACLs that grant `anon`, `authenticated`, and `service_role` privileges on *future objects created by `supabase_admin`*. This does not expose the current app tables/sequences (all owned by `postgres` and fully revoked from Data API roles) and does not affect objects created by the backend role `postgres`. Changing platform-owner defaults was out of scope and no permission change was attempted.

### Baseline data before synthetic writes

`users=0`, `guest_sessions=0`, `scan_records=0`, `farming_types=1`, `alembic_version=1`. There was no pre-existing user/scan data to disturb; all records created during Phase 6 are clearly synthetic.

---

## 4. Live FastAPI and real API integration tests

### Startup against Supabase

FastAPI (`uvicorn app.main:app --host 127.0.0.1 --port 8000`, run from `backend/`) started against the Supabase configuration.

| Check | Result |
|---|---|
| `GET /api/v1/health/live` | `200` — `status=ok` |
| `GET /api/v1/health` | `200` — `status=ok`, `checks.database.status=ok`, `checks.ai_provider.detail=provider=mock` |
| `GET /api/v1/health/ready` | `200` — `status=ok`, database `ok` |
| `GET /docs` | `200` — Swagger UI HTML served |
| `GET /openapi.json` | `200` — all expected routes present, `BearerAuth` bearer scheme declared |

### Controlled live API integration tests

Run ID: `20261216T193447Z-d3ce3e` (unique synthetic run).
**81 checks passed before restart + 22 checks passed after restart = 103/103 passed.**

| Area | Verified behavior |
|---|---|
| Registration | Two synthetic users registered (`201`) with distinct IDs; tokens returned; responses contained no `hashed_password` or `$argon2` material |
| Duplicate email | Re-registering same email → `409` `EMAIL_ALREADY_REGISTERED` |
| Login | Correct password → `200` with same user ID; wrong password → `401` `INVALID_CREDENTIALS` |
| `auth/me` and JWT | Valid token → `200`; missing token → `401` `NOT_AUTHENTICATED` with `WWW-Authenticate: Bearer`; malformed token → `401` `INVALID_TOKEN`; tampered signature → `401` `INVALID_TOKEN`; expired token (test-signed, `exp` in past) → `401` `TOKEN_EXPIRED` |
| Argon2id storage | Stored hashes start with `$argon2id$`, are not plaintext, verify with the correct password, and reject a wrong password; hashes were never returned by the API or printed |
| Profile | `GET /api/v1/users/me` → `200`; `PUT /api/v1/users/me` → `200`; updated `full_name`/`farming_type` persisted via API and direct DB read; no hash in response |
| Guest session | `POST /api/v1/auth/guest` → `201` with guest token, `session_id`, and limits; `GET /api/v1/auth/me` → `200` as guest; `guest_sessions` row persisted with future `expires_at` |
| Guest restrictions | Guest rejected with `403` `REGISTERED_ACCOUNT_REQUIRED` on `GET`/`PUT /api/v1/users/me` and `GET`/`POST`/`DELETE /api/v1/scans` |
| Scan creation | `POST /api/v1/scans` → `201`; `confidence` 1.0 boundary accepted; default `image_path=null`/`diagnosis_result={}` applied; explicit `diagnosis_result`/`image_path` persisted; invalid `confidence` values `1.01` and `-0.01` rejected with `422` `VALIDATION_ERROR` |
| Scan listing/filtering | `GET /api/v1/scans` returns user's own records with matching `total`; crop filter returned exact record; `GET /api/v1/scans/{id}` returned matching record |
| Ownership (2 users) | User B attempting `GET` or `DELETE` on user A's scan → `404` `SCAN_NOT_FOUND`; user A attempting user B's scan → `404`; foreign delete attempts did not remove records; each user lists only own records |
| Unauthorized access | Missing token on `GET`/`POST`/`DELETE /api/v1/scans` → `401` `NOT_AUTHENTICATED`; invalid token → `401` `INVALID_TOKEN` |
| Disposable delete | Created a dedicated disposable scan, deleted it with `DELETE /api/v1/scans/{id}` → `200` `{deleted: true, id: ...}`, subsequent `GET` → `404` `SCAN_NOT_FOUND`, excluded from list and removed from DB |

### Remote write accounting and SQLite absence

Authorized writes occurred only through the existing API contracts using uniquely identifiable synthetic records:

| Table | Baseline | After live API tests | Net change |
|---|---:|---:|---:|
| `users` | 0 | 2 | +2 synthetic users |
| `guest_sessions` | 0 | 1 | +1 synthetic guest session |
| `scan_records` | 0 | 3 | +4 created, 1 disposable deleted → +3 retained |
| `farming_types` | 1 | 1 | unchanged |
| `alembic_version` | 1 | 1 | unchanged |

The local SQLite database remained `users=0`, `guest_sessions=0`, `scan_records=0`, `farming_types=1`, `alembic_version=1` with the same SHA-256 hash, proving the live server was using Supabase and not SQLite.

### Retained synthetic demo records (intentionally preserved)

- `users`:
  - `id=1`, `email=phase6.demo.a.20261216t193447z-d3ce3e@example.com`, `full_name=Phase6 Demo Farmer A Updated 20261216T193447Z-d3ce3e`, `farming_type=mixed_crops`
  - `id=2`, `email=phase6.demo.b.20261216t193447z-d3ce3e@example.com`, `full_name=Phase6 Demo Farmer B 20261216T193447Z-d3ce3e`, `farming_type=mixed_crops`
- `guest_sessions`: 1 row, `session_id=1fc4ee2c-2018-4e9d-af70-0bf3245eb302` (expires naturally; guest token was not saved)
- `scan_records` retained:
  - `id=1`, `user_id=1`, `crop_name=Phase6 Demo Tomato 20261216T193447Z-d3ce3e`, `disease_name=Phase6 Synthetic Early Blight`, `confidence=0.91`
  - `id=2`, `user_id=1`, `crop_name=Phase6 Demo Basil 20261216T193447Z-d3ce3e`, `disease_name=Phase6 Synthetic Healthy`, `confidence=1.0`
  - `id=4`, `user_id=2`, `crop_name=Phase6 Demo Pepper 20261216T193447Z-d3ce3e`, `disease_name=Phase6 Synthetic Leaf Spot`, `confidence=0.87`
- Deleted disposable scan: `id=3` (`Phase6 Disposable Delete 20261216T193447Z-d3ce3e`) — absent from `scan_records`, as expected.

### Restart persistence

1. The FastAPI process was stopped; port `8000` confirmed no longer listening and health request failed.
2. FastAPI was started again against the same Supabase configuration; `/api/v1/health/ready` returned `200` with database `ok`.
3. All **22 post-restart checks passed**:
   - Synthetic users logged in again with the same IDs; updated profile name persisted (`GET /api/v1/users/me` and direct DB read).
   - User A's scans `id=1` and `id=2` and user B's scan `id=4` were listed and readable with intact fields; counts matched baseline + synthetic records.
   - Deleted disposable scan `id=3` remained `404 SCAN_NOT_FOUND`.
   - Cross-user ownership enforcement still returned `404 SCAN_NOT_FOUND`.
   - Direct read-only Supabase queries confirmed both users, updated `full_name`, all three retained scans, and the guest session row with future expiry.
   - Local SQLite counts and hash remained unchanged.

---

## 5. Local regression testing and isolation

### Isolation check

- Test fixtures create temporary SQLite databases under pytest `tmp_path`; test URLs are explicit `sqlite:///.../plant_health.db`.
- Tests use `create_app(...)` with injected settings; no test imports the module-level global `app`.
- All test-side `Settings(...)` calls explicitly pass `_env_file=None`, so tests cannot read `backend/.env` or connect to Supabase:
  - `backend/tests/conftest.py` (`make_settings`)
  - `backend/tests/test_database.py`
  - `backend/tests/test_providers.py`
- Static check confirmed every `Settings(` call under `backend/tests/` includes `_env_file=None`.
- No `DATABASE_URL` process environment override was present during test runs.

### Final regression result

```text
120 passed, 1 warning in 28.86s
```

- Warning is the pre-existing Starlette `TestClient`/`httpx` deprecation warning.
- These are **local isolated SQLite regression tests**, not Supabase integration tests; they cannot reach Supabase.
- SQLite SHA-256 before = after = backup hash `e097bf9d4a9bcaac92a3421790ef34e02bcd729e233a601c2e7859edfc5d7a2f`.
- Remote Supabase counts after the pytest run remained `users=2`, `guest_sessions=1`, `scan_records=3`, `farming_types=1`, `alembic_version=1`, proving pytest did not write to Supabase.

---

## 6. Chatbot boundary

- No `chat_sessions` or `chat_messages` tables were created; `public` contains only the 5 expected tables.
- The `users` table remains the existing integer-ID table; no schema changes were made.
- No Supabase Auth and no Flutter-to-Supabase direct connection were added.
- No AI/chatbot replacements or TFLite asset changes were made; `.env` uses `AI_PROVIDER=mock`.
- Chatbot integration remains deferred to Phase 10.

---

## 7. Files created or modified

### Created (untracked, no commit)

- `backend/docs/PHASE_6_MANUAL_TESTING.md` — updated manual testing guide with actual execution results.
- `backend/docs/PHASE_6_SUPABASE_INTEGRATION_REPORT.md` — this final verification report.

Temporary live-test scripts and logs were stored outside the repository at `C:\Users\MAHDI\AppData\Local\Temp\opencode\phase6\` and were not committed.

### Modified (uncommitted)

- `backend/tests/conftest.py` — test settings isolation (`_env_file=None`).
- `backend/tests/test_database.py` — test settings isolation (`_env_file=None`).
- `backend/tests/test_providers.py` — test settings isolation (`_env_file=None`).
- `backend/.env.example` — pre-existing Phase 5 uncommitted change preserved.
- `backend/.env` — **local only, Git-ignored, untracked:** earlier JWT secret rotation preserved; database password corrected by the user; `DATABASE_URL` not modified by this work.

### Pre-existing uncommitted Phase 5 files preserved

- `backend/docs/SUPABASE_SCHEMA.sql` (untracked)
- `backend/docs/SUPABASE_SETUP.md` (untracked)
- `backend/docs/SUPABASE_VERIFY.sql` (untracked)

### Not modified

- Flutter application files and AI/TFLite assets: untouched.
- Local SQLite database: untouched; backup created and verified.
- Remote Supabase schema, permissions, seed data, Alembic state: no schema/migration/permission changes; only authorized synthetic API writes described in §4.
- No commit and no push.

---

## 8. Findings, limitations, and Phase 7 readiness

- **Residual platform note:** `supabase_admin` default ACLs for future objects it creates remain at Supabase platform defaults. Current app tables/sequences are owned by `postgres` and have zero effective privileges for `anon`/`authenticated`/`service_role`; backend-created objects inherit only `postgres` privileges. Not a Phase 6 blocker; altering platform-owner defaults would require explicit approval and is out of scope.
- **TLS termination:** client-to-Session-Pooler TLS is active (`ssl_in_use=True`); `pg_stat_ssl` on the backend PID shows plain internal session because TLS terminates at the pooler. Not a security failure for the application connection.
- **Synthetic records:** the retained records listed in §4 were intentionally preserved; the disposable scan was deleted. The synthetic guest session expires naturally.
- **Automated live suite:** live Supabase checks were executed with temporary verification scripts outside the repo; the repository test suite remains isolated SQLite regression coverage by design.
- **Phase 7 readiness:** Phase 6 real Supabase integration is complete and verified. Phase 7 has **not** been started and awaits instruction.

### Final git status snapshot

- Branch: `feature/flutter-backend-integration` at `23a580e3efe57258e858b6e7185ecfebb8740c7e`.
- Modified: `backend/.env.example`, `backend/tests/conftest.py`, `backend/tests/test_database.py`, `backend/tests/test_providers.py`.
- Untracked: `backend/docs/PHASE_6_MANUAL_TESTING.md`, `backend/docs/PHASE_6_SUPABASE_INTEGRATION_REPORT.md`, `backend/docs/SUPABASE_SCHEMA.sql`, `backend/docs/SUPABASE_SETUP.md`, `backend/docs/SUPABASE_VERIFY.sql`.
- `backend/.env` remains ignored and untracked. No commit, no push.
