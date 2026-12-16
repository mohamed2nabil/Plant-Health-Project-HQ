"""OpenAI-compatible chat-completions provider.

Works with any endpoint that implements ``POST /chat/completions``
(OpenAI, OpenRouter, Groq, a local Ollama ``/v1`` server, …). Everything is
configured through environment variables; the API key lives only on the
backend. Provider failures are translated into typed, client-safe errors —
response bodies and credentials are never propagated to callers.
"""

import logging
from collections.abc import Sequence

import httpx

from app.core.exceptions import (
    ProviderAuthError,
    ProviderMalformedResponseError,
    ProviderRateLimitedError,
    ProviderTimeoutError,
    ProviderUnavailableError,
)
from app.services.ai_provider.base import AIProvider, ChatMessage

logger = logging.getLogger("app.ai_provider")


class OpenAICompatibleProvider(AIProvider):
    provider_name = "openai_compatible"

    def __init__(
        self,
        *,
        api_key: str,
        base_url: str,
        model: str,
        timeout_seconds: float = 30.0,
        max_tokens: int = 2000,
        temperature: float = 0.3,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._api_key = api_key
        self._base_url = base_url.rstrip("/")
        self._model = model
        self._timeout_seconds = timeout_seconds
        self._max_tokens = max_tokens
        self._temperature = temperature
        self._transport = transport

    async def complete(self, messages: Sequence[ChatMessage]) -> str:
        payload = {
            "model": self._model,
            "messages": [
                {"role": message.role, "content": message.content}
                for message in messages
            ],
            "max_tokens": self._max_tokens,
            "temperature": self._temperature,
        }
        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Content-Type": "application/json",
        }
        try:
            async with httpx.AsyncClient(
                base_url=self._base_url,
                timeout=httpx.Timeout(self._timeout_seconds),
                transport=self._transport,
                headers=headers,
            ) as client:
                response = await client.post("/chat/completions", json=payload)
        except httpx.TimeoutException:
            logger.warning("AI provider request timed out (model=%s)", self._model)
            raise ProviderTimeoutError() from None
        except httpx.HTTPError:
            logger.warning("AI provider connection/request failed (model=%s)", self._model)
            raise ProviderUnavailableError() from None

        if response.status_code in (401, 403):
            logger.warning("AI provider rejected credentials (status=%s)", response.status_code)
            raise ProviderAuthError()
        if response.status_code == 429:
            logger.warning("AI provider rate limit hit (status=429)")
            raise ProviderRateLimitedError()
        if response.status_code == 408:
            raise ProviderTimeoutError()
        if response.status_code >= 400:
            logger.warning("AI provider returned error status=%s", response.status_code)
            raise ProviderUnavailableError()

        try:
            data = response.json()
        except ValueError:
            logger.warning("AI provider returned invalid JSON")
            raise ProviderMalformedResponseError() from None

        content = None
        choice = None
        message = None

        if isinstance(data, dict):
            choices = data.get("choices")

            if isinstance(choices, list) and choices:
                choice = choices[0]

                if isinstance(choice, dict):
                    message = choice.get("message")

                    if isinstance(message, dict):
                        raw_content = message.get("content")

                        if isinstance(raw_content, str):
                            content = raw_content

                        elif isinstance(raw_content, list):
                            text_parts = [
                                item.get("text")
                                for item in raw_content
                                if isinstance(item, dict)
                                and isinstance(item.get("text"), str)
                            ]
                            content = "\n".join(text_parts)

        if not isinstance(content, str) or not content.strip():
            logger.warning(
                "AI provider returned malformed response "
                "(status=%s, model=%s, usage=%s, finish_reason=%s, "
                "content_type=%s, reasoning_type=%s, reasoning_length=%s)",
                response.status_code,
                data.get("model") if isinstance(data, dict) else "missing",
                data.get("usage") if isinstance(data, dict) else "missing",
                choice.get("finish_reason") if isinstance(choice, dict) else "missing",
                str(type(message.get("content"))) if isinstance(message, dict) else "missing",
                str(type(message.get("reasoning"))) if isinstance(message, dict) else "missing",
                len(message.get("reasoning"))
                if isinstance(message, dict) and isinstance(message.get("reasoning"), str)
                else 0,
            )
            raise ProviderMalformedResponseError() from None

        if not isinstance(content, str) or not content.strip():
            raise ProviderMalformedResponseError()
        return content.strip()
