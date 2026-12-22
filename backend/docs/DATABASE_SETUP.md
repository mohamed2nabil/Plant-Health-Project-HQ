# Database Setup

Plant Health Backend uses **SQLAlchemy 2** ORM models with **Alembic** migrations.
SQLite is the local-development default; PostgreSQL is configured only through the
`DATABASE_URL` environment variable.

## 1. Requirements

Runtime dependencies are in `backend/requirements.txt` (restored from the original
six lines and extended; existing dependencies were preserved):

- Existing: `fastapi`, `uvicorn[standard]`, `pydantic`, `pydantic-settings`, `httpx`
- Added: `sqlalchemy`, `alembic`, `pyjwt`, `argon2-cffi`, `email-validator`,
  `psycopg[binary]`

Install from `backend/`:

```powershell
# Windows PowerShell (from backend/)
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
```

```bash
# macOS/Linux
python -m pip install -r requirements-dev.txt
```

## 2. Local SQLite setup (default)

`Settings.database_url` defaults to `sqlite:///./plant_health.db` (relative to the
current working directory, so run commands from `backend/`). The file is ignored
by Git (`*.db` in `.gitignore`).

From `backend/`:

```powershell
# Optional: create a local .env from the template
Copy-Item .env.example .env

# Create/upgrade the schema and seed the default farming type
.\.venv\Scripts\python.exe -m alembic upgrade head

# Run the API
.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

With an activated virtualenv, `alembic upgrade head` and `uvicorn app.main:app ...`
are equivalent.

After startup/migration:

- Swagger UI: http://127.0.0.1:8000/docs
- Health: http://127.0.0.1:8000/api/v1/health (database check should be `ok`)
- Default database file: `backend/plant_health.db`

### Reset local development DB

```powershell
# From backend/ — destructive to local data only (never commit the DB file)
Remove-Item .\plant_health.db
.\.venv\Scripts\python.exe -m alembic upgrade head
```

## 3. PostgreSQL configuration

PostgreSQL uses the `psycopg` v3 driver. Create a database/user, then set
`DATABASE_URL` in `backend/.env` or the process environment:

```ini
DATABASE_URL=postgresql+psycopg://plant_health:strong-password@localhost:5432/plant_health
```

Then run the same migrations from `backend/`:

```powershell
$env:DATABASE_URL = "postgresql+psycopg://plant_health:strong-password@localhost:5432/plant_health"
.\.venv\Scripts\python.exe -m alembic upgrade head
```

No application code changes are needed. Notes:

- URL-encode special characters in passwords (Alembic escapes `%` when loading
  the URL internally).
- Never commit `.env` or real credentials; `.env` is ignored by Git.
- The database URL is never logged or returned by health endpoints.
- `DATABASE_URL=` (empty) normalizes to `None`: health reports `not_configured`
  and the new account/scan endpoints return `503 DATABASE_NOT_CONFIGURED`;
  health/assistant routes still work.

## 4. Schema overview

Migration `0001_initial` creates:

### `farming_types` — extensible lookup

| Column | Type | Constraints |
|---|---|---|
| `id` | Integer | Primary key |
| `code` | String(64) | Not null, unique (`uq_farming_types_code`) |
| `name_en` | String(120) | Not null |
| `name_ar` | String(120) | Not null |
| `is_active` | Boolean | Not null, default true |
| `created_at` | DateTime(tz) | Not null, UTC default |

Seeded row: `code=mixed_crops`, `name_en=Mixed Crops`, `name_ar=محاصيل متنوعة`
(display label `Mixed Crops (محاصيل متنوعة)`). New farming types can be added as
rows without schema changes.

### `users` — registered accounts

| Column | Type | Constraints |
|---|---|---|
| `id` | Integer | Primary key |
| `full_name` | String(120) | Not null |
| `email` | String(320) | Not null, unique index `ix_users_email`, stored lowercase |
| `hashed_password` | String(255) | Not null, Argon2id hash; never returned |
| `farming_type` | String(64) | Not null, default `mixed_crops`, index, FK → `farming_types.code` (`ON UPDATE CASCADE`, `ON DELETE RESTRICT`) |
| `is_active` | Boolean | Not null, default true |
| `created_at` | DateTime(tz) | Not null, UTC |
| `updated_at` | DateTime(tz) | Not null, UTC, updated on profile changes |

### `guest_sessions` — temporary anonymous sessions

| Column | Type | Constraints |
|---|---|---|
| `id` | Integer | Primary key |
| `session_id` | String(36) | Not null, unique index; UUID4 public identifier |
| `created_at` | DateTime(tz) | Not null, UTC |
| `expires_at` | DateTime(tz) | Not null, indexed; checked on every guest request |

No personal data is stored. Guests have no link to `users`.

### `scan_records` — cloud scan history

| Column | Type | Constraints |
|---|---|---|
| `id` | Integer | Primary key |
| `user_id` | Integer | Not null, FK → `users.id` (`ON DELETE CASCADE`), indexed |
| `crop_name` | String(80) | Not null |
| `disease_name` | String(120) | Not null |
| `confidence` | Float | Not null, check `0.0 <= confidence <= 1.0` |
| `image_path` | String(1024) | Nullable optional local-path/URL reference; no image bytes stored |
| `diagnosis_result` | JSON | Not null, default `{}`; client-supplied structured result |
| `created_at` | DateTime(tz) | Not null, UTC, indexed |

Additional indexes: `(user_id, created_at)` and `(user_id, crop_name)` for history
ordering/filtering. Deleting a user cascades to that user's scan records. SQLite
connections enable `PRAGMA foreign_keys=ON`.

Relationships: `User.scans` (one-to-many, delete-orphan/cascade) ↔
`ScanRecord.user`; `FarmingType.users` ↔ `User.farming_type_record`.

The backend only stores prediction results sent by the mobile app. Detection
(TFLite) and the app's local SQLite history remain on-device and unchanged.

## 5. Alembic commands

Run from `backend/` (or prefix with `-c backend/alembic.ini` when invoked elsewhere):

```powershell
.\.venv\Scripts\python.exe -m alembic current      # show applied revision
.\.venv\Scripts\python.exe -m alembic history      # revision history
.\.venv\Scripts\python.exe -m alembic upgrade head # apply migrations
.\.venv\Scripts\python.exe -m alembic downgrade -1 # roll back one revision
.\.venv\Scripts\python.exe -m alembic downgrade base
```

After changing models, generate a new migration and review it before applying:

```powershell
.\.venv\Scripts\python.exe -m alembic revision --autogenerate -m "describe change"
.\.venv\Scripts\python.exe -m alembic upgrade head
```

`alembic/env.py` reads `DATABASE_URL` from the same Pydantic `Settings` as the app and
uses SQLite batch mode (`render_as_batch=True`) for future ALTER migrations.

**Current migration status:** `0001_initial` (head) creates all four tables, indexes,
constraints and the default farming-type seed. It was applied and verified on fresh
SQLite (including downgrade/upgrade cycle tests) and applied to the local
`backend/plant_health.db`.

## 6. Configuration reference

| Variable | Default | Notes |
|---|---|---|
| `DATABASE_URL` | `sqlite:///./plant_health.db` | SQLite local; use `postgresql+psycopg://...` for PostgreSQL; empty → `None` |
| `JWT_SECRET_KEY` | development placeholder | **Required strong 32+ char secret in production**; generate with `python -c "import secrets; print(secrets.token_urlsafe(48))"` |
| `JWT_ALGORITHM` | `HS256` | Allowed: HS256/HS384/HS512 |
| `JWT_ACCESS_TOKEN_EXPIRE_MINUTES` | `60` | Positive integer |
| `JWT_ISSUER` | `plant-health-backend` | Validated on decode |
| `GUEST_SESSION_EXPIRE_HOURS` | `24` | Positive integer |

## 7. Tests

```powershell
$env:PYTHONIOENCODING='utf-8'
.\.venv\Scripts\python.exe -m pytest -q
```

Tests use isolated temporary SQLite files for auth/scan/database cases and
`database_url=None` for the original health/assistant tests. No production database
or network is touched. The migration test upgrades a fresh temp SQLite DB, checks
tables/indexes/seed, and downgrades to base.
