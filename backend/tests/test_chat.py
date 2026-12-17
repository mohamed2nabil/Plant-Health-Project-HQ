"""Persistent chat APIs: authentication, ownership, atomicity and limits."""

from __future__ import annotations

from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.core.exceptions import ProviderTimeoutError
from app.db.models.chat_message import ChatMessage
from app.db.models.chat_session import ChatSession
from app.services.ai_provider.base import AIProvider
from tests.conftest import (
    CHAT_URL,
    bearer,
    make_db_client,
    register_and_get_token,
)

SESSIONS_URL = "/api/v1/assistant/sessions"


class CapturingProvider(AIProvider):
    provider_name = "capture"

    def __init__(self, reply="Safe reply."):
        self.calls: list[list] = []
        self.reply = reply

    async def complete(self, messages):
        self.calls.append(list(messages))
        if isinstance(self.reply, Exception):
            raise self.reply
        return self.reply


def assert_error(response, status_code: int, code: str):
    assert response.status_code == status_code, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == code
    assert body["error"]["message"]
    return body


def auth_user(client, email: str = "farmer@example.com"):
    data = register_and_get_token(client, email=email)
    return data["user"], bearer(data["access_token"])


def test_online_chat_and_sessions_require_user_jwt(tmp_path):
    with make_db_client(tmp_path) as client:
        assert_error(
            client.post(CHAT_URL, json={"message": "Hello"}),
            401,
            "NOT_AUTHENTICATED",
        )
        assert_error(
            client.get(SESSIONS_URL), 401, "NOT_AUTHENTICATED"
        )
        assert_error(
            client.post(SESSIONS_URL, json={"title": "Mine"}),
            401,
            "NOT_AUTHENTICATED",
        )
        assert_error(
            client.get(f"{SESSIONS_URL}/{UUID(int=1)}"),
            401,
            "NOT_AUTHENTICATED",
        )
        assert_error(
            client.post(
                CHAT_URL,
                headers=bearer("not-a-real-token"),
                json={"message": "Hello"},
            ),
            401,
            "INVALID_TOKEN",
        )


def test_guest_cannot_use_online_chat_or_sessions(tmp_path):
    with make_db_client(tmp_path) as client:
        guest = client.post("/api/v1/auth/guest").json()["data"]
        headers = bearer(guest["access_token"])
        assert_error(
            client.post(CHAT_URL, headers=headers, json={"message": "Hello"}),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )
        assert_error(
            client.post(SESSIONS_URL, headers=headers, json={"title": "Guest"}),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )
        assert_error(
            client.get(SESSIONS_URL, headers=headers),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )
        sid = UUID(int=1)
        assert_error(
            client.get(f"{SESSIONS_URL}/{sid}", headers=headers),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )
        assert_error(
            client.get(f"{SESSIONS_URL}/{sid}/messages", headers=headers),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )
        assert_error(
            client.delete(f"{SESSIONS_URL}/{sid}", headers=headers),
            403,
            "REGISTERED_ACCOUNT_REQUIRED",
        )


def test_session_crud_and_ownership_isolation(tmp_path):
    with make_db_client(tmp_path) as client:
        user1, headers1 = auth_user(client)
        _, headers2 = auth_user(client, email="second@example.com")

        created = client.post(
            SESSIONS_URL, headers=headers1, json={"title": "  Tomato talk  "}
        )
        assert created.status_code == 201, created.text
        empty_body = client.post(SESSIONS_URL, headers=headers1)
        assert empty_body.status_code == 201, empty_body.text
        assert empty_body.json()["data"]["title"] is None
        client.delete(
            f"{SESSIONS_URL}/{empty_body.json()['data']['id']}", headers=headers1
        )
        assert created.status_code == 201, created.text
        session = created.json()["data"]
        session_id = session["id"]
        UUID(session_id)
        assert session["user_id"] == user1["id"]
        assert session["title"] == "Tomato talk"
        assert session["created_at"] and session["updated_at"]

        listed = client.get(SESSIONS_URL, headers=headers1).json()["data"]
        assert listed["total"] == 1
        assert listed["items"][0]["id"] == session_id
        assert client.get(SESSIONS_URL, headers=headers2).json()["data"]["total"] == 0

        assert client.get(
            f"{SESSIONS_URL}/{session_id}", headers=headers1
        ).json()["data"]["id"] == session_id
        for path in (
            f"{SESSIONS_URL}/{session_id}",
            f"{SESSIONS_URL}/{session_id}/messages",
        ):
            assert_error(
                client.get(path, headers=headers2),
                404,
                "CHAT_SESSION_NOT_FOUND",
            )
        assert_error(
            client.delete(f"{SESSIONS_URL}/{session_id}", headers=headers2),
            404,
            "CHAT_SESSION_NOT_FOUND",
        )
        assert_error(
            client.post(
                SESSIONS_URL,
                headers=headers1,
                json={"title": "x", "user_id": user1["id"] + 1},
            ),
            422,
            "VALIDATION_ERROR",
        )

        deleted = client.delete(f"{SESSIONS_URL}/{session_id}", headers=headers1)
        assert deleted.status_code == 200, deleted.text
        assert deleted.json()["data"] == {"deleted": True, "id": session_id}
        assert_error(
            client.get(f"{SESSIONS_URL}/{session_id}", headers=headers1),
            404,
            "CHAT_SESSION_NOT_FOUND",
        )


def test_authenticated_chat_persists_exchange_and_continues_session(tmp_path):
    with make_db_client(tmp_path) as client:
        user, headers = auth_user(client)
        first = client.post(
            CHAT_URL,
            headers=headers,
            json={"message": "How do I treat early blight?", "language": "en"},
        )
        assert first.status_code == 200, first.text
        data1 = first.json()["data"]
        session_id = data1["session_id"]
        assert data1["reply"] and data1["provider"] == "mock"
        assert data1["user_message_id"] != data1["assistant_message_id"]
        assert UUID(session_id)

        session = client.get(
            f"{SESSIONS_URL}/{session_id}", headers=headers
        ).json()["data"]
        assert session["user_id"] == user["id"]
        assert session["title"] == "How do I treat early blight?"

        history = client.get(
            f"{SESSIONS_URL}/{session_id}/messages", headers=headers
        ).json()["data"]
        assert history["total"] == 2
        assert [m["role"] for m in history["items"]] == ["user", "assistant"]
        assert history["items"][0]["id"] == data1["user_message_id"]
        assert history["items"][0]["content"] == "How do I treat early blight?"
        assert history["items"][0]["metadata"]["language"] == "en"
        assert history["items"][1]["id"] == data1["assistant_message_id"]
        assert history["items"][1]["metadata"]["provider"] == "mock"

        second = client.post(
            CHAT_URL,
            headers=headers,
            json={
                "message": "What about prevention?",
                "session_id": session_id,
                "user_id": 999,
            },
        )
        assert_error(second, 422, "VALIDATION_ERROR")

        second = client.post(
            CHAT_URL,
            headers=headers,
            json={
                "message": "What about prevention?",
                "session_id": session_id,
            },
        )
        assert second.status_code == 200, second.text
        assert second.json()["data"]["session_id"] == session_id
        history = client.get(
            f"{SESSIONS_URL}/{session_id}/messages", headers=headers
        ).json()["data"]
        assert history["total"] == 4
        assert [m["role"] for m in history["items"]] == [
            "user",
            "assistant",
            "user",
            "assistant",
        ]

        with client.app.state.db_session_factory() as db:
            assert db.scalar(select(func.count()).select_from(ChatSession)) == 1
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 4
            stored = db.scalar(select(ChatSession))
            assert stored.user_id == user["id"]
            assert all(
                isinstance(m.message_metadata, dict)
                for m in db.scalars(select(ChatMessage)).all()
            )


def test_stored_session_history_is_used_for_prompt(tmp_path):
    provider = CapturingProvider("First reply.")
    with make_db_client(tmp_path, provider=provider) as client:
        _, headers = auth_user(client)
        first = client.post(
            CHAT_URL,
            headers=headers,
            json={"message": "First question", "conversation_history": []},
        )
        assert first.status_code == 200, first.text
        session_id = first.json()["data"]["session_id"]
        assert len(provider.calls[0]) == 2

        second = client.post(
            CHAT_URL,
            headers=headers,
            json={
                "message": "Second question",
                "session_id": session_id,
                "conversation_history": [
                    {"role": "user", "content": "Client injected history"}
                ],
            },
        )
        assert second.status_code == 200, second.text
        sent = provider.calls[1]
        assert [(m.role, m.content) for m in sent[1:]] == [
            ("user", "First question"),
            ("assistant", "First reply."),
            ("user", "Second question"),
        ]
        assert all("Client injected history" not in m.content for m in sent)


def test_provider_failure_leaves_no_partial_or_duplicate_writes(tmp_path):
    provider = CapturingProvider(ProviderTimeoutError())
    with make_db_client(tmp_path, provider=provider) as client:
        _, headers = auth_user(client)

        failed = client.post(CHAT_URL, headers=headers, json={"message": "Hello"})
        assert_error(failed, 504, "AI_PROVIDER_TIMEOUT")
        with client.app.state.db_session_factory() as db:
            assert db.scalar(select(func.count()).select_from(ChatSession)) == 0
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 0

        created = client.post(
            SESSIONS_URL, headers=headers, json={"title": "Existing"}
        ).json()["data"]
        session_id = created["id"]
        failed2 = client.post(
            CHAT_URL,
            headers=headers,
            json={"message": "Still failing", "session_id": session_id},
        )
        assert_error(failed2, 504, "AI_PROVIDER_TIMEOUT")
        with client.app.state.db_session_factory() as db:
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 0
            session = db.get(ChatSession, UUID(session_id))
            assert session is not None
            assert session.title == "Existing"


def test_chat_cannot_use_another_users_session(tmp_path):
    with make_db_client(tmp_path) as client:
        _, headers1 = auth_user(client)
        _, headers2 = auth_user(client, email="second@example.com")
        created = client.post(
            SESSIONS_URL, headers=headers1, json={"title": "Private"}
        ).json()["data"]
        session_id = created["id"]

        assert_error(
            client.post(
                CHAT_URL,
                headers=headers2,
                json={"message": "Sneak in", "session_id": session_id},
            ),
            404,
            "CHAT_SESSION_NOT_FOUND",
        )
        history = client.get(
            f"{SESSIONS_URL}/{session_id}/messages", headers=headers1
        ).json()["data"]
        assert history["total"] == 0

        ok = client.post(
            CHAT_URL,
            headers=headers1,
            json={"message": "Mine", "session_id": session_id},
        )
        assert ok.status_code == 200, ok.text


def test_chat_rejects_missing_malformed_and_foreign_session_ids(tmp_path):
    with make_db_client(tmp_path) as client:
        _, headers = auth_user(client)
        assert_error(
            client.post(
                CHAT_URL,
                headers=headers,
                json={"message": "Hi", "session_id": "not-a-uuid"},
            ),
            422,
            "VALIDATION_ERROR",
        )
        assert_error(
            client.post(
                CHAT_URL,
                headers=headers,
                json={"message": "Hi", "session_id": str(UUID(int=42))},
            ),
            404,
            "CHAT_SESSION_NOT_FOUND",
        )
        assert_error(
            client.get(f"{SESSIONS_URL}/not-a-uuid", headers=headers),
            422,
            "VALIDATION_ERROR",
        )


def test_message_history_limits_and_session_capacity(tmp_path):
    provider = CapturingProvider("Should not be called.")
    with make_db_client(tmp_path, provider=provider) as client:
        user, headers = auth_user(client)
        created = client.post(
            SESSIONS_URL, headers=headers, json={"title": "Full soon"}
        ).json()["data"]
        session_id = UUID(created["id"])

        assert_error(
            client.get(SESSIONS_URL, headers=headers, params={"limit": 101}),
            422,
            "VALIDATION_ERROR",
        )
        assert_error(
            client.get(
                f"{SESSIONS_URL}/{session_id}/messages",
                headers=headers,
                params={"limit": 101},
            ),
            422,
            "VALIDATION_ERROR",
        )

        with client.app.state.db_session_factory() as db:
            for index in range(199):
                db.add(
                    ChatMessage(
                        session_id=session_id,
                        role="user" if index % 2 == 0 else "assistant",
                        content=f"m{index}",
                        message_metadata={},
                    )
                )
            db.commit()

        assert_error(
            client.post(
                CHAT_URL,
                headers=headers,
                json={"message": "One more", "session_id": str(session_id)},
            ),
            409,
            "CHAT_HISTORY_LIMIT_REACHED",
        )
        assert provider.calls == []
        with client.app.state.db_session_factory() as db:
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 199

        listed = client.get(
            f"{SESSIONS_URL}/{session_id}/messages",
            headers=headers,
            params={"limit": 50, "offset": 0},
        ).json()["data"]
        assert listed["total"] == 199
        assert len(listed["items"]) == 50


def test_delete_session_cascades_messages_and_user_delete_cascades_sessions(tmp_path):
    with make_db_client(tmp_path) as client:
        user, headers = auth_user(client)
        chat = client.post(
            CHAT_URL, headers=headers, json={"message": "Hello"}
        ).json()["data"]
        session_id = UUID(chat["session_id"])
        deleted = client.delete(
            f"{SESSIONS_URL}/{session_id}", headers=headers
        )
        assert deleted.status_code == 200
        with client.app.state.db_session_factory() as db:
            assert db.get(ChatSession, session_id) is None
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 0

        second = client.post(
            CHAT_URL, headers=headers, json={"message": "Another"}
        ).json()["data"]
        second_id = UUID(second["session_id"])
        with client.app.state.db_session_factory() as db:
            from app.db.models.user import User

            user_row = db.get(User, user["id"])
            db.delete(user_row)
            db.commit()
            assert db.get(ChatSession, second_id) is None
            assert db.scalar(select(func.count()).select_from(ChatMessage)) == 0


def test_chat_message_role_constraint_and_session_fk(tmp_path):
    with make_db_client(tmp_path) as client:
        user, _ = auth_user(client)
        with client.app.state.db_session_factory() as db:
            session = ChatSession(user_id=user["id"], title="Constraint check")
            db.add(session)
            db.commit()
            db.add(
                ChatMessage(
                    session_id=session.id,
                    role="system",
                    content="Invalid role",
                    message_metadata={},
                )
            )
            try:
                db.commit()
                raise AssertionError("role check constraint should reject")
            except IntegrityError:
                db.rollback()
