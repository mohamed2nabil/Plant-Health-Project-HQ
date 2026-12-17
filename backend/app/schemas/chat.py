"""Chat session/message request and response schemas."""

from __future__ import annotations

from datetime import datetime
from typing import Any, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.db.models.chat_message import ChatMessage
from app.db.models.chat_session import ChatSession
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc

MAX_SESSION_TITLE_LENGTH = 120
MAX_SESSION_MESSAGES = 200
MAX_HISTORY_CONTEXT_MESSAGES = 20
MAX_LIST_LIMIT = 100


class ChatSessionCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: str | None = Field(default=None, max_length=MAX_SESSION_TITLE_LENGTH)

    @field_validator("title", mode="after")
    @classmethod
    def _clean_title(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = clean_text(value)
        return cleaned or None


class ChatSessionData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    id: UUID
    user_id: int
    title: str | None = None
    created_at: datetime
    updated_at: datetime

    @field_validator("created_at", "updated_at", mode="after")
    @classmethod
    def _utc_timestamps(cls, value: datetime) -> datetime:
        return ensure_utc(value)

    @classmethod
    def from_model(cls, session: ChatSession) -> "ChatSessionData":
        return cls(
            id=session.id,
            user_id=session.user_id,
            title=session.title,
            created_at=session.created_at,
            updated_at=session.updated_at,
        )


class ChatSessionListData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    items: list[ChatSessionData]
    total: int
    limit: int
    offset: int


class ChatSessionDeleteData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    deleted: bool = True
    id: UUID


class ChatMessageData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    id: UUID
    session_id: UUID
    role: Literal["user", "assistant"]
    content: str
    metadata: dict[str, Any]
    created_at: datetime

    @field_validator("created_at", mode="after")
    @classmethod
    def _utc_created_at(cls, value: datetime) -> datetime:
        return ensure_utc(value)

    @classmethod
    def from_model(cls, message: ChatMessage) -> "ChatMessageData":
        return cls(
            id=message.id,
            session_id=message.session_id,
            role=message.role,
            content=message.content,
            metadata=message.message_metadata or {},
            created_at=message.created_at,
        )


class ChatMessageListData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    items: list[ChatMessageData]
    total: int
    limit: int
    offset: int
