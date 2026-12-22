"""AI assistant endpoint (``POST /api/v1/assistant/chat``).

Online chat requires a registered user JWT and persists each successful
exchange to an owned chat session. Guests are rejected and keep their
on-device-only behavior.
"""

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import (
    get_assistant_service,
    get_current_user,
    get_db,
)
from app.db.models.user import User
from app.schemas.assistant import AssistantChatRequest, AssistantChatResponse
from app.services.assistant_service import AssistantService
from app.services.chat_service import ChatService

router = APIRouter(prefix="/assistant", tags=["assistant"])


@router.post(
    "/chat",
    response_model=AssistantChatResponse,
    summary="Chat with the plant-disease assistant",
)
async def chat(
    payload: AssistantChatRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    service: AssistantService = Depends(get_assistant_service),
):
    """Ask about plant diseases, symptoms, prevention, treatment, or a
    detection result. Works with or without detection context and answers
    in English, Arabic, Bangla, or Urdu.

    Requires a registered user access token. The exchange is persisted to
    the supplied owned ``session_id`` or a newly created session only after
    the provider returns a successful reply.
    """
    chat_service = ChatService(db)
    effective_payload = payload
    if payload.session_id is not None:
        session = chat_service.get_owned_session(
            user_id=current_user.id, session_id=payload.session_id
        )
        chat_service.check_capacity(session.id)
        effective_payload = payload.model_copy(
            update={
                "conversation_history": chat_service.history_for_prompt(session.id)
            }
        )

    data = await service.chat(effective_payload)
    session_id, user_message_id, assistant_message_id = chat_service.persist_exchange(
        user_id=current_user.id,
        session_id=payload.session_id,
        request=payload,
        reply=data,
    )
    data = data.model_copy(
        update={
            "session_id": session_id,
            "user_message_id": user_message_id,
            "assistant_message_id": assistant_message_id,
        }
    )
    return AssistantChatResponse(success=True, data=data)
