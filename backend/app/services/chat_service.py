"""Persistent chat session/message business logic (owner-scoped)."""

from __future__ import annotations

from datetime import timedelta
from uuid import UUID

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.exceptions import ChatHistoryLimitError, ChatSessionNotFoundError
from app.db.models.chat_message import ChatMessage
from app.db.models.chat_session import ChatSession
from app.schemas.assistant import (
    MAX_MESSAGE_LENGTH,
    AssistantChatRequest,
    AssistantReplyData,
    ChatHistoryMessage,
)
from app.schemas.chat import (
    MAX_HISTORY_CONTEXT_MESSAGES,
    MAX_SESSION_MESSAGES,
    MAX_SESSION_TITLE_LENGTH,
    ChatMessageData,
    ChatMessageListData,
    ChatSessionCreateRequest,
    ChatSessionData,
    ChatSessionDeleteData,
    ChatSessionListData,
)
from app.utils.sanitize import clean_text
from app.utils.time import utcnow


class ChatService:
    def __init__(self, db: Session) -> None:
        self.db = db

    # -- sessions -----------------------------------------------------------

    def create_session(
        self, *, user_id: int, payload: ChatSessionCreateRequest
    ) -> ChatSessionData:
        session = ChatSession(user_id=user_id, title=payload.title)
        self.db.add(session)
        try:
            self.db.commit()
        except Exception:
            self.db.rollback()
            raise
        self.db.refresh(session)
        return ChatSessionData.from_model(session)

    def list_sessions(
        self, *, user_id: int, limit: int = 20, offset: int = 0
    ) -> ChatSessionListData:
        filters = [ChatSession.user_id == user_id]
        total = (
            self.db.scalar(
                select(func.count()).select_from(ChatSession).where(*filters)
            )
            or 0
        )
        rows = self.db.scalars(
            select(ChatSession)
            .where(*filters)
            .order_by(
                ChatSession.updated_at.desc(),
                ChatSession.created_at.desc(),
                ChatSession.id,
            )
            .limit(limit)
            .offset(offset)
        ).all()
        return ChatSessionListData(
            items=[ChatSessionData.from_model(row) for row in rows],
            total=int(total),
            limit=limit,
            offset=offset,
        )

    def get_owned_session(self, *, user_id: int, session_id: UUID) -> ChatSession:
        session = self.db.scalar(
            select(ChatSession).where(
                ChatSession.id == session_id,
                ChatSession.user_id == user_id,
            )
        )
        if session is None:
            # Same response for missing and foreign sessions to avoid ID
            # enumeration across users.
            raise ChatSessionNotFoundError()
        return session

    def get_session(self, *, user_id: int, session_id: UUID) -> ChatSessionData:
        return ChatSessionData.from_model(
            self.get_owned_session(user_id=user_id, session_id=session_id)
        )

    def delete_session(
        self, *, user_id: int, session_id: UUID
    ) -> ChatSessionDeleteData:
        session = self.get_owned_session(user_id=user_id, session_id=session_id)
        deleted_id = session.id
        self.db.delete(session)
        try:
            self.db.commit()
        except Exception:
            self.db.rollback()
            raise
        return ChatSessionDeleteData(deleted=True, id=deleted_id)

    # -- messages -----------------------------------------------------------

    def list_messages(
        self,
        *,
        user_id: int,
        session_id: UUID,
        limit: int = 50,
        offset: int = 0,
    ) -> ChatMessageListData:
        session = self.get_owned_session(user_id=user_id, session_id=session_id)
        filters = [ChatMessage.session_id == session.id]
        total = (
            self.db.scalar(
                select(func.count()).select_from(ChatMessage).where(*filters)
            )
            or 0
        )
        rows = self.db.scalars(
            select(ChatMessage)
            .where(*filters)
            .order_by(ChatMessage.created_at.asc(), ChatMessage.id.asc())
            .limit(limit)
            .offset(offset)
        ).all()
        return ChatMessageListData(
            items=[ChatMessageData.from_model(row) for row in rows],
            total=int(total),
            limit=limit,
            offset=offset,
        )

    def count_messages(self, session_id: UUID) -> int:
        return int(
            self.db.scalar(
                select(func.count())
                .select_from(ChatMessage)
                .where(ChatMessage.session_id == session_id)
            )
            or 0
        )

    def check_capacity(self, session_id: UUID) -> None:
        if self.count_messages(session_id) + 2 > MAX_SESSION_MESSAGES:
            raise ChatHistoryLimitError()

    def history_for_prompt(
        self,
        session_id: UUID,
        limit: int = MAX_HISTORY_CONTEXT_MESSAGES,
    ) -> list[ChatHistoryMessage]:
        rows = self.db.scalars(
            select(ChatMessage)
            .where(ChatMessage.session_id == session_id)
            .order_by(ChatMessage.created_at.desc(), ChatMessage.id.desc())
            .limit(limit)
        ).all()
        history: list[ChatHistoryMessage] = []
        for row in reversed(rows):
            content = clean_text(row.content)[:MAX_MESSAGE_LENGTH]
            if content:
                history.append(ChatHistoryMessage(role=row.role, content=content))
        return history

    def persist_exchange(
        self,
        *,
        user_id: int,
        session_id: UUID | None,
        request: AssistantChatRequest,
        reply: AssistantReplyData,
    ) -> tuple[UUID, UUID, UUID]:
        """Persist the user/assistant pair once in a single transaction.

        Called only after the provider succeeds so failures never leave partial
        or duplicate conversation state behind.
        """
        now = utcnow()
        assistant_at = now + timedelta(microseconds=1)

        if session_id is not None:
            session = self.get_owned_session(
                user_id=user_id, session_id=session_id
            )
            self.check_capacity(session.id)
            session.updated_at = now
        else:
            title = clean_text(request.message)[:MAX_SESSION_TITLE_LENGTH] or None
            session = ChatSession(
                user_id=user_id,
                title=title,
                created_at=now,
                updated_at=now,
            )
            self.db.add(session)

        user_metadata: dict[str, object] = {"language": reply.language}
        if request.context is not None:
            user_metadata["has_context"] = True
        assistant_metadata: dict[str, object] = {
            "provider": reply.provider,
            "language": reply.language,
            "suggested_questions": list(reply.suggested_questions),
        }

        user_message = ChatMessage(
            session=session,
            role="user",
            content=request.message,
            message_metadata=user_metadata,
            created_at=now,
        )
        assistant_message = ChatMessage(
            session=session,
            role="assistant",
            content=reply.reply,
            message_metadata=assistant_metadata,
            created_at=assistant_at,
        )
        self.db.add(user_message)
        self.db.add(assistant_message)
        try:
            self.db.commit()
        except Exception:
            self.db.rollback()
            raise
        return session.id, user_message.id, assistant_message.id
