"""Pure-ASGI protection middleware for selected POST endpoints.

Two cheap, dependency-free protections applied only to configured paths
(the assistant endpoint and auth POST endpoints):

1. **Request-size limit** — rejects bodies larger than ``max_request_bytes``
   (based on ``Content-Length``) with ``413 REQUEST_TOO_LARGE`` before any
   body parsing happens.
2. **Per-IP, per-path fixed-window rate limiting** — more than
   ``rate_limit_requests`` requests within ``rate_limit_window_seconds``
   gets ``429 RATE_LIMITED`` with a ``Retry-After`` header.

Note: the rate-limit counters live in process memory, which is correct for
a single-instance deployment. If the backend is ever scaled horizontally,
replace this class with a shared store (e.g. Redis) — the constructor
signature is the only contract routes depend on indirectly.
"""

import json
import math
import time

from app.core.exceptions import error_body


class RequestProtectionMiddleware:
    def __init__(
        self,
        app,
        *,
        protected_path: str | None = None,
        protected_paths: tuple[str, ...] | list[str] | None = None,
        rate_limit_requests: int,
        rate_limit_window_seconds: int,
        max_request_bytes: int,
    ) -> None:
        self.app = app
        paths: list[str] = []
        if protected_path:
            paths.append(protected_path)
        if protected_paths:
            paths.extend(protected_paths)
        self.protected_paths = frozenset(paths)
        self.rate_limit_requests = rate_limit_requests
        self.rate_limit_window_seconds = rate_limit_window_seconds
        self.max_request_bytes = max_request_bytes
        # (path, client_ip) -> (window_start_monotonic, request_count)
        self._clients: dict[tuple[str, str], tuple[float, int]] = {}

    async def __call__(self, scope, receive, send) -> None:
        if (
            scope.get("type") != "http"
            or scope.get("method") != "POST"
            or scope.get("path") not in self.protected_paths
        ):
            await self.app(scope, receive, send)
            return

        # --- request-size limit -------------------------------------------
        content_length = self._content_length(scope)
        if content_length is not None and content_length > self.max_request_bytes:
            await self._send_error(
                send,
                status_code=413,
                code="REQUEST_TOO_LARGE",
                message="The request is too large.",
            )
            return

        # --- per-IP, per-path fixed-window rate limit ----------------------
        if self.rate_limit_requests > 0:
            retry_after = self._check_rate_limit(scope)
            if retry_after is not None:
                await self._send_error(
                    send,
                    status_code=429,
                    code="RATE_LIMITED",
                    message="Too many requests. Please slow down and try again shortly.",
                    extra_headers=[(b"retry-after", str(retry_after).encode())],
                )
                return

        await self.app(scope, receive, send)

    # -- internals ----------------------------------------------------------

    @staticmethod
    def _content_length(scope) -> int | None:
        for name, value in scope.get("headers", []):
            if name == b"content-length":
                try:
                    return int(value)
                except ValueError:
                    return None
        return None

    def _check_rate_limit(self, scope) -> int | None:
        """Return seconds to retry after if limited, else None (and count)."""
        client = scope.get("client")
        ip = client[0] if client else "unknown"
        path = scope.get("path", "")
        key = (path, ip)
        now = time.monotonic()
        window_start, count = self._clients.get(key, (now, 0))
        if now - window_start >= self.rate_limit_window_seconds:
            window_start, count = now, 0
        if count >= self.rate_limit_requests:
            return max(1, math.ceil(self.rate_limit_window_seconds - (now - window_start)))
        self._clients[key] = (window_start, count + 1)
        return None

    @staticmethod
    async def _send_error(send, *, status_code: int, code: str, message: str, extra_headers=None) -> None:
        body = json.dumps(error_body(code, message)).encode("utf-8")
        headers = [
            (b"content-type", b"application/json"),
            (b"content-length", str(len(body)).encode()),
        ]
        if extra_headers:
            headers.extend(extra_headers)
        await send(
            {
                "type": "http.response.start",
                "status": status_code,
                "headers": headers,
            }
        )
        await send({"type": "http.response.body", "body": body})
