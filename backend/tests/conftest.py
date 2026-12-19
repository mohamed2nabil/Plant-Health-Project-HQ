"""Shared test fixtures.

Tests always inject settings/provider explicitly, so they never require
real credentials, a ``.env`` file, or internet access. Health and
not-configured tests use ``database_url=None``; database-backed tests use
an isolated temporary SQLite file. Online assistant chat requires a
registered user JWT in a configured database.
"""

import pytest
from fastapi.testclient import TestClient

from app.core.config import Settings
from app.db.base import Base
from app.db.seed import seed_default_farming_types
from app.main import create_app
from app.services.ai_provider.base import AIProvider
from app.services.ai_provider.mock_provider import MockProvider

TEST_JWT_SECRET = "test-only-jwt-secret-key-for-plant-health-pytest-2026"


def make_settings(**overrides) -> Settings:
    defaults = {
        "ai_provider": "mock",
        "ai_api_key": None,
        "database_url": None,
        "jwt_secret_key": TEST_JWT_SECRET,
        "rate_limit_requests": 30,
        "rate_limit_window_seconds": 60,
        "max_request_bytes": 262_144,
    }
    defaults.update(overrides)
    return Settings(_env_file=None, **defaults)


def make_client(provider: AIProvider | None = None, **setting_overrides) -> TestClient:
    app = create_app(
        settings=make_settings(**setting_overrides),
        provider=provider or MockProvider(),
    )
    return TestClient(app)


def make_db_client(tmp_path, provider: AIProvider | None = None, **setting_overrides) -> TestClient:
    """Build a client backed by a fresh temporary SQLite database."""
    db_path = tmp_path / "plant_health_test.db"
    setting_overrides.setdefault(
        "database_url", f"sqlite:///{db_path.as_posix()}"
    )
    app = create_app(
        settings=make_settings(**setting_overrides),
        provider=provider or MockProvider(),
    )
    Base.metadata.create_all(app.state.db_engine)
    with app.state.db_session_factory() as db:
        seed_default_farming_types(db)
    return TestClient(app)


def make_authed_db_client(
    tmp_path, provider: AIProvider | None = None, **setting_overrides
) -> TestClient:
    """Fresh SQLite client with a registered user's bearer token applied."""
    client = make_db_client(
        tmp_path, provider=provider, **setting_overrides
    )
    data = register_and_get_token(client)
    client.headers.update(bearer(data["access_token"]))
    return client


@pytest.fixture
def client():
    with make_client() as test_client:
        yield test_client


@pytest.fixture
def db_client(tmp_path):
    with make_db_client(tmp_path) as test_client:
        yield test_client


CHAT_URL = "/api/v1/assistant/chat"
HEALTH_URL = "/api/v1/health"


# --- Helpers for auth/scan tests ------------------------------------------

DEFAULT_PASSWORD = "StrongPass123!"


def register_payload(**overrides) -> dict:
    payload = {
        "full_name": "Test Farmer",
        "email": "farmer@example.com",
        "farming_type": "mixed_crops",
        "password": DEFAULT_PASSWORD,
        "confirm_password": DEFAULT_PASSWORD,
    }
    payload.update(overrides)
    return payload


def register_and_get_token(client, **overrides) -> dict:
    response = client.post("/api/v1/auth/register", json=register_payload(**overrides))
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["success"] is True
    return body["data"]


def bearer(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}
