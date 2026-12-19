"""FastAPI dependencies: services, DB session, and auth principals."""

from __future__ import annotations

from collections.abc import Generator

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.exceptions import (
    AuthenticationError,
    DatabaseNotConfiguredError,
    RegisteredAccountRequiredError,
)
from app.db.models.user import User
from app.services.assistant_service import AssistantService
from app.services.auth_service import AuthService, Principal
from app.services.health_service import HealthService

_bearer_scheme = HTTPBearer(
    auto_error=False,
    scheme_name="BearerAuth",
    description="JWT access token returned by /auth/register, /auth/login or /auth/guest.",
)


def get_assistant_service(request: Request) -> AssistantService:
    return request.app.state.assistant_service


def get_health_service(request: Request) -> HealthService:
    return request.app.state.health_service


def get_db(request: Request) -> Generator[Session, None, None]:
    """Yield a request-scoped SQLAlchemy session and always close it."""
    factory = getattr(request.app.state, "db_session_factory", None)
    if factory is None:
        raise DatabaseNotConfiguredError()
    db: Session = factory()
    try:
        yield db
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


def get_current_principal(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> Principal:
    if (
        credentials is None
        or (credentials.scheme or "").lower() != "bearer"
        or not credentials.credentials
    ):
        raise AuthenticationError()
    service = AuthService(db, request.app.state.settings)
    return service.authenticate_token(credentials.credentials)


def get_current_user(
    principal: Principal = Depends(get_current_principal),
) -> User:
    if not principal.is_user or principal.user is None:
        raise RegisteredAccountRequiredError()
    return principal.user
