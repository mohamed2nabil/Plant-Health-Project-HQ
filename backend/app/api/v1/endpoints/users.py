"""Registered-user profile endpoints (``/api/v1/users/*``)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import get_current_user, get_db
from app.db.models.user import User
from app.schemas.auth import UserData, UserUpdateRequest
from app.schemas.common import ApiResponse
from app.services.auth_service import AuthService

router = APIRouter(prefix="/users", tags=["users"])


@router.get(
    "/me",
    response_model=ApiResponse[UserData],
    summary="Get the current registered user's profile",
)
def get_my_profile(
    current_user: User = Depends(get_current_user),
):
    return ApiResponse[UserData](data=UserData.from_user(current_user))


@router.put(
    "/me",
    response_model=ApiResponse[UserData],
    summary="Update the current registered user's profile",
)
def update_my_profile(
    payload: UserUpdateRequest,
    request: Request,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = AuthService(db, request.app.state.settings)
    data = service.update_profile(current_user, payload)
    return ApiResponse[UserData](data=data)
