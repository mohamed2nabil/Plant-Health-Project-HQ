# Chat Persistence API Contract

**Applies to:** backend revision `0002_chat_persistence` (Phase 8.2)
**Status:** Backend implemented and tested with mock provider; Flutter integration is not yet implemented.

All endpoints are under `/api/v1` and require a **registered user** JWT:

```http
Authorization: Bearer <user_access_token>
```

| Caller | Result |
|---|---|
| Missing/invalid/expired token | `401` (`NOT_AUTHENTICATED`, `INVALID_TOKEN`, `TOKEN_EXPIRED`) |
| Guest token | `403 REGISTERED_ACCOUNT_REQUIRED` |
| Registered user | Scoped strictly to that user's `id`; client-supplied user IDs are rejected (`422`) |

Guests remain on-device/offline; they cannot use online chat or persisted conversations. All success responses use `{"success": true, "data": ...}`; errors use `{"success": false, "error": {"code": "...", "message": "..."}}`.

## Endpoints

### 1. Chat with persistence — `POST /api/v1/assistant/chat`

Requires registered user JWT. Existing request/response fields are preserved; persistence fields are additive.

Request (existing fields + optional `session_id`):

```json
{
  "message": "How can I treat early blight?",
  "language": "en",
  "context": {
    "crop": "Tomato",
    "disease": "Early Blight",
    "disease_id": "tomato_early_blight",
    "confidence": 0.84,
    "top_predictions": [{"disease": "Early Blight", "confidence": 0.84}]
  },
  "conversation_history": [],
  "session_id": "optional-uuid-of-owned-session"
}
```

- If `session_id` is omitted, a new chat session is created automatically (title derived from the first message, max 120 chars) and both messages are persisted.
- If `session_id` is supplied, it must exist and belong to the authenticated user; otherwise `404 CHAT_SESSION_NOT_FOUND`. The persisted session history (last 20 messages) is used for the prompt; a client-supplied `conversation_history` is ignored for an existing session.
- On provider failure, **nothing is persisted** (no new session, no partial messages, no duplicate user message).
- If an owned session already has 199+ messages, the request is rejected with `409 CHAT_HISTORY_LIMIT_REACHED` (max 200 messages/session).

Response (`data`):

```json
{
  "reply": "...",
  "language": "en",
  "provider": "mock",
  "suggested_questions": ["What causes it?", "How can I prevent it?", "What symptoms should I look for?"],
  "session_id": "uuid",
  "user_message_id": "uuid",
  "assistant_message_id": "uuid"
}
```

Limits: `message` max 2000 chars; `conversation_history` max 20 items; top predictions max 3.

### 2. Create session — `POST /api/v1/assistant/sessions`

Body (optional): `{"title": "Tomato talk"}` (`title` max 120 chars, extra fields forbidden).

Response `201`:

```json
{
  "id": "uuid",
  "user_id": 1,
  "title": "Tomato talk",
  "created_at": "2026-12-17T17:00:00Z",
  "updated_at": "2026-12-17T17:00:00Z"
}
```

### 3. List sessions — `GET /api/v1/assistant/sessions?limit=20&offset=0`

- `limit`: 1–100 (default 20); `offset`: >= 0 (default 0).
- Ordered by `updated_at` desc, then `created_at` desc.
- Response `data`: `{"items": [ChatSession...], "total": n, "limit": 20, "offset": 0}`.

### 4. Get session — `GET /api/v1/assistant/sessions/{session_id}`

Returns the owned session metadata (same shape as create). Invalid UUID -> `422 VALIDATION_ERROR`; missing/foreign -> `404 CHAT_SESSION_NOT_FOUND`.

### 5. Message history — `GET /api/v1/assistant/sessions/{session_id}/messages?limit=50&offset=0`

- `limit`: 1–100 (default 50); `offset`: >= 0 (default 0).
- Owned session required (`404 CHAT_SESSION_NOT_FOUND` otherwise).
- Ordered oldest first (`created_at` asc).
- Response `data`:

```json
{
  "items": [
    {
      "id": "uuid",
      "session_id": "uuid",
      "role": "user",
      "content": "How can I treat early blight?",
      "metadata": {"language": "en"},
      "created_at": "2026-12-17T17:00:00Z"
    },
    {
      "id": "uuid",
      "session_id": "uuid",
      "role": "assistant",
      "content": "...",
      "metadata": {
        "provider": "mock",
        "language": "en",
        "suggested_questions": ["..."]
      },
      "created_at": "2026-12-17T17:00:00Z"
    }
  ],
  "total": 2,
  "limit": 50,
  "offset": 0
}
```

### 6. Delete session — `DELETE /api/v1/assistant/sessions/{session_id}`

Deletes the owned session and cascades all its messages. Response `200`:

```json
{"deleted": true, "id": "uuid"}
```

Missing/foreign -> `404 CHAT_SESSION_NOT_FOUND`.

## Database notes

- Tables: `chat_sessions` (`id UUID`, `user_id INTEGER` FK -> `users.id` CASCADE, `title`, `created_at`, `updated_at`) and `chat_messages` (`id UUID`, `session_id UUID` FK -> `chat_sessions.id` CASCADE, `role` check `user|assistant`, `content`, `metadata` JSONB/JSON, `created_at`).
- Local SQLite uses Alembic revision `0002_chat_persistence`; remote Supabase migration SQL is in `docs/SUPABASE_CHAT_MIGRATION.sql` and has **not** been applied yet.
- Provider remains explicit mock mode until the team confirms real provider credentials/model/base URL.
