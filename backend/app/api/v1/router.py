"""API v1 router assembly."""

from fastapi import APIRouter

from app.api.v1.endpoints import (
    assistant,
    auth,
    chat_sessions,
    farming_types,
    health,
    scans,
    users,
)

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(assistant.router)
api_router.include_router(chat_sessions.router)
api_router.include_router(auth.router)
api_router.include_router(farming_types.router)
api_router.include_router(users.router)
api_router.include_router(scans.router)
