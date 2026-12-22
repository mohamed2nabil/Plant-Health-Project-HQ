"""Public farming-type lookup endpoint (``GET /api/v1/farming-types``)."""

from __future__ import annotations

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import get_db
from app.schemas.auth import FarmingTypeListData
from app.schemas.common import ApiResponse
from app.services.auth_service import AuthService

router = APIRouter(prefix="/farming-types", tags=["farming-types"])


@router.get(
    "",
    response_model=ApiResponse[FarmingTypeListData],
    summary="List active farming types",
)
def list_farming_types(db: Session = Depends(get_db)):
    """Return active farming types for registration and profile forms.

    Accessible publicly before registration without exposing user data.
    """
    return ApiResponse[FarmingTypeListData](
        data=AuthService.list_active_farming_types(db)
    )
