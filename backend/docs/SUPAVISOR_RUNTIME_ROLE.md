# Supavisor runtime role assessment

Supabase supports independently password-authenticated PostgreSQL login roles
through both shared Supavisor modes. Use the existing Session Pooler hostname
and port `5432`, with `plant_health_runtime.<project-ref>` as the username.
The direct PostgreSQL username would be `plant_health_runtime`. The pooler
looks up the role in Postgres without separate registration. This project's
new-role authentication remains to be tested. [Supabase authentication
troubleshooting](https://supabase.com/kb/troubleshooting/fatal-password-authentication-failed)

Session mode is compatible with the existing SQLAlchemy/psycopg configuration.
Transaction mode on port `6543` requires disabling psycopg automatic prepared
statements and accounting for pooler session limits before switching modes.
[Supavisor connection modes](https://supabase.com/docs/guides/database/connecting-to-postgres)

## Live schema and proposed grants

The read-only catalog audit found six application tables and
`alembic_version` owned by `postgres`. Each has RLS enabled, none has forced
RLS, and all seven have zero policies. The server uses `scram-sha-256`
password encryption. The proposed role name is available. The `public`
schema grants no `CREATE` to `PUBLIC`, and its tables and sequences have no
`PUBLIC` grants in the current catalog.

Give the runtime login `CONNECT` on the application database as needed and
`USAGE` on `public`. It needs no administrative role memberships, ownership,
`BYPASSRLS`, or DDL privileges. Add one policy per listed operation scoped
to `plant_health_runtime` and grant only the listed privileges.

| Table | Runtime privileges | Sequence |
| --- | --- | --- |
| `farming_types` | `SELECT` | None for runtime |
| `users` | `SELECT`, `INSERT`, `UPDATE` on `full_name`, `email`, `farming_type`, and `updated_at` | `USAGE` on `users_id_seq` |
| `guest_sessions` | `SELECT`, `INSERT` | `USAGE` on `guest_sessions_id_seq` |
| `scan_records` | `SELECT`, `INSERT`, `DELETE` | `USAGE` on `scan_records_id_seq` |
| `chat_sessions` | `SELECT`, `INSERT`, `DELETE`, `UPDATE` on `updated_at` | UUID |
| `chat_messages` | `SELECT`, `INSERT` | UUID |
| `alembic_version` | No runtime access | None |

The existing chat-message trigger updates `chat_sessions.updated_at` as the
caller. The column-level update grant and update policy cover both that
trigger and the explicit timestamp update in FastAPI. The existing foreign
key cascades message deletion when FastAPI deletes an owned chat session.
Keep the default active farming type seeded through migrations. FastAPI has
a fallback that attempts to insert it if the default lookup row is missing.

The policies admit the listed operations for the backend login across
application rows. FastAPI continues to enforce each signed-in user's
ownership when reading and writing scans and chats. It also needs to
look up users by email and read password hashes during login. The database
role therefore has service-wide access to the listed data and belongs
only in Vercel's sensitive server-side `DATABASE_URL`.
[Supabase authorization and RLS](https://supabase.com/docs/guides/database/postgres/row-level-security)

## Rollout after explicit approval

1. Provision the new login through an authorized administrative connection
   with an independent SCRAM credential. Use a masked `psql \password` prompt
   from a verified admin session. Keep password literals out of SQL Editor
   history, command arguments, and files. Start with connectivity only and
   verify `SELECT current_user` through the Session Pooler before granting
   application privileges. [Supabase credential
   provisioning](https://supabase.com/kb/troubleshooting/provisioning-credentials-without-log-exposure)
2. Establish the separate owner-level connection for the release. A runtime
   login cannot take the required full backup or alter `scan_records`.
   The current backup runner reads its connection from local `backend/.env`.
   Keep that operator configuration separate from Vercel's runtime secret.
   Verify the live backup and migration rehearsal before applying revision
   `0004_scan_client_scan_id`. If backing up after creating role-scoped
   policies, prepare a matching no-login role in the disposable restore
   cluster for policy references. Skipping ACL restoration does not skip
   RLS policy definitions.
3. Apply the approved operation-specific grants and policies, then confirm
   both application access and expected denials with the actual Vercel
   credential before promoting the staged deployment.

The permission matrix passed a focused rehearsal on disposable PostgreSQL
17.12 with RLS enabled and an existing restricted non-owner role. It covered
registration, login, guest sessions, profile update, idempotent scan upload
and deletion, chat timestamp updates, and cascading chat deletion. It denied
DDL, Alembic reads, password-hash changes, direct chat-message deletion,
lookup writes, and access to the unused farming-type sequence. The rehearsal
did not create any roles or test cloud authentication.
