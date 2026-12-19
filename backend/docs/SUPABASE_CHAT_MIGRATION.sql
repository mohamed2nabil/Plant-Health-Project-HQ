-- =============================================================================
-- Plant Health Backend - Supabase PostgreSQL Chat Persistence Migration
-- =============================================================================
-- Source          : backend/alembic/versions/0002_chat_persistence.py
--                  (revision 0002_chat_persistence, revises 0001_initial)
-- Prerequisite    : database already at revision 0001_initial
--                  (backend/docs/SUPABASE_SCHEMA.sql applied)
-- Dialect         : PostgreSQL / Supabase PostgreSQL
-- Status          : NOT APPLIED to remote Supabase. Review and obtain approval
--                   before running in the Supabase SQL Editor as `postgres`.
--
-- Safety notes:
--   * Creates only new chat_sessions/chat_messages tables, indexes, trigger,
--     and function; does not modify existing tables, data, or 0001_initial.
--   * Enables RLS with no policies and revokes Data API privileges, matching
--     the existing backend-only security approach.
--   * No credentials, secrets, or API keys are present in this file.
--   * Not idempotent: running it again after 0002_chat_persistence is present
--     fails and rolls back. Verify current revision first with
--     SUPABASE_CHAT_VERIFY.sql.
-- =============================================================================

BEGIN;

SET LOCAL search_path TO public;

-- Guard: require the expected baseline revision and refuse if chat tables exist.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relname IN ('chat_sessions', 'chat_messages')
    ) THEN
        RAISE EXCEPTION
            'Chat tables already exist in schema public. Aborting without changes. Use SUPABASE_CHAT_VERIFY.sql to inspect.';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.alembic_version
        WHERE version_num = '0001_initial'
    ) THEN
        RAISE EXCEPTION
            'Expected alembic revision 0001_initial before applying chat migration. Aborting without changes.';
    END IF;
END
$$;

-- 1. Chat sessions: UUID identifier, INTEGER registered-user FK (matches users.id).
CREATE TABLE public.chat_sessions (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    user_id INTEGER NOT NULL,
    title TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_chat_sessions_user_id
        FOREIGN KEY (user_id) REFERENCES public.users (id) ON DELETE CASCADE
);

CREATE INDEX idx_chat_sessions_user_id
    ON public.chat_sessions (user_id);

-- 2. Chat messages: UUID identifier, UUID session FK, role check, JSONB metadata.
CREATE TABLE public.chat_messages (
    id UUID DEFAULT gen_random_uuid() NOT NULL,
    session_id UUID NOT NULL,
    role TEXT NOT NULL,
    content TEXT NOT NULL,
    metadata JSONB DEFAULT '{}'::jsonb NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT ck_chat_messages_role CHECK (role IN ('user', 'assistant')),
    CONSTRAINT fk_chat_messages_session_id
        FOREIGN KEY (session_id) REFERENCES public.chat_sessions (id) ON DELETE CASCADE
);

CREATE INDEX idx_chat_messages_session_id
    ON public.chat_messages (session_id);

CREATE INDEX idx_chat_messages_created_at
    ON public.chat_messages (created_at);

-- 3. Keep chat_sessions.updated_at current on message inserts.
CREATE OR REPLACE FUNCTION public.update_chat_session_timestamp()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE public.chat_sessions
    SET updated_at = NOW()
    WHERE id = NEW.session_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_update_chat_session_timestamp
    ON public.chat_messages;

CREATE TRIGGER trg_update_chat_session_timestamp
AFTER INSERT ON public.chat_messages
FOR EACH ROW
EXECUTE FUNCTION public.update_chat_session_timestamp();

-- 4. Backend-only security: RLS with no policies, restrict PUBLIC/Data API roles.
ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.chat_sessions, public.chat_messages FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_chat_session_timestamp() FROM PUBLIC;

DO $$
DECLARE
    role_name text;
BEGIN
    FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated', 'service_role']
    LOOP
        IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = role_name) THEN
            EXECUTE format(
                'REVOKE ALL ON TABLE public.chat_sessions, public.chat_messages FROM %I',
                role_name
            );
            EXECUTE format(
                'REVOKE ALL ON FUNCTION public.update_chat_session_timestamp() FROM %I',
                role_name
            );
            EXECUTE format(
                'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM %I',
                role_name
            );
        END IF;
    END LOOP;
END
$$;

-- 5. Ensure the intended backend role retains access when present.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'postgres') THEN
        GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
            public.chat_sessions, public.chat_messages TO postgres;
        GRANT EXECUTE ON FUNCTION
            public.update_chat_session_timestamp() TO postgres;
    END IF;
END
$$;

-- 6. Record the new Alembic revision inside the same transaction.
UPDATE public.alembic_version
SET version_num = '0002_chat_persistence'
WHERE version_num = '0001_initial';

COMMIT;
