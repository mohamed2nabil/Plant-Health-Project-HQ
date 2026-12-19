"""Application configuration.

All settings are read from environment variables (optionally via a local
``.env`` file). Secrets (``AI_API_KEY``, ``JWT_SECRET_KEY``) must only ever
be set here on the backend — never in the Flutter app.
"""

from functools import lru_cache

from pydantic import SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

# Development-only fallback. Production refuses to start with this value.
DEV_JWT_SECRET = "dev-only-insecure-secret-change-me-before-production-2026"
INSECURE_JWT_SECRETS = {
    DEV_JWT_SECRET,
    "change-me-to-a-long-random-secret-at-least-32-chars",
}
ALLOWED_JWT_ALGORITHMS = {"HS256", "HS384", "HS512"}


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
        hide_input_in_errors=True,
    )

    # --- Application ---
    app_name: str = "Plant Health Backend"
    app_version: str = "1.0.0"
    environment: str = "development"
    debug: bool = False
    host: str = "0.0.0.0"
    port: int = 8000
    api_v1_prefix: str = "/api/v1"
    # Comma-separated list of allowed CORS origins. "*" is convenient for
    # local development; restrict it in production.
    cors_origins: str = "*"
    log_level: str = "INFO"

    # --- Database ---
    # SQLite is the local-development default; PostgreSQL can be configured via
    # DATABASE_URL=postgresql+psycopg://user:password@host:5432/plant_health.
    # Empty string normalizes to None (useful for health-only test setups).
    database_url: str | None = "sqlite:///./plant_health.db"

    # --- Authentication / JWT ---
    # NEVER use the built-in development fallback in production; provide
    # JWT_SECRET_KEY via environment/.env. It is never logged or returned.
    jwt_secret_key: SecretStr = SecretStr(DEV_JWT_SECRET)
    jwt_algorithm: str = "HS256"
    jwt_access_token_expire_minutes: int = 60
    jwt_issuer: str = "plant-health-backend"
    guest_session_expire_hours: int = 24

    # --- AI provider ---
    # "mock" (default, offline, for dev/tests) or "openai_compatible"
    # (any OpenAI-compatible chat-completions endpoint).
    ai_provider: str = "mock"
    ai_api_key: SecretStr | None = None
    ai_base_url: str = "https://api.openai.com/v1"
    ai_model: str = "gpt-4o-mini"
    ai_timeout_seconds: float = 30.0
    ai_max_tokens: int = 2000
    ai_temperature: float = 0.3

    # --- Protection ---
    rate_limit_requests: int = 30  # per IP, per window, protected endpoints
    rate_limit_window_seconds: int = 60
    max_request_bytes: int = 262_144  # 256 KiB hard cap on protected requests

    @field_validator("api_v1_prefix", mode="before")
    @classmethod
    def _normalize_prefix(cls, value: object) -> object:
        if isinstance(value, str):
            return "/" + value.strip().strip("/") if value.strip() else "/api/v1"
        return value

    @field_validator("ai_provider", mode="before")
    @classmethod
    def _normalize_provider(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip().lower() or "mock"
        return value

    @field_validator("ai_api_key", mode="before")
    @classmethod
    def _empty_key_is_none(cls, value: object) -> object:
        if isinstance(value, str) and not value.strip():
            return None
        return value

    @field_validator("database_url", mode="before")
    @classmethod
    def _empty_db_is_none(cls, value: object) -> object:
        if isinstance(value, str) and not value.strip():
            return None
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("jwt_secret_key", mode="before")
    @classmethod
    def _normalize_jwt_secret(cls, value: object) -> object:
        if value is None:
            return DEV_JWT_SECRET
        if isinstance(value, str):
            return value.strip() or DEV_JWT_SECRET
        return value

    @field_validator("jwt_algorithm", mode="before")
    @classmethod
    def _normalize_jwt_algorithm(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip().upper()
        return value

    @field_validator("jwt_issuer", mode="before")
    @classmethod
    def _normalize_issuer(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip() or "plant-health-backend"
        return value

    @model_validator(mode="after")
    def _validate_security_settings(self) -> "Settings":
        if self.jwt_algorithm not in ALLOWED_JWT_ALGORITHMS:
            raise ValueError(
                f"JWT_ALGORITHM must be one of {sorted(ALLOWED_JWT_ALGORITHMS)}."
            )
        if self.jwt_access_token_expire_minutes <= 0:
            raise ValueError("JWT_ACCESS_TOKEN_EXPIRE_MINUTES must be positive.")
        if self.guest_session_expire_hours <= 0:
            raise ValueError("GUEST_SESSION_EXPIRE_HOURS must be positive.")
        secret = self.jwt_secret_key.get_secret_value()
        if self.environment.strip().lower() in {"production", "prod"}:
            if secret in INSECURE_JWT_SECRETS or len(secret) < 32:
                raise ValueError(
                    "JWT_SECRET_KEY must be set to a strong secret (32+ chars) "
                    "when ENVIRONMENT=production."
                )
        return self

    @property
    def cors_origin_list(self) -> list[str]:
        origins = [o.strip() for o in self.cors_origins.split(",") if o.strip()]
        return origins or ["*"]

    @property
    def ai_api_key_value(self) -> str | None:
        if self.ai_api_key is None:
            return None
        value = self.ai_api_key.get_secret_value()
        return value or None

    @property
    def jwt_secret_value(self) -> str:
        return self.jwt_secret_key.get_secret_value()


@lru_cache
def get_settings() -> Settings:
    return Settings()
