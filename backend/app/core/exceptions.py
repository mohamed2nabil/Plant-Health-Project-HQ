"""Centralized exception types.

Every error that reaches a client uses the envelope::

    {"success": false, "error": {"code": "...", "message": "..."}}

Messages defined here are client-safe: they never contain provider details,
secrets, stack traces, or internal server information.
"""

from __future__ import annotations


class AppError(Exception):
    """Base class for all expected, client-safe application errors."""

    code: str = "INTERNAL_ERROR"
    status_code: int = 500
    message: str = "An unexpected error occurred. Please try again later."
    headers: dict[str, str] | None = None

    def __init__(
        self,
        message: str | None = None,
        *,
        code: str | None = None,
        status_code: int | None = None,
        headers: dict[str, str] | None = None,
        details: object = None,
    ) -> None:
        if message is not None:
            self.message = message
        if code is not None:
            self.code = code
        if status_code is not None:
            self.status_code = status_code
        if headers is not None:
            self.headers = headers
        self.details = details
        super().__init__(self.message)


def error_body(code: str, message: str, details: object = None) -> dict:
    error: dict[str, object] = {"code": code, "message": message}
    if details is not None:
        error["details"] = details
    return {"success": False, "error": error}


# ---------------------------------------------------------------------------
# AI provider errors (mapped from external provider failures; the original
# provider error text is logged server-side only, never sent to clients).
# ---------------------------------------------------------------------------


class ProviderError(AppError):
    code = "AI_PROVIDER_UNAVAILABLE"
    status_code = 502
    message = "The assistant is temporarily unavailable. Please try again later."


class ProviderUnavailableError(ProviderError):
    code = "AI_PROVIDER_UNAVAILABLE"
    status_code = 502


class ProviderTimeoutError(ProviderError):
    code = "AI_PROVIDER_TIMEOUT"
    status_code = 504
    message = "The assistant took too long to respond. Please try again."


class ProviderRateLimitedError(ProviderError):
    code = "AI_PROVIDER_RATE_LIMITED"
    status_code = 429
    message = "The assistant is busy right now. Please try again in a moment."


class ProviderAuthError(ProviderError):
    code = "AI_PROVIDER_AUTH_FAILED"
    status_code = 502
    # Deliberately generic: never reveal credential problems to clients.
    message = "The assistant is temporarily unavailable. Please try again later."


class ProviderMalformedResponseError(ProviderError):
    code = "AI_PROVIDER_MALFORMED_RESPONSE"
    status_code = 502
    message = "The assistant returned an unexpected response. Please try again."


# ---------------------------------------------------------------------------
# Database / authentication / scan-history errors (client-safe messages).
# ---------------------------------------------------------------------------


class DatabaseNotConfiguredError(AppError):
    code = "DATABASE_NOT_CONFIGURED"
    status_code = 503
    message = "The database is not configured on this server."


class EmailAlreadyRegisteredError(AppError):
    code = "EMAIL_ALREADY_REGISTERED"
    status_code = 409
    message = "An account with this email already exists."


class InvalidCredentialsError(AppError):
    code = "INVALID_CREDENTIALS"
    status_code = 401
    message = "Invalid email or password."


class AuthenticationError(AppError):
    code = "NOT_AUTHENTICATED"
    status_code = 401
    message = "Authentication is required."
    headers = {"WWW-Authenticate": "Bearer"}


class InvalidTokenError(AuthenticationError):
    code = "INVALID_TOKEN"
    message = "The authentication token is invalid."


class TokenExpiredError(AuthenticationError):
    code = "TOKEN_EXPIRED"
    message = "The authentication token has expired."


class AccountDisabledError(AppError):
    code = "ACCOUNT_DISABLED"
    status_code = 403
    message = "This account is disabled."


class RegisteredAccountRequiredError(AppError):
    code = "REGISTERED_ACCOUNT_REQUIRED"
    status_code = 403
    message = "A registered account is required for this action."


class InvalidFarmingTypeError(AppError):
    code = "INVALID_FARMING_TYPE"
    status_code = 422
    message = "The selected farming type is not available."


class ScanNotFoundError(AppError):
    code = "SCAN_NOT_FOUND"
    status_code = 404
    message = "The requested scan record was not found."


class ScanConflictError(AppError):
    code = "SCAN_CONFLICT"
    status_code = 409
    message = "A scan with this client_scan_id already exists with different data."


class ChatSessionNotFoundError(AppError):
    code = "CHAT_SESSION_NOT_FOUND"
    status_code = 404
    message = "The requested chat session was not found."


class ChatHistoryLimitError(AppError):
    code = "CHAT_HISTORY_LIMIT_REACHED"
    status_code = 409
    message = "This chat session has reached its message limit. Start a new session to continue."
