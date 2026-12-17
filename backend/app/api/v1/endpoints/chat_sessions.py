"""Persistent chat session endpoints (``/api/v1/assistant/sessions*``).

Only registered users can access these routes, and every query is scoped to
the authenticated ``current_user.id``. Guest tokens receive
``REGISTERED_ACCOUNT_REQUIRED`` (403).
"""

from __future__ import annotations

from uuid import UUID

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import get_current_user, get_db
from app.db.models.user import User
from app.schemas.chat import (
    MAX_LIST_LIMIT,
    ChatMessageListData,
    ChatSessionCreateRequest,
    ChatSessionData,
    ChatSessionDeleteData,
    ChatSessionListData,
)
from app.schemas.common import ApiResponse
from app.services.chat_service import ChatService

router = APIRouter(prefix="/assistant", tags=["assistant"])


@router.post(
    "/sessions",
    status_code=201,
    response_model=ApiResponse[ChatSessionData],
    summary="Create a chat session for the authenticated user",
)
def create_chat_session(
    payload: ChatSessionCreateRequest | None = None,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ChatService(db)
    data = service.create_session(
        user_id=current_user.id,
        payload=payload or ChatSessionCreateRequest(),
    )
    return ApiResponse[ChatSessionData](data=data)


@router.get(
    "/sessions",
    response_model=ApiResponse[ChatSessionListData],
    summary="List the authenticated user's chat sessions",
)
def list_chat_sessions(
    limit: int = Query(default=20, ge=1, le=MAX_LIST_LIMIT),
    offset: int = Query(default=0, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ChatService(db)
    data = service.list_sessions(
        user_id=current_user.id, limit=limit, offset=offset
    )
    return ApiResponse[ChatSessionListData](data=data)


@router.get(
    "/sessions/{session_id}",
    response_model=ApiResponse[ChatSessionData],
    summary="Get one of the authenticated user's chat sessions",
)
def get_chat_session(
    session_id: UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ChatService(db)
    data = service.get_session(user_id=current_user.id, session_id=session_id)
    return ApiResponse[ChatSessionData](data=data)


@router.get(
    "/sessions/{session_id}/messages",
    response_model=ApiResponse[ChatMessageListData],
    summary="Get message history for an owned chat session (oldest first)",
)
def list_chat_messages(
    session_id: UUID,
    limit: int = Query(default=50, ge=1, le=MAX_LIST_LIMIT),
    offset: int = Query(default=0, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ChatService(db)
    data = service.list_messages(
        user_id=current_user.id,
        session_id=session_id,
        limit=limit,
        offset=offset,
    )
    return ApiResponse[ChatMessageListData](data=data)


@router.delete(
    "/sessions/{session_id}",
    response_model=ApiResponse[ChatSessionDeleteData],
    summary="Delete an owned chat session and all its messages",
)
def delete_chat_session(
    session_id: UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ChatService(db)
    data = service.delete_session(user_id=current_user.id, session_id=session_id)
    return ApiResponse[ChatSessionDeleteData](data=data)
