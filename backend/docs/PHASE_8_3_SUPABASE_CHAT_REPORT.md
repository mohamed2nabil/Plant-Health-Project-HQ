# Phase 8.3 - Supabase Chat Migration Report

**Date:** 2026-12-17
**Branch:** `feature/flutter-backend-integration`
**Status:** **COMPLETE** - isolated PostgreSQL 17.12 verification passed, Supabase chat migration applied, remote schema verified, live mock-mode smoke tests passed with clean-up.

---

## 1. Phase 8.2 checkpoint and local backup

- **Checkpoint commit:** `27b7348cc175d097f09bfb887b21f9e3d1b7eae6` - `feat(assistant): add persistent chat sessions and security`
- **Backup branch:** `backup/phase8-2-chat-persistence` (same commit)
- **Local backup directory:** `C:\Users\MAHDI\Documents\Backups\phase8_2_chat_persistence_20261217-171408`
- **Backup contents:** 21 Phase 8.2 files + `SHA256SUMS.txt`; all hashes verified (`manifest_verified=True`).
- Previous checkpoints preserved: `backup/phase8-1-chatbot-integration` (`1724be77339de0b34eb270e4338a37621c96cad7`), `backup/phase7-flutter-baseline` (`250b47dd55f124fae95a990e599c79d511f05467`), `backup/phase6-supabase-integration` (`6c978cc7e2d1d656eac3213edc3f3fe6a17bc344`).

## 2. Isolated local PostgreSQL 17 runtime

No Docker, WSL, or administrator installation was used.

- **Official source:** EDB PostgreSQL 17.12 Windows x64 binary archive `postgresql-17.12-4-windows-x64-binaries.zip` from `get.enterprisedb.com`, with the official `.sha256` sidecar.
- **Integrity:** SHA-256 verified before extraction: `a8cc32b7b87f849fe02f53a07a08f5f3fea1941bd607d347f1454e0502806a08` (match).
- **Runtime:** extracted portable binaries under `C:\Users\MAHDI\AppData\Local\Temp\opencode\pg17\pgsql`; `postgres --version` = PostgreSQL 17.12 (matches remote Supabase server version 17.12 / `170012`).
- **Isolated cluster:** `C:\Users\MAHDI\AppData\Local\Temp\opencode\pg17\data`, localhost port `55432`, random separate passwords stored only outside the repository.
- **Separate credentials/roles:**
  - `pgtest_admin`: cluster bootstrap/admin role (superuser), used only for role/database setup and probe cleanup.
  - `postgres`: non-superuser database owner and migration/backend role, matching the remote backend role characteristics.
  - `anon`, `authenticated`, `service_role`: simulated Supabase Data API roles, with pre-0002 default table privileges granted to verify revocation.
- **Test database:** `plant_health_test` (isolated PostgreSQL database; remote Supabase was not used for these tests).
- **Post-test state:** local server stopped cleanly; port `55432` not listening.

## 3. Isolated PostgreSQL migration verification

Executed from an empty database as the non-superuser `postgres` role:

- **Upgrade path:** empty -> `0001_initial` -> `0002_chat_persistence` (exit `0`).
- **Schema checks (all PASS):**
  - `chat_sessions`: UUID PK with `gen_random_uuid()`, INTEGER `user_id`, `title`, timezone-aware timestamps.
  - `chat_messages`: UUID PK/session FK, `role`, `content`, JSONB `metadata` default `'{}'::jsonb`, timezone-aware `created_at`.
  - Role check `ck_chat_messages_role`, FK cascades `fk_chat_sessions_user_id` -> `users(id)` and `fk_chat_messages_session_id` -> `chat_sessions(id)` both `ON DELETE CASCADE`.
  - Indexes `idx_chat_sessions_user_id`, `idx_chat_messages_session_id`, `idx_chat_messages_created_at`.
  - Trigger `trg_update_chat_session_timestamp` enabled and function `public.update_chat_session_timestamp()` present.
  - RLS enabled on both tables, not forced, zero policies.
- **Behavior checks (all PASS):**
  - UUID defaults for sessions/messages; timestamps timezone-aware; JSONB default `{}` and round-trip nested metadata.
  - Message insert updates `chat_sessions.updated_at` via trigger.
  - Invalid role rejected by check constraint; invalid session/user FKs rejected.
  - Deleting a session cascades its messages; deleting a user cascades sessions and messages.
- **Effective privilege checks (all PASS):**
  - No `PUBLIC` table grants on chat tables; no Data API table/function execute privileges for `anon`, `authenticated`, `service_role` (checked via `has_*_privilege` and actual `SET ROLE` access denial).
  - Backend `postgres` role retains `SELECT/INSERT/UPDATE/DELETE` and function `EXECUTE`.
  - Default table grants for objects created by `postgres` were removed: a probe table created after migration had no Data API grants (probe rolled back).
  - RLS probe role with explicit `SELECT/INSERT/UPDATE/DELETE` grants saw 0 existing rows and its insert was blocked by RLS policy (no policies), confirming RLS is effective beyond privilege revocation.
- **Downgrade/upgrade checks (all PASS):**
  - `0002 -> 0001`: chat tables, trigger, and function removed; existing tables preserved.
  - Re-upgrade `0001 -> 0002`: chat tables/trigger restored.
  - `downgrade base`: all application tables removed; `upgrade 0001_initial` and `upgrade head` from empty succeeded again.
- **Exact Supabase SQL file local test:** applied `backend/docs/SUPABASE_CHAT_MIGRATION.sql` to a local `0001_initial` database successfully (exit `0`, revision updated to `0002_chat_persistence`). Re-running it hit the guard and aborted with `Chat tables already exist in schema public` without changing revision or tables. Local read-only `backend/docs/SUPABASE_CHAT_VERIFY.sql` executed successfully.

## 4. Remote read-only preflight

Verified against Supabase in a read-only transaction (rolled back; only metadata/counts printed):

- PostgreSQL server version `170012` (17.12), connected as `postgres` (`is_superuser=off`), `CREATE` on `public` allowed, `gen_random_uuid()` available.
- Alembic revision before migration: `0001_initial`.
- Public tables: `alembic_version`, `farming_types`, `guest_sessions`, `scan_records`, `users`; all owned by `postgres`; no chat tables and no `update_chat_session_timestamp` function.
- Baseline counts: `farming_types=1`, `users=3`, `guest_sessions=1`, `scan_records=3`.
- Roles `anon`, `authenticated`, `service_role` present.

## 5. Remote migration application and post-verification

- **Applied migration:** only the reviewed new Alembic revision `0002_chat_persistence` (`0001_initial -> 0002_chat_persistence`) via `alembic upgrade head` from the backend with remote `.env` configuration. Alembic 1.20 rejected online range revision `0001_initial:0002_chat_persistence` before any DB change; preflight confirmed `0001_initial`, then `upgrade head` ran only the new revision (exit `0`).
- **Post-migration remote verification: 39 checks PASS** in a read-only transaction:
  - Revision `0002_chat_persistence`; all expected tables present; existing counts unchanged (`farming_types=1`, `users=3`, `guest_sessions=1`, `scan_records=3`); chat tables empty after migration (`0`, `0`).
  - Columns/types/defaults verified (UUID/`gen_random_uuid()`, INTEGER user FK, JSONB metadata default, timestamptz).
  - Role check, cascade FKs, indexes, trigger/function present.
  - RLS enabled on both chat tables, not forced, policy count `0`.
  - Effective privileges: no `PUBLIC` grants; `anon`/`authenticated`/`service_role` denied all DML on both chat tables and denied function execute; backend `postgres` has required DML and function execute.
  - Default table privileges for objects created by `postgres` have no Data API grants (`0` offending entries).
- **Security observation:** pre-existing Supabase platform default privileges for creator role `supabase_admin` in schema `public` still include table grants for `anon`/`authenticated`/`service_role` (24 data-role entries). They are owned by `supabase_admin`, are not alterable by the non-superuser backend `postgres` role, and do **not** grant access to `chat_sessions`/`chat_messages` (created by `postgres`, explicitly revoked and verified denied). Existing baseline tables were already hardened the same way. Recorded as an informational residual, not a migration blocker.
- No existing tables or data were modified by the migration.

## 6. Live API smoke tests (synthetic data, mock mode)

Ran the backend via local Uvicorn on `127.0.0.1:8011` against remote Supabase with `AI_PROVIDER=mock` explicitly enforced (no API key present). **27 checks PASS**:

- Health live; missing token -> `401 NOT_AUTHENTICATED`; registered synthetic users A/B created; guest session created.
- Guest denied `403 REGISTERED_ACCOUNT_REQUIRED` on sessions and online chat.
- A: auto-created session via `POST /api/v1/assistant/chat`, mock provider response, additive `session_id`/message IDs; persisted 2-message history with mock metadata; continued session persisted 4 messages.
- A: explicit session create (`201`), list includes owned sessions; cross-user B access to A's session/messages/chat/delete -> `404 CHAT_SESSION_NOT_FOUND`, no data change; A deleted both sessions and they disappeared.
- **Clean-up:** only the newly created synthetic user rows (by exact generated emails; cascade chat sessions/messages) and guest session row created in this run were deleted. Final remote counts restored to baseline: `farming_types=1`, `users=3`, `guest_sessions=1`, `scan_records=3`, `chat_sessions=0`, `chat_messages=0`; no synthetic users left. Smoke Uvicorn process stopped.

## 7. Test results summary

- **Phase 8.2 regression (reused, no code changes):** 142 passed, 1 warning (pre-existing Starlette/httpx deprecation warning).
- **Isolated PostgreSQL 17.12:** all migration/schema/behavior/privilege/RLS/downgrade checks plus SQL-file test PASS.
- **Remote post-migration verification:** 39 checks PASS.
- **Live mock smoke tests:** 27 checks PASS; cleanup restored baseline data.
- No full regression suite was rerun because no application code changed in Phase 8.3.

## 8. AI provider configuration

- Effective local provider remains **mock** (`ai_provider=mock`, no API key present); mock mode was enforced for smoke tests.
- Teammate-confirmed target configuration for future local setup (not activated):
  - `AI_PROVIDER=openai_compatible`
  - `AI_BASE_URL=https://openrouter.ai/api/v1`
  - `AI_MODEL=openrouter/free`
- No provider/model/base URL or secret configuration was changed. Real provider remains inactive until the API key is configured locally.

## 9. Remaining blockers / follow-ups

- **AI API key pending:** real OpenRouter provider cannot be activated/tested until the user configures the key locally; mock mode remains active.
- **Informational residual:** `supabase_admin`-owned default privileges in `public` remain a Supabase platform setting; chat tables themselves are verified inaccessible to Data API roles.
- Report file is uncommitted/unpushed. No Flutter changes, AI model replacement, knowledge-base expansion, push, or Phase 9 work performed.
