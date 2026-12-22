"""Authentication endpoints (``/api/v1/auth/*``)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import (
    get_current_principal,
    get_db,
)
from app.schemas.auth import (
    AuthTokenData,
    GuestMeData,
    GuestTokenData,
    LoginRequest,
    RegisterRequest,
    UserData,
)
from app.schemas.common import ApiResponse
from app.services.auth_service import AuthService, Principal

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post(
    "/register",
    status_code=201,
    response_model=ApiResponse[AuthTokenData],
    summary="Register a new user account",
)
def register(
    payload: RegisterRequest,
    request: Request,
    db: Session = Depends(get_db),
):
    service = AuthService(db, request.app.state.settings)
    data = service.register(payload)
    return ApiResponse[AuthTokenData](data=data)


@router.post(
    "/login",
    response_model=ApiResponse[AuthTokenData],
    summary="Log in with email and password",
)
def login(
    payload: LoginRequest,
    request: Request,
    db: Session = Depends(get_db),
):
    service = AuthService(db, request.app.state.settings)
    data = service.login(payload)
    return ApiResponse[AuthTokenData](data=data)


@router.get(
    "/me",
    response_model=ApiResponse[UserData | GuestMeData],
    summary="Current authenticated principal (registered user or guest)",
)
def me(
    request: Request,
    principal: Principal = Depends(get_current_principal),
    db: Session = Depends(get_db),
):
    if principal.is_user and principal.user is not None:
        return ApiResponse[UserData | GuestMeData](
            data=UserData.from_user(principal.user)
        )
    # Guest principal is guaranteed by authenticate_token, but keep the
    # branch defensive.
    assert principal.guest is not None
    service = AuthService(db, request.app.state.settings)
    return ApiResponse[UserData | GuestMeData](
        data=service.guest_profile(principal.guest)
    )


@router.post(
    "/guest",
    status_code=201,
    response_model=ApiResponse[GuestTokenData],
    summary="Create a temporary guest session/token",
)
def guest(
    request: Request,
    db: Session = Depends(get_db),
):
    """Continue without registration.

    Guest tokens are separate from registered users: they cannot access
    profile management, cloud scan history, or any user's records. On-device
    scanning and local history remain available offline without a token.
    """
    service = AuthService(db, request.app.state.settings)
    data = service.create_guest()
    return ApiResponse[GuestTokenData](data=data)
