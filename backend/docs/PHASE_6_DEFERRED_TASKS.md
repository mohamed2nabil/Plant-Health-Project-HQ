# Phase 6 — Deferred Tasks for Later Phases

**Date:** 2026-12-16
**Status:** Recorded after Phase 6 completion. No Phase 7 work has started.

These items are intentionally deferred and are not part of the Phase 6 checkpoint.

---

## Phase 12 — Production security hardening

- Implement refresh tokens.
- Implement token rotation and revocation.
- Add session management.
- Introduce a restricted PostgreSQL runtime role instead of using the database owner role for application runtime access.
- Perform additional production security hardening (for example: stricter CORS, rate limiting review, secret management, audit logging, and deployment hardening).

---

## Before final delivery — remaining manual verification

The Phase 6 live integration run already exercised these flows against Supabase. A final manual Swagger/API delivery pass remains:

- Remaining manual Swagger API tests.
- JWT authentication.
- Profile retrieval and update.
- Scan creation, listing, and deletion.
- Guest sessions.
- User ownership and authorization.
- Supabase data persistence verification.

---

## Phase 10 — Chatbot integration

- Integrate the teammate's actual chatbot.
- Review the revised chatbot SQL schema.
- Ensure integer user identifiers match the existing `users` table.
- Add chatbot tables through a reviewed Alembic migration.

---

## Boundaries

- Do not add chatbot tables (`chat_sessions`/`chat_messages`) before the reviewed Phase 10 migration.
- Do not replace the existing integer-ID `users` table or introduce Supabase Auth for the chatbot.
- Do not connect Flutter directly to Supabase.
- Phase 7 has not been started.
