"""FastAPI dependencies: access services stored on ``app.state``."""

from fastapi import Request

from app.services.assistant_service import AssistantService
from app.services.health_service import HealthService


def get_assistant_service(request: Request) -> AssistantService:
    return request.app.state.assistant_service


def get_health_service(request: Request) -> HealthService:
    return request.app.state.health_service
