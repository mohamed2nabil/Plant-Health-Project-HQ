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
│   ├── main.py
│   ├── core/                       # Configuration, logging, exceptions and protection
│   ├── api/v1/                     # Versioned API routes
│   ├── schemas/                    # Request and response validation
│   ├── services/
│   │   ├── assistant_service.py    # Chatbot logic and AI provider integration
│   │   ├── knowledge_base_service.py # Disease knowledge lookup
│   │   ├── health_service.py       # Health checks
│   │   └── ai_provider/            # Mock and OpenAI-compatible providers
│   └── utils/                      # Language detection and input sanitization
├── knowledge_base/
│   ├── diseases.json               # 26 disease records
│   ├── assistant_behavior.md
│   ├── README.md
│   └── template.json
├── database/
│   └── schema.sql                  # Planned chat database schema
├── tests/                          # Automated backend tests
├── docs/                           # Integration and handoff documentation
├── index.py                        # Vercel application entry point
├── chat_demo.html                  # Chatbot demo interface
├── .env.example                    # Environment variable template
├── requirements.txt
├── requirements-dev.txt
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
# OpenRouter configuration
AI_PROVIDER=openai_compatible
AI_API_KEY=your_openrouter_api_key
AI_BASE_URL=https://openrouter.ai/api/v1
AI_MODEL=nvidia/nemotron-3.5-super-vl:free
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

- All API inputs are validated using Pydantic schemas and sanitized.
- Request-size limits and per-IP rate limiting protect the assistant endpoint.
- AI provider credentials are stored in backend environment variables only.
- The .env file must never be committed to Git or included in the Flutter app.
- The existing project JWT authentication is intended to be integrated into the backend.
- Chat session ownership and user isolation must be enforced after JWT integration.
- Supabase Row Level Security (RLS) is enabled in the prepared database schema. Access policies must be configured before production use.
- Authentication, database persistence, and ownership enforcement are still pending integration and testing with the project team's Supabase and JWT configuration.
- CORS must be restricted to approved application origins in production.

## Current limitations and pending integration

- The backend currently supports local chatbot requests through FastAPI.
- The disease knowledge base contains 26 disease records and is connected to the assistant service.
- Chat sessions and messages are not yet persisted in Supabase.
- The database schema is prepared in database/schema.sql, but it has not yet been applied to the project database.
- Integration with the existing project JWT authentication is pending the team's configuration details.
- User ownership checks and conversation isolation must be completed and tested before production use.
- Automated backend tests currently pass (66 tests).
- Vercel deployment and production environment configuration are still pending.
- The existing Flutter on-device disease detection and local SQLite scan history remain unchanged.

## Flutter integration

See [`docs/FLUTTER_INTEGRATION.md`](docs/FLUTTER_INTEGRATION.md) for base URLs per
environment, request/response examples in English and Arabic, timeout guidance,
error handling, and a suggested (not applied) Dart client. For the complete handoff
(exact verified schemas, full EN/AR examples, Postman collection), see
[`docs/HANDOFF_FLUTTER.md`](docs/HANDOFF_FLUTTER.md) and `postman/`.
