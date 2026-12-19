-- =============================================================================
-- Plant Health Backend - Supabase PostgreSQL Read-Only Verification Queries
-- =============================================================================
-- Run these queries in the Supabase SQL Editor after executing
-- SUPABASE_SCHEMA.sql. Every statement in this file is read-only (SELECT only).
-- No user records or password hashes are selected; only schema metadata and the
-- non-sensitive farming_types seed rows are inspected.
-- =============================================================================

-- 1. Expected application tables (expect 5 rows, all present = true).
WITH expected_tables(table_name) AS (
    VALUES
        ('alembic_version'),
        ('farming_types'),
        ('guest_sessions'),
        ('users'),
        ('scan_records')
)
SELECT
    e.table_name,
    (c.oid IS NOT NULL) AS table_exists
FROM expected_tables e
LEFT JOIN pg_catalog.pg_namespace n
    ON n.nspname = 'public'
LEFT JOIN pg_catalog.pg_class c
    ON c.relnamespace = n.oid
   AND c.relname = e.table_name
   AND c.relkind = 'r'
ORDER BY e.table_name;

-- 2. Expected column counts per table.
WITH expected_counts(table_name, expected_columns) AS (
    VALUES
        ('alembic_version', 1),
        ('farming_types', 6),
        ('guest_sessions', 4),
        ('users', 8),
        ('scan_records', 8)
),
actual_counts AS (
    SELECT table_name, COUNT(*) AS actual_columns
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name IN (
          'alembic_version',
          'farming_types',
          'guest_sessions',
          'users',
          'scan_records'
      )
    GROUP BY table_name
)
SELECT
    e.table_name,
    e.expected_columns,
    COALESCE(a.actual_columns, 0) AS actual_columns,
    (COALESCE(a.actual_columns, 0) = e.expected_columns) AS column_count_ok
FROM expected_counts e
LEFT JOIN actual_counts a ON a.table_name = e.table_name
ORDER BY e.table_name;

-- 3. Expected columns, data types, nullability, and defaults (metadata only).
SELECT
    table_name,
    ordinal_position,
    column_name,
    data_type,
    udt_name,
    is_nullable,
    column_default,
    character_maximum_length,
    datetime_precision
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN (
      'alembic_version',
      'farming_types',
      'guest_sessions',
      'users',
      'scan_records'
  )
ORDER BY table_name, ordinal_position;

-- 4. Primary keys, unique constraints, check constraints, and foreign keys.
SELECT
    tc.table_name,
    tc.constraint_name,
    tc.constraint_type,
    kcu.column_name,
    kcu.ordinal_position,
    rc.update_rule,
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
  AND tc.table_name IN (
      'alembic_version',
      'farming_types',
      'guest_sessions',
      'users',
      'scan_records'
  )
ORDER BY tc.table_name, tc.constraint_type, tc.constraint_name, kcu.ordinal_position;

-- 5. Indexes on application tables (includes primary-key and unique indexes).
SELECT
    schemaname AS schema_name,
    tablename AS table_name,
    indexname AS index_name,
    indexdef AS index_definition
FROM pg_catalog.pg_indexes
WHERE schemaname = 'public'
  AND tablename IN (
      'alembic_version',
      'farming_types',
      'guest_sessions',
      'users',
      'scan_records'
  )
ORDER BY tablename, indexname;

-- 6. Farming type seed data (expect mixed_crops / Mixed Crops / محاصيل متنوعة).
SELECT
    id,
    code,
    name_en,
    name_ar,
    is_active,
    created_at,
    (
        code = 'mixed_crops'
        AND name_en = 'Mixed Crops'
        AND name_ar = 'محاصيل متنوعة'
        AND is_active = true
    ) AS seed_values_ok
FROM public.farming_types
ORDER BY id;

-- 7. Alembic migration version (expect exactly one row: 0001_initial).
SELECT
    version_num,
    (version_num = '0001_initial') AS is_expected_revision,
    (SELECT COUNT(*) FROM public.alembic_version) AS version_row_count
FROM public.alembic_version;

-- 8. Row Level Security state and policy counts.
-- Expected: rls_enabled = true, rls_forced = false, policy_count = 0 for all
-- private application tables.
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
  AND c.relname IN (
      'alembic_version',
      'farming_types',
      'guest_sessions',
      'users',
      'scan_records'
  )
ORDER BY c.relname;

-- 9. Table grants for application tables.
-- Expected after hardening: no rows for anon, authenticated, service_role, or
-- PUBLIC; only the intended backend role (postgres) remains.
SELECT
    g.table_name,
    g.grantee,
    g.privilege_type,
    g.is_grantable
FROM information_schema.role_table_grants g
WHERE g.table_schema = 'public'
  AND g.table_name IN (
      'alembic_version',
      'farming_types',
      'guest_sessions',
      'users',
      'scan_records'
  )
  AND g.grantee IN ('PUBLIC', 'anon', 'authenticated', 'service_role', 'postgres')
ORDER BY g.table_name, g.grantee, g.privilege_type;

-- 10. Schema-level privileges for the Data API roles and the backend role.
-- Expected: anon/authenticated should not have CREATE on public; postgres has
-- USAGE and CREATE.
SELECT
    r.role_name,
    CASE
        WHEN EXISTS (
            SELECT 1 FROM pg_catalog.pg_roles pr WHERE pr.rolname = r.role_name
        )
        THEN pg_catalog.has_schema_privilege(r.role_name, 'public', 'USAGE')
        ELSE NULL
    END AS has_usage,
    CASE
        WHEN EXISTS (
            SELECT 1 FROM pg_catalog.pg_roles pr WHERE pr.rolname = r.role_name
        )
        THEN pg_catalog.has_schema_privilege(r.role_name, 'public', 'CREATE')
        ELSE NULL
    END AS has_create
FROM (
    VALUES
        ('anon'),
        ('authenticated'),
        ('service_role'),
        ('postgres')
) AS r(role_name)
WHERE EXISTS (
    SELECT 1
    FROM pg_catalog.pg_roles pr
    WHERE pr.rolname = r.role_name
)
ORDER BY r.role_name;

-- 11. Check for unintended default privileges in schema public for the Data API
-- roles (expect no rows for anon/authenticated/service_role/PUBLIC).
SELECT
    pg_catalog.pg_get_userbyid(d.defaclrole) AS creating_role,
    n.nspname AS schema_name,
    d.defaclobjtype AS object_type,
    CASE
        WHEN a.grantee = 0 THEN 'PUBLIC'
        ELSE pg_catalog.pg_get_userbyid(a.grantee)
    END AS grantee,
    a.privilege_type
FROM pg_catalog.pg_default_acl d
JOIN pg_catalog.pg_namespace n ON n.oid = d.defaclnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) AS a
WHERE n.nspname = 'public'
  AND (
      a.grantee = 0
      OR pg_catalog.pg_get_userbyid(a.grantee) IN (
          'anon',
          'authenticated',
          'service_role'
      )
  )
ORDER BY creating_role, object_type, grantee, privilege_type;
