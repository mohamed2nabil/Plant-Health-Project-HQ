# Phase 8.2 - Chat Persistence & Security Report

**Date:** 2026-12-17
**Branch:** `feature/flutter-backend-integration`
**Phase 8.1 checkpoint:** `1724be77339de0b34eb270e4338a37621c96cad7` (`feat(assistant): integrate teammate chatbot and knowledge base`)
**Phase 8.1 backup branch:** `backup/phase8-1-chatbot-integration` (same commit)
**Phase 8.1 local backup:** `C:\Users\MAHDI\Documents\Backups\phase8_1_chatbot_integration_20261217-165646` (13 files, manifest SHA-256 verified)

> Phase 8.2 changes are local and uncommitted/unpushed. Remote Supabase was not contacted, no remote SQL was executed, Flutter was not modified, and Phase 9 was not started.

---

## 1. Reference schema and database implementation

Reference: teammate schema `backend/database/schema.sql` at commit `92c742eee7fad37906109da333c1f9b98fd2bed4`.

### New SQLAlchemy models
- `app/db/models/chat_session.py` - `ChatSession` (`chat_sessions`):
  - `id` UUID (Python `uuid4` default; PostgreSQL `gen_random_uuid()` default in migration).
  - `user_id` INTEGER FK -> `users.id` `ON DELETE CASCADE` (matches existing `users.id` INTEGER).
  - `title` TEXT nullable.
  - `created_at` / `updated_at` TIMESTAMPTZ (UTC).
  - index `idx_chat_sessions_user_id`.
- `app/db/models/chat_message.py` - `ChatMessage` (`chat_messages`):
  - `id` UUID.
  - `session_id` UUID FK -> `chat_sessions.id` `ON DELETE CASCADE`.
  - `role` TEXT with `CHECK (role IN ('user', 'assistant'))`.
  - `content` TEXT NOT NULL.
  - `metadata` JSON on SQLite / JSONB on PostgreSQL, NOT NULL default `{}` (mapped as `message_metadata` in ORM because `metadata` is reserved by SQLAlchemy declarative; DB/API column name is `metadata`).
  - `created_at` TIMESTAMPTZ.
  - indexes `idx_chat_messages_session_id`, `idx_chat_messages_created_at`.
- `User.chat_sessions` relationship with delete-orphan cascade; DB FKs also cascade.
- Both models registered in `app/db/models/__init__.py`.

### Alembic migration
- New revision: `backend/alembic/versions/0002_chat_persistence.py` (`0002_chat_persistence`, down revision `0001_initial`).
- `0001_initial.py` was **not modified**.
- Upgrade creates both tables, constraints, indexes, and on PostgreSQL:
  - `update_chat_session_timestamp()` trigger function + `trg_update_chat_session_timestamp` AFTER INSERT trigger on `chat_messages`.
  - RLS enabled on both tables with no policies.
  - `REVOKE ALL` from `PUBLIC` and from `anon` / `authenticated` / `service_role` roles when present (tables and trigger function), default privileges revoked for those roles.
  - Grants `SELECT, INSERT, UPDATE, DELETE` on chat tables and `EXECUTE` on trigger function to `postgres` when present.
- Downgrade drops trigger/function on PostgreSQL, indexes, then tables.

## 2. Chat APIs and security

All endpoints require a **registered user JWT** via existing `get_current_user`; missing/invalid token -> 401; guest token -> 403 `REGISTERED_ACCOUNT_REQUIRED`. Ownership is always scoped to `current_user.id`; `user_id` is never accepted from clients (`extra="forbid"` rejects it with 422). Missing and foreign sessions return the same `404 CHAT_SESSION_NOT_FOUND` to avoid enumeration.

| Method | Endpoint | Purpose |
|---|---|---|
| `POST` | `/api/v1/assistant/chat` | Existing assistant chat, now authenticated and persisted |
| `POST` | `/api/v1/assistant/sessions` | Create empty/untitled or titled owned session (`201`) |
| `GET` | `/api/v1/assistant/sessions` | List owned sessions (paginated, `limit` 1–100) |
| `GET` | `/api/v1/assistant/sessions/{session_id}` | Retrieve owned session metadata |
| `GET` | `/api/v1/assistant/sessions/{session_id}/messages` | Message history oldest-first (paginated, `limit` 1–100) |
| `DELETE` | `/api/v1/assistant/sessions/{session_id}` | Delete owned session and cascade messages |

Persistence behavior on `POST /api/v1/assistant/chat`:
- Existing request fields preserved; optional `session_id` added.
- Existing response fields preserved (`reply`, `language`, `provider`, `suggested_questions`); additive `session_id`, `user_message_id`, `assistant_message_id`.
- If `session_id` omitted, a new session is created with a title derived from the first message (max 120 chars).
- If `session_id` supplied, ownership and capacity are checked before calling the provider; persisted session history (last 20 messages) is used for the prompt.
- Provider call completes before any DB write. The session (if new) and user/assistant messages are written in a **single transaction** only after provider success; provider failure leaves no session/messages and no duplicates.
- Limits: message max 2000 chars, history max 20 items per request, prompt rebuild uses last 20 stored messages, max 200 messages per session (`409 CHAT_HISTORY_LIMIT_REACHED`), list limits max 100.
- Message metadata stores safe fields (`language`, `has_context` for user; `provider`, `language`, `suggested_questions` for assistant). No secrets or provider internals.

API contract for future Flutter integration: `backend/docs/CHAT_API.md`.

## 3. Changed/added files

**Added**
- `backend/alembic/versions/0002_chat_persistence.py`
- `backend/app/db/models/chat_session.py`
- `backend/app/db/models/chat_message.py`
- `backend/app/schemas/chat.py`
- `backend/app/services/chat_service.py`
- `backend/app/api/v1/endpoints/chat_sessions.py`
- `backend/tests/test_chat.py`
- `backend/docs/CHAT_API.md`
- `backend/docs/SUPABASE_CHAT_MIGRATION.sql`
- `backend/docs/SUPABASE_CHAT_VERIFY.sql`
- `backend/docs/PHASE_8_2_CHAT_PERSISTENCE_REPORT.md`

**Modified**
- `backend/app/api/v1/endpoints/assistant.py` - user JWT + DB dependencies, session history/capacity, atomic persistence, additive response IDs.
- `backend/app/api/v1/router.py` - includes chat session router.
- `backend/app/core/exceptions.py` - `ChatSessionNotFoundError`, `ChatHistoryLimitError`.
- `backend/app/db/models/__init__.py`, `backend/app/db/models/user.py` - register models + user cascade relationship.
- `backend/app/schemas/assistant.py` - optional `session_id`, additive persistence IDs.
- `backend/tests/conftest.py` - optional provider on `make_db_client`, authenticated DB client helper.
- `backend/tests/test_assistant.py` - authenticated DB fixture; response shape includes additive IDs.
- `backend/tests/test_errors.py` - provider/rate-limit/validation tests now use authenticated DB client.
- `backend/tests/test_database.py` - migration head `0002_chat_persistence`, chat table/index/constraint checks, no-DB chat expectation 503, OpenAPI routes.

## 4. Migration status and Supabase preparation

- **Isolated SQLite migration:** PASS. `alembic upgrade head` on fresh temporary SQLite creates `chat_sessions`, `chat_messages`, indexes, constraints and version `0002_chat_persistence`; `downgrade base` removes all tables. Repeated upgrade idempotent.
- **PostgreSQL live server:** **not available locally** (no PostgreSQL service/process, `psql`, or Docker). No PostgreSQL runtime test performed.
- **PostgreSQL offline generation/review:** PASS. Generated Alembic offline SQL for `0001_initial -> 0002_chat_persistence` with a non-connecting fake PostgreSQL URL and inspected output: UUID + `gen_random_uuid()` defaults, INTEGER user FK CASCADE, UUID session FK CASCADE, role CHECK, JSONB metadata default, indexes, trigger function/trigger, RLS enablement, revoke/grant blocks, and revision update all render correctly.
- **Supabase migration SQL:** `backend/docs/SUPABASE_CHAT_MIGRATION.sql` generated from the Alembic output plus review guard (requires `alembic_version=0001_initial`, aborts if chat tables already exist), explicit `search_path`, and transaction. **Not applied remotely.**
- **Read-only verification queries:** `backend/docs/SUPABASE_CHAT_VERIFY.sql` (SELECT-only metadata checks for tables, columns/types, constraints/FKs/check, indexes, trigger/function, RLS/policy counts, grants/function ACL, revision, row counts only). **Not run against remote Supabase.**
- Local `.env` database configuration was not used for any migration or test; remote Supabase was never contacted. Awaiting explicit approval before applying migration SQL.

## 5. Verification and test results

Affected tests included `tests/test_chat.py`, `tests/test_database.py`, `tests/test_assistant.py`, `tests/test_errors.py`, plus new knowledge/provider tests from Phase 8.1.

Full isolated backend regression from `backend/`:

```powershell
.\.venv\Scripts\python.exe -m pytest -q
```

Result: **142 passed, 1 warning** in 63.66s (exit `0`). The warning is the pre-existing `StarletteDeprecationWarning` (`httpx` with `starlette.testclient`). Tests use temporary SQLite only; no remote database or network provider was contacted. Provider remains explicit **mock mode**.

Coverage added:
- Migration upgrade/downgrade on isolated SQLite, columns, indexes, check constraint, FKs cascade.
- User JWT required, guest denied, invalid token rejected.
- Session creation (with/without body/title), list, retrieval, message history, deletion.
- Ownership isolation across users (404 for foreign session/messages/chat usage/delete; no cross-user leakage).
- Client-supplied `user_id` rejected; malformed UUID/missing session rejected.
- Atomic persistence, session continuation, stored-history prompt use, metadata, IDs.
- Provider failure leaves no new session/messages and no duplicates; existing session unchanged.
- Limits (list limits 422, session capacity 409 with no provider call), cascade on session delete and user delete.
- Role check constraint and cascade behavior on SQLite.

## 6. Security verification summary

- Online chat and all session/message endpoints require valid registered-user JWT; guests receive 403 and cannot access persisted conversations.
- Ownership checks use authenticated user ID on every query; no client-supplied user ID accepted.
- Missing vs foreign session returns identical 404 to prevent ID enumeration.
- No partial writes: provider is called before persistence; both messages (+ auto-created session) commit atomically; failures roll back with no DB changes.
- Message/session limits enforced; strict Pydantic schemas reject unknown fields (including `user_id`).
- PostgreSQL migration applies RLS (no policies), revokes PUBLIC/Data API table and function privileges, and leaves access to backend `postgres` role; offline SQL reviewed.
- No secrets added or exposed; local `.env`, credentials, and remote Supabase untouched.

## 7. Remaining blockers / deferred items

- **Remote Supabase migration not applied:** requires user review/approval of `SUPABASE_CHAT_MIGRATION.sql` after confirming live PostgreSQL compatibility; then run `SUPABASE_CHAT_VERIFY.sql` read-only.
- **Live PostgreSQL runtime verification:** no local PostgreSQL server available; only offline SQL generation/review completed. Live trigger/RLS/grant behavior should be verified on a non-production/test PostgreSQL/Supabase environment when available.
- **Real provider confirmation:** remains explicit mock mode until teammate final provider/model/base URL/credentials are confirmed; not network-tested.
- **Flutter integration:** API contract documented (`CHAT_API.md`); Flutter not modified, so client-side auth/session UI and sync remain future work.
- Phase 8.2 changes are uncommitted/unpushed; Phase 9 not started.
