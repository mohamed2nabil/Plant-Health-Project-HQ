-- =============================================================================
-- Plant Health Backend - Supabase PostgreSQL Schema
-- =============================================================================
-- Source of truth : backend/alembic/versions/0001_initial.py (revision 0001_initial)
-- Dialect         : PostgreSQL (generated from Alembic offline SQL output)
-- Target          : Fresh Supabase project, executed once in the SQL Editor as
--                   the `postgres` role.
--
-- Architecture:
--   Flutter -> FastAPI REST API -> SQLAlchemy/psycopg -> Supabase PostgreSQL
--
-- Important:
--   * This script uses only PostgreSQL syntax and does not include any
--     destructive schema or data statements.
--   * It does not touch Supabase-managed schemas (auth, storage, realtime, etc.).
--   * It is NOT idempotent: rerunning it on an already-initialized database
--     aborts with an error and rolls back the entire transaction. No existing
--     data is modified. Use SUPABASE_VERIFY.sql to inspect an existing schema.
--   * Future schema changes must be delivered as Alembic migrations; do not
--     maintain a second independent schema.
--   * No credentials, secrets, or Supabase API keys are stored in this file.
-- =============================================================================

BEGIN;

SET LOCAL search_path TO public;

-- Guard: refuse to run if any application table already exists, so an existing
-- installation can never be overwritten by this initialization script.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relname IN (
              'alembic_version',
              'farming_types',
              'guest_sessions',
              'users',
              'scan_records'
          )
    ) THEN
        RAISE EXCEPTION
            'Plant Health application tables already exist in schema public. Aborting without changes. Use SUPABASE_VERIFY.sql to inspect the existing schema.';
    END IF;
END
$$;

-- -----------------------------------------------------------------------------
-- Alembic version tracking table (matches Alembic's default PostgreSQL DDL)
-- The revision row is inserted at the very end of this transaction.
-- -----------------------------------------------------------------------------
CREATE TABLE public.alembic_version (
    version_num VARCHAR(32) NOT NULL,
    CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num)
);

-- -----------------------------------------------------------------------------
-- farming_types: extensible lookup table, seeded with Mixed Crops
-- -----------------------------------------------------------------------------
CREATE TABLE public.farming_types (
    id SERIAL NOT NULL,
    code VARCHAR(64) NOT NULL,
    name_en VARCHAR(120) NOT NULL,
    name_ar VARCHAR(120) NOT NULL,
    is_active BOOLEAN DEFAULT true NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT uq_farming_types_code UNIQUE (code)
);

INSERT INTO public.farming_types (code, name_en, name_ar, is_active)
VALUES ('mixed_crops', 'Mixed Crops', 'محاصيل متنوعة', true);

-- -----------------------------------------------------------------------------
-- guest_sessions: temporary anonymous guest sessions (no personal data)
-- -----------------------------------------------------------------------------
CREATE TABLE public.guest_sessions (
    id SERIAL NOT NULL,
    session_id VARCHAR(36) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    expires_at TIMESTAMP WITH TIME ZONE NOT NULL,
    PRIMARY KEY (id)
);

CREATE INDEX ix_guest_sessions_expires_at
    ON public.guest_sessions (expires_at);

CREATE UNIQUE INDEX ix_guest_sessions_session_id
    ON public.guest_sessions (session_id);

-- -----------------------------------------------------------------------------
-- users: registered accounts (Argon2id password hashes only; never exposed)
-- -----------------------------------------------------------------------------
CREATE TABLE public.users (
    id SERIAL NOT NULL,
    full_name VARCHAR(120) NOT NULL,
    email VARCHAR(320) NOT NULL,
    hashed_password VARCHAR(255) NOT NULL,
    farming_type VARCHAR(64) DEFAULT 'mixed_crops' NOT NULL,
    is_active BOOLEAN DEFAULT true NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_users_farming_type
        FOREIGN KEY (farming_type)
        REFERENCES public.farming_types (code)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
);

CREATE UNIQUE INDEX ix_users_email
    ON public.users (email);

CREATE INDEX ix_users_farming_type
    ON public.users (farming_type);

-- -----------------------------------------------------------------------------
-- scan_records: cloud scan history, owner-scoped through users.id
-- Stores prediction result fields only; no image bytes are uploaded.
-- -----------------------------------------------------------------------------
CREATE TABLE public.scan_records (
    id SERIAL NOT NULL,
    user_id INTEGER NOT NULL,
    crop_name VARCHAR(80) NOT NULL,
    disease_name VARCHAR(120) NOT NULL,
    confidence FLOAT NOT NULL,
    image_path VARCHAR(1024),
    diagnosis_result JSON NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT ck_scan_records_confidence_range
        CHECK (confidence >= 0.0 AND confidence <= 1.0),
    CONSTRAINT fk_scan_records_user_id
        FOREIGN KEY (user_id)
        REFERENCES public.users (id)
        ON DELETE CASCADE
);

CREATE INDEX ix_scan_records_created_at
    ON public.scan_records (created_at);

CREATE INDEX ix_scan_records_user_created_at
    ON public.scan_records (user_id, created_at);

CREATE INDEX ix_scan_records_user_crop
    ON public.scan_records (user_id, crop_name);

CREATE INDEX ix_scan_records_user_id
    ON public.scan_records (user_id);

-- -----------------------------------------------------------------------------
-- Security configuration (private application tables behind FastAPI)
-- -----------------------------------------------------------------------------
-- The Flutter app never connects to PostgreSQL and Supabase Auth is not used.
-- The backend uses the PostgreSQL role `postgres` through SQLAlchemy/psycopg.
--
-- 1. Row Level Security is enabled with NO policies. This denies all Data API
--    access for roles subject to RLS, while the table owner / backend role can
--    continue to operate normally. Do not add anon/authenticated policies for
--    these private tables.
ALTER TABLE public.farming_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.guest_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scan_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.alembic_version ENABLE ROW LEVEL SECURITY;

-- 2. Remove any privileges on these tables from PUBLIC.
REVOKE ALL ON TABLE
    public.alembic_version,
    public.farming_types,
    public.guest_sessions,
    public.users,
    public.scan_records
FROM PUBLIC;

-- 3. Remove privileges from Supabase Data API roles when those roles exist.
--    `service_role` is also restricted because the backend connects directly to
--    PostgreSQL and does not use the Supabase Data API.
DO $$
DECLARE
    role_name text;
BEGIN
    FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated', 'service_role']
    LOOP
        IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = role_name) THEN
            EXECUTE format(
                'REVOKE ALL ON TABLE public.alembic_version, public.farming_types, public.guest_sessions, public.users, public.scan_records FROM %I',
                role_name
            );
            EXECUTE format(
                'REVOKE ALL ON SEQUENCE public.farming_types_id_seq, public.guest_sessions_id_seq, public.users_id_seq, public.scan_records_id_seq FROM %I',
                role_name
            );
            -- Prevent future tables/sequences created by this role (postgres)
            -- in schema public from being auto-granted to Data API roles.
            EXECUTE format(
                'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM %I',
                role_name
            );
            EXECUTE format(
                'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM %I',
                role_name
            );
        END IF;
    END LOOP;
END
$$;

-- 4. Ensure the intended backend database role (`postgres`) has the
--    permissions it needs for the application and future Alembic migrations.
--    The same role is provided by Supabase direct / session-pooler connection
--    strings (for example `postgres.<project-ref>` for the session pooler).
GRANT USAGE, CREATE ON SCHEMA public TO postgres;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    public.alembic_version,
    public.farming_types,
    public.guest_sessions,
    public.users,
    public.scan_records
TO postgres;
GRANT USAGE, SELECT ON SEQUENCE
    public.farming_types_id_seq,
    public.guest_sessions_id_seq,
    public.users_id_seq,
    public.scan_records_id_seq
TO postgres;

-- -----------------------------------------------------------------------------
-- Record the Alembic revision LAST, after all schema and security statements
-- have succeeded. Any earlier error rolls back the whole transaction, including
-- this row.
-- -----------------------------------------------------------------------------
INSERT INTO public.alembic_version (version_num)
VALUES ('0001_initial');

COMMIT;
