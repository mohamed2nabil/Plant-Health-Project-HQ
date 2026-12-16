"""Cloud scan-history endpoints (``/api/v1/scans*``).

Only registered users can access these routes, and every query is scoped to
the authenticated ``current_user.id``. Guests keep using local on-device
scan history and never gain access to any user's cloud records.
"""

from __future__ import annotations

from datetime import date, datetime, time, timezone

from fastapi import APIRouter, Depends, Query
from fastapi.exceptions import RequestValidationError
from sqlalchemy.orm import Session

from app.api.v1.endpoints.dependencies import get_current_user, get_db
from app.db.models.user import User
from app.schemas.common import ApiResponse
from app.schemas.scan import (
    ScanCreateRequest,
    ScanData,
    ScanDeleteData,
    ScanListData,
)
from app.services.scan_service import ScanService
from app.utils.time import ensure_utc

router = APIRouter(prefix="/scans", tags=["scans"])


def _parse_datetime_filter(
    value: str | None, field: str, *, end_of_day: bool = False
) -> datetime | None:
    if value is None or not value.strip():
        return None
    raw = value.strip()
    try:
        if len(raw) == 10:
            parsed_date = date.fromisoformat(raw)
            if end_of_day:
                dt = datetime.combine(
                    parsed_date, time(23, 59, 59, 999999), tzinfo=timezone.utc
                )
            else:
                dt = datetime.combine(
                    parsed_date, time(0, 0, 0), tzinfo=timezone.utc
                )
            return dt
        parsed = datetime.fromisoformat(raw.replace("Z", "+00:00"))
        return ensure_utc(parsed)
    except ValueError as exc:
        raise RequestValidationError(
            [
                {
                    "loc": ("query", field),
                    "msg": "Invalid ISO-8601 date/time value.",
                    "type": "value_error",
                }
            ]
        ) from exc


@router.post(
    "",
    status_code=201,
    response_model=ApiResponse[ScanData],
    summary="Save an on-device scan result to cloud history",
)
def create_scan(
    payload: ScanCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Store a prediction produced locally by the Flutter app.

    The backend never analyzes images or runs inference; it only persists the
    result fields sent by the client for the authenticated owner.
    """
    service = ScanService(db)
    data = service.create(current_user, payload)
    return ApiResponse[ScanData](data=data)


@router.get(
    "",
    response_model=ApiResponse[ScanListData],
    summary="List the current user's scan history",
)
def list_scans(
    crop: str | None = Query(
        default=None,
        max_length=80,
        description="Optional case-insensitive exact crop filter.",
    ),
    date_from: str | None = Query(
        default=None,
        description="Optional ISO-8601 date (YYYY-MM-DD) or datetime lower bound (UTC).",
    ),
    date_to: str | None = Query(
        default=None,
        description="Optional ISO-8601 date (YYYY-MM-DD) or datetime upper bound (UTC).",
    ),
    # Common query-param aliases kept hidden from OpenAPI for compatibility.
    from_date: str | None = Query(default=None, include_in_schema=False),
    to_date: str | None = Query(default=None, include_in_schema=False),
    start_date: str | None = Query(default=None, include_in_schema=False),
    end_date: str | None = Query(default=None, include_in_schema=False),
    exact_date: str | None = Query(
        default=None, alias="date", include_in_schema=False
    ),
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    raw_from = date_from or from_date or start_date
    raw_to = date_to or to_date or end_date
    if exact_date is not None and raw_from is None and raw_to is None:
        raw_from = exact_date
        raw_to = exact_date
    parsed_from = _parse_datetime_filter(raw_from, "date_from")
    parsed_to = _parse_datetime_filter(raw_to, "date_to", end_of_day=True)
    if parsed_from is not None and parsed_to is not None and parsed_from > parsed_to:
        raise RequestValidationError(
            [
                {
                    "loc": ("query", "date_from"),
                    "msg": "date_from must be earlier than or equal to date_to.",
                    "type": "value_error",
                }
            ]
        )
    service = ScanService(db)
    data = service.list_scans(
        user_id=current_user.id,
        crop=crop,
        date_from=parsed_from,
        date_to=parsed_to,
        limit=limit,
        offset=offset,
    )
    return ApiResponse[ScanListData](data=data)


@router.get(
    "/{scan_id}",
    response_model=ApiResponse[ScanData],
    summary="Get one of the current user's scan records",
)
def get_scan(
    scan_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ScanService(db)
    data = service.get(user_id=current_user.id, scan_id=scan_id)
    return ApiResponse[ScanData](data=data)


@router.delete(
    "/{scan_id}",
    response_model=ApiResponse[ScanDeleteData],
    summary="Delete one of the current user's scan records",
)
def delete_scan(
    scan_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    service = ScanService(db)
    service.delete(user_id=current_user.id, scan_id=scan_id)
    return ApiResponse[ScanDeleteData](
        data=ScanDeleteData(deleted=True, id=scan_id)
    )
