"""Health-check logic.

The health check never calls the external AI provider (the assistant must
not make health endpoints depend on a third party). The only optional
dependency verified here is a *configured* backend database; this backend
needs no persistence by default, so the check reports ``not_configured``.
Only SQLite URLs are probed (stdlib ``sqlite3``); other schemes are
reported as ``skipped`` because no driver is configured for them — and are
never echoed back, since URLs may contain credentials.
"""

import sqlite3
from datetime import datetime, timezone
from pathlib import Path

from app.core.config import Settings
from app.schemas.health import HealthCheck, HealthResponse


class HealthService:
    def __init__(self, settings: Settings, provider_name: str) -> None:
        self._settings = settings
        self._provider_name = provider_name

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
        if url.startswith("sqlite"):
            return self._sqlite_check(url)
        return HealthCheck(
            status="skipped",
            detail="Database URL configured but no driver is configured for this backend.",
        )

    @staticmethod
    def _sqlite_check(url: str) -> HealthCheck:
        # Strip the SQLAlchemy-style scheme: sqlite:///:memory:, sqlite:///path
        remainder = url.split("://", 1)[1] if "://" in url else ""
        db_path = remainder.lstrip("/") if remainder != ":memory:" else remainder
        try:
            if db_path in (":memory:", ""):
                conn = sqlite3.connect(":memory:", timeout=2)
            else:
                target = Path(db_path)
                if not target.parent.exists():
                    return HealthCheck(status="unavailable", detail="Database is not reachable.")
                conn = sqlite3.connect(f"file:{target}?mode=rw", uri=True, timeout=2)
            try:
                conn.execute("SELECT 1")
            finally:
                conn.close()
        except sqlite3.Error:
            return HealthCheck(status="unavailable", detail="Database is not reachable.")
        return HealthCheck(status="ok")
