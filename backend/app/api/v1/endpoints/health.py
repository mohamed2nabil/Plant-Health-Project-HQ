"""Health monitoring endpoints (``/api/v1/health*``)."""

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Request
from fastapi.responses import JSONResponse

from app.api.v1.endpoints.dependencies import get_health_service
from app.schemas.health import HealthResponse, LiveResponse
from app.services.health_service import HealthService

router = APIRouter(tags=["health"])


@router.get("/health", response_model=HealthResponse, summary="Overall health")
def health(request: Request, service: HealthService = Depends(get_health_service)):
    """Overall status. Returns 200 even when degraded — see ``status``.

    The body reports each check; ``/health/ready`` is the probe that
    returns 503 when a required dependency is unavailable.
    """
    return JSONResponse(
        content=service.get_health().model_dump(mode="json", exclude_none=True)
    )


@router.get("/health/ready", response_model=HealthResponse, summary="Readiness probe")
def ready(request: Request, service: HealthService = Depends(get_health_service)):
    """200 only when required (configured) dependencies are available."""
    health = service.get_health()
    status_code = 200 if service.is_ready(health) else 503
    return JSONResponse(
        status_code=status_code,
        content=health.model_dump(mode="json", exclude_none=True),
    )


@router.get("/health/live", response_model=LiveResponse, summary="Liveness probe")
def live(request: Request):
    """Process liveness only — never depends on external services."""
    settings = request.app.state.settings
    return LiveResponse(
        service=settings.app_name,
        version=settings.app_version,
        timestamp=datetime.now(timezone.utc),
    )
