# Plant Health — Multi-Crop Leaf Disease Detection

Full-stack plant-disease assistant: an offline-first Flutter app with on-device
TensorFlow Lite inference, a FastAPI backend for accounts, chat persistence and
optional cloud scan history, and the training/evaluation artifacts for the final
model.

The final model detects **38 disease classes across 14 crops**:

> Apple, Blueberry, Cherry, Corn (maize), Grape, Orange, Peach, Raspberry,
> Soybean, Squash, Strawberry, Tomato, Bell Pepper, Potato.

## Repository structure

```
Plant-Health-Antigravity/
├── mobile_app/                  # Flutter app (Android/iOS/web/desktop)
│   ├── lib/                     # screens, services, models, widgets
│   ├── assets/
│   │   ├── models/plant_model_v3.tflite   # canonical runtime model
│   │   ├── labels/labels.txt              # canonical 38-class label order
│   │   └── data/                          # disease + treatment content
│   └── test/                    # widget, service and data-contract tests
├── backend/                     # FastAPI + SQLAlchemy + Alembic
│   ├── app/                     # API routes, auth, chat, scans, services
│   ├── alembic/                 # migrations 0001–0004
│   ├── knowledge_base/          # chatbot disease knowledge base
│   ├── tests/                   # pytest suite (isolated SQLite, mocked AI)
│   ├── docs/                    # API, DB, auth and inspection reports
│   ├── index.py                 # Vercel FastAPI entrypoint
│   └── vercel.json              # Vercel framework configuration
├── ai_training/                 # training notebook + evaluation artifacts
│   ├── notebooks/
│   ├── evaluation/
│   └── datasets/
├── .gitignore
└── README.md
```

## Quick start

### Backend (local)

Requires Python 3.10+.

```bash
cd backend
python -m venv .venv
# Windows: .\.venv\Scripts\activate
# macOS/Linux: source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env          # Windows: copy .env.example .env
python -m alembic upgrade head
python -m uvicorn app.main:app --reload --port 8000
```

- Swagger UI: <http://127.0.0.1:8000/docs>
- Health: <http://127.0.0.1:8000/api/v1/health>

The default `DATABASE_URL` is a local SQLite file, and `AI_PROVIDER=mock`
answers deterministically without network access. Put real credentials only in
`backend/.env` (never commit it). See `backend/README.md` and
`backend/docs/DATABASE_SETUP.md` for PostgreSQL/Supabase setup.

### Mobile app

Requires the Flutter SDK.

```bash
cd mobile_app
flutter pub get
flutter run
```

Quality gates:

```bash
flutter analyze
flutter test
```

On Windows, the TFLite model-contract test is skipped because the Flutter
Windows SDK does not bundle the TensorFlow Lite DLL.

### AI training

See [`ai_training/README.md`](ai_training/README.md) for the model contract,
checksums, evaluation results and notebook instructions.

## Runtime model

- **Model:** `mobile_app/assets/models/plant_model_v3.tflite` (2,576,288 bytes)
- **Labels:** `mobile_app/assets/labels/labels.txt` (38 classes, model order)
- **Input:** `[1, 224, 224, 3]` float32, pixels `0–255`
- **Output:** `[1, 38]` float32 softmax
- **SHA-256:** `4dd3539d6fb147832724da365a3ffb1ebcd4a08fddb8b26c2226a3b430acf323`

The crop selector and prediction filtering are derived from these labels; keep
the two files in sync if the model is retrained.

## Features

- On-device camera/gallery disease detection with top-3 predictions
- Mandatory crop selector filtered to the 14 supported crops
- English/Arabic UI with RTL support and localized disease/treatment content
- Offline scan history (SQLite) with statistics and history search
- Secure account auth (Argon2id + JWT in `flutter_secure_storage`) and guest mode
- Offline-first scan-history sync for registered users
- Authenticated AI assistant with persistent chat sessions and local fallback
- FastAPI backend with Alembic migrations and a 26-entry chatbot knowledge base

## Documentation

- Backend overview and API: [`backend/README.md`](backend/README.md)
- Flutter integration contract: [`backend/docs/FLUTTER_API_CONTRACT.md`](backend/docs/FLUTTER_API_CONTRACT.md)
- Database setup: [`backend/docs/DATABASE_SETUP.md`](backend/docs/DATABASE_SETUP.md)
- Authentication API: [`backend/docs/AUTHENTICATION_API.md`](backend/docs/AUTHENTICATION_API.md)
- AI training/evaluation: [`ai_training/README.md`](ai_training/README.md)

Historical Figma inspection reports are preserved under `backend/docs/` and
describe the UI state at the time they were written. `backend/chat_demo.html`
and `backend/database/schema.sql` are retained for reference only; the
authoritative chat schema is the Alembic migration chain.

## Security

- Secrets and database URLs live only in environment variables / local `.env`.
- Passwords are hashed with Argon2id; JWTs are stored with `flutter_secure_storage`.
- The legacy mobile-app plaintext `SharedPreferences` credentials are removed.
- Guest sessions can use on-device features but cannot call authenticated
  chat, profile or scan-sync endpoints.

## License

MIT — see the mobile app README for project and thesis attribution.
