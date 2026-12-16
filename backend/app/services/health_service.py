"""Health-check logic.

The health check never calls the external AI provider (the assistant must
not make health endpoints depend on a third party). When a backend database
is configured, readiness probes it with a lightweight ``SELECT 1`` through
SQLAlchemy; connection URLs/credentials are never echoed back. With
``DATABASE_URL`` explicitly unset the check reports ``not_configured`` (the
backend still serves health/assistant routes; account/scan routes return a
safe 503).
"""

from __future__ import annotations

from datetime import datetime, timezone

from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine
from sqlalchemy.exc import SQLAlchemyError

from app.core.config import Settings
from app.schemas.health import HealthCheck, HealthResponse


class HealthService:
    def __init__(
        self,
        settings: Settings,
        provider_name: str,
        *,
        db_engine: Engine | None = None,
    ) -> None:
        self._settings = settings
        self._provider_name = provider_name
        self._db_engine = db_engine

    def get_health(self) -> HealthResponse:
        checks = {
            "api": HealthCheck(status="ok"),
            "database": self._database_check(),
            # Informational only: reports which provider is configured,
            # never whether the external provider is reachable.
            "ai_provider": HealthCheck(
                status="ok", detail=f"provider={self._provider_name}"
            ),
        }
        required_ok = checks["database"].status != "unavailable"
        return HealthResponse(
            status="ok" if required_ok else "degraded",
            service=self._settings.app_name,
            version=self._settings.app_version,
            timestamp=datetime.now(timezone.utc),
            checks=checks,
        )

    def is_ready(self, health: HealthResponse | None = None) -> bool:
        health = health or self.get_health()
        return health.checks["database"].status != "unavailable"

    def _database_check(self) -> HealthCheck:
        url = self._settings.database_url
        if not url:
            return HealthCheck(
                status="not_configured",
                detail="No backend database configured (scan history stays on-device).",
            )

        engine = self._db_engine
        ephemeral = False
        try:
            if engine is None:
                # Defensive fallback for direct HealthService construction in
                # tests/tools; avoids leaking the URL in any response.
                engine = create_engine(url)
                ephemeral = True
            with engine.connect() as connection:
                connection.execute(text("SELECT 1"))
            return HealthCheck(status="ok")
        except (SQLAlchemyError, OSError):
            return HealthCheck(
                status="unavailable", detail="Database is not reachable."
            )
        except Exception:
            return HealthCheck(
                status="unavailable", detail="Database is not reachable."
            )
        finally:
            if ephemeral and engine is not None:
                engine.dispose()
