# Plant Health — Backend

FastAPI backend that adds **online services only** to the Flutter plant-disease app:
health monitoring and a context-aware AI assistant. The existing on-device
TensorFlow Lite detection (EfficientNetB0, 67 classes) and the app's local SQLite scan
history are **unchanged and fully offline** — nothing in this backend replaces them.

- Flutter reference: https://github.com/hit1363/multi_crop_disease_detector_app
- Model-training reference: https://github.com/hit1363/An-Efficient-Multi-Crop-Leaf-Disease-Detection-System
- Flutter integration contract: [`docs/FLUTTER_INTEGRATION.md`](docs/FLUTTER_INTEGRATION.md)
- Inspection & planning report: [`docs/INSPECTION_REPORT.md`](docs/INSPECTION_REPORT.md)
- Figma screenshots (15/15 visually inspected): [`docs/FIGMA_INSPECTION_CHECKLIST.md`](docs/FIGMA_INSPECTION_CHECKLIST.md)
- Figma-vs-backend gap analysis: [`docs/FIGMA_COMPARISON_REPORT.md`](docs/FIGMA_COMPARISON_REPORT.md)

## Project structure

```
backend/
├── app/
│   ├── main.py                  # app factory, lifespan, CORS, exception handlers
│   ├── core/                    # config, logging, exceptions, protection middleware
│   ├── api/v1/                  # versioned routes: health, assistant
│   ├── schemas/                 # Pydantic request/response models
│   ├── services/
│   │   ├── assistant_service.py # prompt building + provider call
│   │   ├── health_service.py    # dependency checks (never calls the AI provider)
│   │   └── ai_provider/         # base interface, mock, OpenAI-compatible, factory
│   └── utils/                   # language detection, input sanitization
├── tests/                       # pytest suite (mocked providers, no network)
├── docs/                        # Flutter integration guide + inspection report
├── .env.example
├── requirements.txt             # runtime dependencies
├── requirements-dev.txt         # + pytest
└── README.md
```

## Quick start (local development)

Requires Python 3.10+.

```bash
cd backend
python -m venv .venv

# Windows
.\.venv\Scripts\activate
# macOS/Linux
# source .venv/bin/activate

pip install -r requirements-dev.txt
copy .env.example .env        # Windows  (macOS/Linux: cp .env.example .env)
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Then open:

- Swagger UI: http://127.0.0.1:8000/docs
- OpenAPI JSON: http://127.0.0.1:8000/openapi.json
- Health: http://127.0.0.1:8000/api/v1/health/live

No configuration is required to run: with the default `AI_PROVIDER=mock` the assistant
answers locally and deterministically, with no API key and no internet access.

## Run the tests

```bash
python -m pytest
```

The suite uses FastAPI's `TestClient` and mocked providers — it needs no real
credentials and no network access.

## API reference

All endpoints are versioned under `/api/v1`. Interactive documentation is available at
`/docs`; everything below is also described in the Flutter integration guide.

### GET /api/v1/health/live — liveness

Process-only probe; never depends on external services.

```json
{"status": "ok", "service": "Plant Health Backend",
 "version": "1.0.0", "timestamp": "2026-12-08T09:47:15.279728Z"}
```

### GET /api/v1/health — overall health

HTTP 200 even when a configured dependency is down; check `status`
(`ok` / `degraded`) and the per-check `checks` object.

```json
{
  "status": "ok",
  "service": "Plant Health Backend",
  "version": "1.0.0",
  "timestamp": "2026-12-08T09:47:15.325736Z",
  "checks": {
    "api": {"status": "ok"},
    "database": {"status": "not_configured",
                 "detail": "No backend database configured (scan history stays on-device)."},
    "ai_provider": {"status": "ok", "detail": "provider=mock"}
  }
}
```

### GET /api/v1/health/ready — readiness

Same body as `/health`, but returns **503** when a required configured dependency
(e.g. a configured SQLite database file) is unavailable. The AI provider's availability
never affects readiness.

### POST /api/v1/assistant/chat — AI assistant

```jsonc
// Request
{
  "message": "How can I treat early blight in tomatoes?",
  "language": "en",                    // optional: en | ar | bn | ur (auto-detected if omitted)
  "context": {                         // optional; mirrors the app's ScanRecord/Prediction
    "crop": "Tomato",
    "disease": "Early Blight",
    "disease_id": "tomato_early_blight",
    "confidence": 0.84,                // 0.0–1.0 ("Model Match Score")
    "top_predictions": [               // optional Top-3 from the Preliminary Result screen
      { "disease": "Early Blight", "confidence": 0.84 },
      { "disease": "Septoria Leaf Spot", "confidence": 0.11 },
      { "disease": "Target Spot", "confidence": 0.03 }
    ]
  },
  "conversation_history": []           // optional, max 20 turns of {role: user|assistant, content}
}
```

```jsonc
// Response (200)
{
  "success": true,
  "data": {
    "reply": "Based on the preliminary on-device visual match (confidence 84%), your Tomato may be affected by \"Early Blight\"....",
    "language": "en",
    "provider": "mock",
    "suggested_questions": [
      "What causes it?",
      "How can I prevent it?",
      "What symptoms should I look for?"
    ]
  }
}
```

Limits: message and each history turn ≤ 2000 characters; history ≤ 20 turns;
request body ≤ 256 KiB (configurable). Unknown JSON fields are rejected.

## AI provider configuration

Providers are selected by environment variable only — no code changes, and routes never
know which provider is active. **API keys exist only on this backend; the Flutter app
must never contain a provider key.**

| Variable | Default | Meaning |
|---|---|---|
| `AI_PROVIDER` | `mock` | `mock` or `openai_compatible` |
| `AI_API_KEY` | *(unset)* | Secret key for the provider (server-side only) |
| `AI_BASE_URL` | `https://api.openai.com/v1` | API base URL |
| `AI_MODEL` | `gpt-4o-mini` | Model name |
| `AI_TIMEOUT_SECONDS` | `30` | Per-request provider timeout |
| `AI_MAX_TOKENS` | `800` | Max reply tokens |
| `AI_TEMPERATURE` | `0.3` | Sampling temperature |

**Mock provider (default):** deterministic and context-aware; answers in English,
Arabic, Bangla, or Urdu using the detection context; needs no key/network. Ideal for
local development and tests.

**OpenAI-compatible provider:** point `AI_BASE_URL`/`AI_MODEL`/`AI_API_KEY` at any
chat-completions endpoint — OpenAI, OpenRouter, Groq, a local Ollama server
(`http://localhost:11434/v1`), etc. If `AI_PROVIDER=openai_compatible` but no key is
set, the backend logs a warning and falls back to the mock provider.

Example (`.env`):

```ini
AI_PROVIDER=openai_compatible
AI_API_KEY=sk-your-real-key-here
AI_BASE_URL=https://api.openai.com/v1
AI_MODEL=gpt-4o-mini
```

Provider failures are mapped to client-safe errors (see below); provider response
bodies and credentials are never forwarded to the client.

## Configuration reference

All settings come from the environment / `.env` (see `.env.example` for the annotated
list): `APP_NAME`, `APP_VERSION`, `ENVIRONMENT`, `HOST`, `PORT`, `CORS_ORIGINS`
(comma-separated; `"*"` for local dev — restrict in production), `LOG_LEVEL`,
`DATABASE_URL` (optional; health-check only), the `AI_*` provider settings above, and
the protection settings `RATE_LIMIT_REQUESTS` (default 30),
`RATE_LIMIT_WINDOW_SECONDS` (default 60), `MAX_REQUEST_BYTES` (default 262144).

## Errors

Every error uses one envelope:

```json
{"success": false, "error": {"code": "AI_PROVIDER_TIMEOUT",
                              "message": "The assistant took too long to respond. Please try again."}}
```

| HTTP | Code | Meaning |
|---|---|---|
| 413 | `REQUEST_TOO_LARGE` | Body exceeds `MAX_REQUEST_BYTES` |
| 422 | `VALIDATION_ERROR` | Invalid/missing fields (`error.details[]` lists `loc`/`msg`/`type` only) |
| 429 | `RATE_LIMITED` | Per-IP assistant rate limit exceeded (see `Retry-After` header) |
| 429 | `AI_PROVIDER_RATE_LIMITED` | Upstream provider rate-limited the request |
| 502 | `AI_PROVIDER_UNAVAILABLE` | Provider unreachable/down |
| 502 | `AI_PROVIDER_AUTH_FAILED` | Provider rejected credentials (details kept server-side) |
| 502 | `AI_PROVIDER_MALFORMED_RESPONSE` | Provider returned an unusable response |
| 504 | `AI_PROVIDER_TIMEOUT` | Provider exceeded `AI_TIMEOUT_SECONDS` |
| 404 / 405 | `NOT_FOUND` / `METHOD_NOT_ALLOWED` | Routing errors |
| 500 | `INTERNAL_ERROR` | Unexpected server error (generic message only) |

Clients should treat any assistant failure as "assistant unavailable" and fall back to
the app's built-in offline disease/treatment content — detection is never affected.

## Security notes

- All input is validated with Pydantic (strict schemas, length caps, unknown-field
  rejection) and sanitized (control characters stripped).
- Per-IP rate limiting and a hard request-size cap protect the assistant endpoint.
- No authentication is implemented (the existing project requires none); the API is
  structured so an auth dependency can be added to the assistant router later without
  changing routes or schemas.
- Secrets come only from environment variables and are never logged or returned.
- CORS defaults allow any origin for local development (`CORS_ORIGINS=*`); set explicit
  origins in production.

## Limitations

- The rate limiter is in-memory per process (correct for a single instance; swap the
  middleware's store for Redis if ever scaled horizontally).
- No persistence: the backend stores nothing. The app's scan history remains in its
  on-device SQLite database.
- With the mock provider, answers are template-based guidance, not a generative model.
- The online Figma URL is JavaScript-only and could not be read programmatically;
  the 15 exported screenshots in `docs/figma-reference/` were later provided and
  visually inspected 15/15 (see `docs/FIGMA_INSPECTION_CHECKLIST.md`).

## Flutter integration

See [`docs/FLUTTER_INTEGRATION.md`](docs/FLUTTER_INTEGRATION.md) for base URLs per
environment, request/response examples in English and Arabic, timeout guidance,
error handling, and a suggested (not applied) Dart client. For the complete handoff
(exact verified schemas, full EN/AR examples, Postman collection), see
[`docs/HANDOFF_FLUTTER.md`](docs/HANDOFF_FLUTTER.md) and `postman/`.
