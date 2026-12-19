-- =============================================================================
-- Plant Health Backend - Supabase PostgreSQL Chat Migration Verification
-- =============================================================================
-- Read-only (SELECT only) checks for revision 0002_chat_persistence.
-- Does not select chat content, metadata, user rows, or credentials.
-- Run after SUPABASE_CHAT_MIGRATION.sql is approved and applied.
-- =============================================================================

-- 1. Expected chat tables (expect 2 rows, table_exists = true).
WITH expected_tables(table_name) AS (
    VALUES ('chat_sessions'), ('chat_messages')
)
SELECT
    e.table_name,
    (c.oid IS NOT NULL) AS table_exists
FROM expected_tables e
LEFT JOIN pg_catalog.pg_namespace n ON n.nspname = 'public'
LEFT JOIN pg_catalog.pg_class c
    ON c.relnamespace = n.oid
   AND c.relname = e.table_name
   AND c.relkind = 'r'
ORDER BY e.table_name;

-- 2. Expected columns and types.
-- chat_sessions: id uuid, user_id integer, title text, created_at/updated_at timestamptz
-- chat_messages: id uuid, session_id uuid, role text, content text,
--                metadata jsonb, created_at timestamptz
SELECT
    table_name,
    ordinal_position,
    column_name,
    data_type,
    udt_name,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('chat_sessions', 'chat_messages')
ORDER BY table_name, ordinal_position;

-- 3. Constraints: primary keys, role check, foreign keys with cascade.
SELECT
    tc.table_name,
    tc.constraint_name,
    tc.constraint_type,
    kcu.column_name,
    rc.delete_rule,
    ccu.table_name AS referenced_table_name,
    ccu.column_name AS referenced_column_name,
    cc.check_clause
FROM information_schema.table_constraints tc
LEFT JOIN information_schema.key_column_usage kcu
    ON kcu.constraint_schema = tc.constraint_schema
   AND kcu.constraint_name = tc.constraint_name
   AND kcu.table_schema = tc.table_schema
   AND kcu.table_name = tc.table_name
LEFT JOIN information_schema.referential_constraints rc
    ON rc.constraint_schema = tc.constraint_schema
   AND rc.constraint_name = tc.constraint_name
LEFT JOIN information_schema.constraint_column_usage ccu
    ON ccu.constraint_schema = tc.constraint_schema
   AND ccu.constraint_name = tc.constraint_name
   AND tc.constraint_type = 'FOREIGN KEY'
LEFT JOIN information_schema.check_constraints cc
    ON cc.constraint_schema = tc.constraint_schema
   AND cc.constraint_name = tc.constraint_name
   AND tc.constraint_type = 'CHECK'
WHERE tc.table_schema = 'public'
  AND tc.table_name IN ('chat_sessions', 'chat_messages')
ORDER BY tc.table_name, tc.constraint_type, tc.constraint_name, kcu.ordinal_position;

-- 4. Expected indexes (expect 3 named idx_* indexes plus PK indexes).
SELECT
    tablename AS table_name,
    indexname AS index_name,
    indexdef AS index_definition
FROM pg_catalog.pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('chat_sessions', 'chat_messages')
ORDER BY tablename, indexname;

-- 5. Trigger/function presence.
SELECT
    p.proname AS function_name,
    pg_catalog.pg_get_function_identity_arguments(p.oid) AS arguments
FROM pg_catalog.pg_proc p
JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'update_chat_session_timestamp';

SELECT
    event_object_table AS table_name,
    trigger_name,
    event_manipulation,
    action_timing
FROM information_schema.triggers
WHERE trigger_schema = 'public'
  AND trigger_name = 'trg_update_chat_session_timestamp';

-- 6. RLS state and policy count.
-- Expect rls_enabled = true, rls_forced = false, policy_count = 0 for both.
SELECT
    c.relname AS table_name,
    pg_catalog.pg_get_userbyid(c.relowner) AS table_owner,
    c.relrowsecurity AS rls_enabled,
    c.relforcerowsecurity AS rls_forced,
    (
        SELECT COUNT(*)
        FROM pg_catalog.pg_policies p
        WHERE p.schemaname = 'public'
          AND p.tablename = c.relname
    ) AS policy_count
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind = 'r'
  AND c.relname IN ('chat_sessions', 'chat_messages')
ORDER BY c.relname;

-- 7. Table grants. Expect no rows for PUBLIC/anon/authenticated/service_role;
-- only intended backend role `postgres` remains.
SELECT
    g.table_name,
    g.grantee,
    g.privilege_type,
    g.is_grantable
FROM information_schema.role_table_grants g
WHERE g.table_schema = 'public'
  AND g.table_name IN ('chat_sessions', 'chat_messages')
  AND g.grantee IN ('PUBLIC', 'anon', 'authenticated', 'service_role', 'postgres')
ORDER BY g.table_name, g.grantee, g.privilege_type;

-- 8. Function execution privileges should not be granted to PUBLIC/Data API roles.
SELECT
    p.proname AS function_name,
    CASE WHEN a.grantee = 0 THEN 'PUBLIC'
         ELSE pg_catalog.pg_get_userbyid(a.grantee)
    END AS grantee,
    a.privilege_type
FROM pg_catalog.pg_proc p
JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(
    COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
) AS a
WHERE n.nspname = 'public'
  AND p.proname = 'update_chat_session_timestamp'
ORDER BY grantee, privilege_type;

-- 9. Alembic revision (expect exactly 0002_chat_persistence).
SELECT
    version_num,
    (version_num = '0002_chat_persistence') AS is_expected_revision,
    (SELECT COUNT(*) FROM public.alembic_version) AS version_row_count
FROM public.alembic_version;

-- 10. Row counts only (no content/metadata read). Expect 0 on a fresh migration.
SELECT 'chat_sessions' AS table_name, COUNT(*) AS row_count
FROM public.chat_sessions
UNION ALL
SELECT 'chat_messages', COUNT(*)
FROM public.chat_messages;
