# Phase 6 — دليل الاختبار اليدوي (FastAPI + Supabase PostgreSQL)

**التاريخ:** 2026-12-16

> **الحالة:** تم تنفيذ هذا الدليل فعليًا والتحقق من جميع الخطوات على Supabase PostgreSQL الحقيقية بتاريخ 2026-12-16. النتيجة: **نجاح 103 فحوص تكامل حيّ** (81 قبل إعادة التشغيل + 22 بعده)، و**نجاح `120 passed`** في اختبارات الانحدار المحلية المعزولة. التفاصيل الكاملة في `PHASE_6_SUPABASE_INTEGRATION_REPORT.md`.

> **قواعد أمان:** لا تضع `DATABASE_URL` أو كلمة مرور قاعدة البيانات أو `JWT_SECRET_KEY` أو توكن JWT أو `hashed_password` في Git أو في محادثة أو في لقطات شاشة. صحّح `backend/.env` محليًا فقط. استخدم بريدًا وكلمة مرور وهميين للاختبار. التوكنات والـ hashes لا تُطبع ولا تُحفظ في الملفات.

---

## 0. ملخص النتائج الفعلية (2026-12-16)

- **الاتصال:** ناجح عبر Session Pooler (`sslmode=require`، TLS نشط من جهة العميل `ssl_in_use=True`)، PostgreSQL `17.12`، `SELECT 1` أعاد `1`، والمستخدم `postgres` ليس superuser.
- **التحقق من المخطط (قراءة فقط):** نُفذت استعلامات `SUPABASE_VERIFY.sql` الإحدى عشرة داخل معاملة `READ ONLY`؛ الجداول الخمسة موجودة (`alembic_version`, `farming_types`, `guest_sessions`, `scan_records`, `users`)، ولا توجد جداول دردشة. الأعمدة والأنواع والقيود والفهارس والبذرة و`0001_initial` كلها مطابقة للنماذج والهجرة.
- **الأمان:** RLS مفعّل على الجداول الخمسة بدون أي policies؛ صلاحيات `anon` و`authenticated` و`service_role` على كل الجداول والتسلسلات = `false`؛ لا توجد صلاحيات لـ `PUBLIC`. ملاحظة منصة غير معيقة: `supabase_admin` يحتفظ بصلاحيات افتراضية لكائنات مستقبلية ينشئها هو فقط (راجع التقرير §3).
- **تشغيل FastAPI:** `/health/live` و`/health` و`/health/ready` أعادت `200` مع `database.status=ok` و`ai_provider=provider=mock`، و`/docs` و`/openapi.json` أعادا `200`.
- **اختبارات API الحقيقية:** 103/103 ناجحة (تسجيل، تسجيل دخول، كلمة مرور خاطئة، بريد مكرر، `auth/me`، توكن مفقود/غير صالح/معدّل/منتهي، تخزين Argon2id والتحقق منه دون طباعة الـ hash، الملف الشخصي وقراءته وتحديثه واستمراريته، جلسة الضيف وقيودها، إنشاء القوائم والفلاتر وسجلات الفحص، التحقق من `confidence`، ملكية السجلات بين مستخدمين، رفض غير المصرح، والحذف لسجل قابل للحذف).
- **الكتابة على Supabase:** فقط سجلات اختبارية تركيبية فريدة عبر واجهات API الحالية: مستخدمان (`id=1,2`)، جلسة ضيف واحدة، 3 سجلات فحص محفوظة (`id=1,2,4`) بعد إنشاء 4 وحذف السجل القابل للحذف (`id=3`). لم تُلمس أي بيانات أخرى (لم تكن هناك بيانات سابقة أصلًا: `users=0`, `guest_sessions=0`, `scan_records=0`).
- **الاستمرارية بعد إعادة التشغيل:** 22/22 فحصًا ناجحًا؛ بقي المستخدمان والملف الشخصي المحدّث والسجلات الثلاثة وجلسة الضيف في Supabase، وبقي السجل المحذوف `404`، واستمر تطبيق قيود الملكية.
- **SQLite المحلية:** لم تتغير مطلقًا (نفس SHA-256 المطابق للنسخة الاحتياطية) قبل/بعد الاختبارات الحية واختبارات pytest.
- **اختبارات الانحدار:** `120 passed, 1 warning in 28.86s` (تحذير deprecation قديم من Starlette/httpx).

### السجلات التركيبية المحفوظة عمدًا

- المستخدمون:
  - `id=1` — `phase6.demo.a.20261216t193447z-d3ce3e@example.com`
  - `id=2` — `phase6.demo.b.20261216t193447z-d3ce3e@example.com`
- جلسة الضيف: `session_id=1fc4ee2c-2018-4e9d-af70-0bf3245eb302` (تنتهي صلاحيتها تلقائيًا).
- سجلات الفحص المحفوظة:
  - `id=1` للمستخدم `1` — `Phase6 Demo Tomato 20261216T193447Z-d3ce3e` — `confidence=0.91`
  - `id=2` للمستخدم `1` — `Phase6 Demo Basil 20261216T193447Z-d3ce3e` — `confidence=1.0`
  - `id=4` للمستخدم `2` — `Phase6 Demo Pepper 20261216T193447Z-d3ce3e` — `confidence=0.87`
- السجل المحذوف (قابل للحذف): `id=3` — `Phase6 Disposable Delete 20261216T193447Z-d3ce3e` — غير موجود في الجدول كما هو متوقع.

لا تحتوي هذه الوثيقة على أي كلمات مرور فعلية أو توكنات أو hashes.

---

## 1. المتطلبات والتحضير

- النظام: Windows مع PowerShell.
- مجلد المشروع:
  ```powershell
  Set-Location "C:\Users\MAHDI\Documents\Default Project"
  ```
- تأكد أن `backend\.env` مستثنى من Git (يجب ألا يظهر في `git status`):
  ```powershell
  git check-ignore -v backend/.env
  git status --short
  ```
  تم التحقق: `.env` مستثنى بالقاعدة `backend/.gitignore:5:.env` وغير متتبع.
- تأكد أن `backend\plant_health.db` موجود ومحفوظ؛ لا تحذفه. النسخة الاحتياطية المستخدمة في Phase 6:
  `C:\Users\MAHDI\Documents\Backups\plant_health_pre_phase6_20261216-212047`
  (نسخة بايت-لبايت + `manifest.json`، SHA-256: `e097bf9d4a9bcaac92a3421790ef34e02bcd729e233a601c2e7859edfc5d7a2f`).
- تأكد أن `DATABASE_URL` في `backend\.env` يستخدم:
  - `postgresql+psycopg://` (وليس `postgresql://` أو `postgresql+psycopg2://`).
  - Session Pooler على المنفذ `5432`، واسم المستخدم بصيغة `postgres.<project-ref>`.
  - `?sslmode=require` في النهاية.
  - كلمة مرور قاعدة البيانات **مُرمَّزة** في الرابط (انظر القسم 10).
- لا تستخدم Transaction Pooler على المنفذ `6543` في هذا الدليل.
- لا تُشغّل `SUPABASE_SCHEMA.sql` مرة أخرى، ولا تنفّذ `alembic upgrade` أو `stamp` على Supabase بدون موافقة صريحة.
- `JWT_SECRET_KEY` في `.env` المحلي قوي (64 حرفًا عشوائيًا) وليس placeholder؛ لا تطبعه ولا تشاركه.

---

## 2. تشغيل FastAPI على Windows

افتح PowerShell جديدًا ثم:

```powershell
Set-Location "C:\Users\MAHDI\Documents\Default Project\backend"
$env:PYTHONIOENCODING = "utf-8"
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

- اترك نافذة PowerShell هذه مفتوحة (هي الخادم).
- يجب التشغيل من داخل مجلد `backend` حتى يقرأ التطبيق `backend\.env`.
- إذا ظهر خطأ في الاتصال بقاعدة البيانات، لا تنسخ سطر الاتصال أو كلمة المرور إلى المحادثة؛ اكتفِ بنوع الخطأ بعد إخفاء الأسرار.

### فحص السلامة (في PowerShell ثانٍ)

```powershell
curl.exe -i http://127.0.0.1:8000/api/v1/health/live
curl.exe -i http://127.0.0.1:8000/api/v1/health
curl.exe -i http://127.0.0.1:8000/api/v1/health/ready
```

النتائج الفعلية عند نجاح الاتصال بقاعدة البيانات (تم التحقق منها):

- `/health/live` → `200` و`"status": "ok"`.
- `/health` → `200` و`"status": "ok"` و`checks.database.status = "ok"` و`checks.ai_provider.detail = "provider=mock"`.
- `/health/ready` → `200` و`"status": "ok"` و`checks.database.status = "ok"`.

ملاحظة: إذا فشلت مصادقة PostgreSQL فسيعمل `/health/live` غالبًا، بينما تُظهر `/health` حالة `degraded` و`/health/ready` الحالة `503`. هذا يعني أن الاتصال بقاعدة البيانات غير سليم.

---

## 3. فتح Swagger UI وOpenAPI

- Swagger UI: `http://127.0.0.1:8000/docs` — تم التحقق: `200` وصفحة Swagger تُخدم.
- OpenAPI JSON: `http://127.0.0.1:8000/openapi.json` — تم التحقق: `200` مع المسارات المتوقعة و`BearerAuth`.

تحقق من ظهور المسارات تحت `/api/v1`:
`/auth/register`, `/auth/login`, `/auth/me`, `/auth/guest`, `/users/me`, `/scans`, `/scans/{scan_id}`, `/health`, `/health/live`, `/health/ready`, `/assistant/chat`.

---

## 4. تسجيل مستخدم اختباري (Register)

في Swagger UI:

1. افتح `POST /api/v1/auth/register` ثم **Try it out**.
2. استخدم بريدًا وهميًا فريدًا (مثال — استبدله ببريد جديد عند إعادة الاختبار):
   ```json
   {
     "full_name": "Phase 6 Demo Farmer",
     "email": "phase6.demo.<unique-run-id>@example.com",
     "farming_type": "mixed_crops",
     "password": "Synthetic-Farmer-Pass-2026!",
     "confirm_password": "Synthetic-Farmer-Pass-2026!"
   }
   ```
3. اضغط **Execute**.

المتوقع (وتم التحقق منه فعليًا بمستخدمين اثنين): `201 Created` وبصيغة الغلاف:

```json
{
  "success": true,
  "data": {
    "access_token": "<JWT>",
    "token_type": "bearer",
    "expires_in": 3600,
    "expires_at": "<ISO-8601 UTC>",
    "user": {
      "id": 1,
      "principal_type": "user",
      "full_name": "Phase 6 Demo Farmer",
      "email": "phase6.demo.<unique-run-id>@example.com",
      "farming_type": "mixed_crops",
      "farming_type_label": "Mixed Crops (...)",
      "is_active": true,
      "created_at": "<ISO-8601 UTC>",
      "updated_at": "<ISO-8601 UTC>"
    }
  }
}
```

- لا يظهر `hashed_password` في الاستجابة إطلاقًا (تم التحقق: لا وجود لـ `hashed_password` أو `$argon2` في الاستجابة).
- كلمة المرور تُخزَّن كـ Argon2id hash في قاعدة البيانات؛ تم التحقق مباشرة من أن القيمة تبدأ بـ `$argon2id$` وأنها ليست نصًا واضحًا وتتحقق مع كلمة المرور الصحيحة وترفض الخاطئة — دون طباعة الـ hash.
- تسجيل نفس البريد مرة ثانية يعيد `409` مع `error.code = "EMAIL_ALREADY_REGISTERED"` (تم التحقق فعليًا).
- كلمة المرور أقل من 8 أحرف أو عدم تطابق `confirm_password` يعيد `422` حسب عقد الـ API (تغطيه اختبارات الانحدار المحلية؛ لم يُختبر هذان الحقلان تحديدًا في الجولة الحية).

---

## 5. تسجيل الدخول وإدارة التوكن

### تسجيل الدخول الصحيح

في Swagger: `POST /api/v1/auth/login` → **Try it out**:

```json
{
  "email": "phase6.demo.<unique-run-id>@example.com",
  "password": "Synthetic-Farmer-Pass-2026!"
}
```

المتوقع (تم التحقق): `200` مع `data.access_token` ونفس `user.id`. انسخ قيمة `access_token` فقط إلى الحافظة (لا تشاركها).

### كلمة مرور خاطئة

نفّذ نفس الطلب بكلمة مرور خاطئة. تم التحقق: `401` مع:

```json
{
  "success": false,
  "error": {
    "code": "INVALID_CREDENTIALS",
    "message": "Invalid email or password."
  }
}
```

### تفويض Swagger باستخدام JWT

1. في أعلى صفحة `/docs` اضغط زر **Authorize** (أيقونة القفل).
2. في خانة `BearerAuth` الصق **التوكن الخام فقط** (بدون كلمة `Bearer ` لأن Swagger يضيفها تلقائيًا).
3. اضغط **Authorize** ثم **Close**.
4. لاختبار التوكن: افتح `GET /api/v1/auth/me` واضغط **Execute**. المتوقع (تم التحقق): `200` وبيانات المستخدم مع `principal_type = "user"`.
5. تم التحقق من حالات الرفض التالية:
   - بدون توكن: `401` `NOT_AUTHENTICATED` مع ترويسة `WWW-Authenticate: Bearer`.
   - توكن غير صالح الصيغة: `401` `INVALID_TOKEN`.
   - توكن معدّل التوقيع: `401` `INVALID_TOKEN`.
   - توكن منتهي الصلاحية (`exp` في الماضي): `401` `TOKEN_EXPIRED`.

---

## 6. قراءة وتحديث الملف الشخصي

- `GET /api/v1/users/me` مع التوكن: يعيد ملف المستخدم (`200`) دون أي hash (تم التحقق).
- `PUT /api/v1/users/me` مع التوكن: يمكن إرسال حقل واحد أو أكثر من `full_name` و`email` و`farming_type`:

```json
{
  "full_name": "Phase 6 Demo Farmer Updated",
  "farming_type": "mixed_crops"
}
```

تم التحقق: `200` مع القيم المحدثة و`updated_at` جديد؛ و`GET /api/v1/users/me` أعاد القيمة المحدثة؛ والتحقق المباشر من Supabase أكد حفظ `full_name` المحدث.

- حساب الضيف (`/auth/guest`) لا يستطيع استخدام `/users/me` أو `/scans`؛ تم التحقق فعليًا: `403` مع `REGISTERED_ACCOUNT_REQUIRED` لطلبات:
  - `GET /api/v1/users/me`
  - `PUT /api/v1/users/me`
  - `GET /api/v1/scans`
  - `POST /api/v1/scans`
  - `DELETE /api/v1/scans/{scan_id}`

---

## 7. إنشاء سجل فحص (Scan) وعرضه

### إنشاء سجل

`POST /api/v1/scans` مع التوكن:

```json
{
  "crop_name": "Tomato",
  "disease_name": "Early Blight",
  "confidence": 0.94,
  "image_path": "/local/scans/phase6_demo_leaf.jpg",
  "diagnosis_result": {
    "source": "phase6-synthetic-demo",
    "top_label": "Early Blight",
    "notes": "Synthetic manual test record"
  }
}
```

تم التحقق: `201` مع `data.id` و`user_id` الخاص بالمستخدم المسجل، وحفظ الحقول و`diagnosis_result` و`image_path` كما أُرسلت.

- `confidence` يجب أن تكون بين `0.0` و`1.0`:
  - القيمة الحدّية `1.0` قُبلت (`201`).
  - القيم `1.01` و`-0.01` رُفضت بـ `422` مع `error.code = "VALIDATION_ERROR"`.
- عند حذف `image_path`/`diagnosis_result` من الطلب: القيم الافتراضية `image_path = null` و`diagnosis_result = {}` طُبّقت (تم التحقق).
- استخدم بادئة واضحة مثل `Phase6` في `crop_name` أو `disease_name` أو `diagnosis_result` لتسهيل التمييز أثناء الاختبار.

### عرض القائمة وسجل واحد

- `GET /api/v1/scans` مع التوكن: يعيد `items`, `total`, `limit`, `offset` — تم التحقق من أن `total` يطابق عدد العناصر.
- `GET /api/v1/scans/{scan_id}` مع التوكن: يعيد السجل إن كان يخص المستخدم — تم التحقق.
- فلترة `GET /api/v1/scans?crop=<crop_name>`: أعادت السجل المطابق فقط (`total=1`) — تم التحقق.
- مستخدم ثانٍ يحاول قراءة سجل المستخدم الأول: `404` مع `SCAN_NOT_FOUND` (عدم كشف وجود السجل) — تم التحقق في الاتجاهين.
- مستخدم ثانٍ يحاول حذف سجل لا يملكه: `404` مع `SCAN_NOT_FOUND`، والسجل الأصلي بقي موجودًا — تم التحقق.
- `DELETE /api/v1/scans/{scan_id}`: يحذف سجلًا يملكه المستخدم فقط؛ استخدمه فقط مع سجل اختباري قابل للحذف. تم التحقق: `200`، وبعده `GET` أعاد `404`، واختفى السجل من القائمة ومن Supabase.
- بدون توكن أو بتوكن غير صالح على مسارات `/scans`: `401` (`NOT_AUTHENTICATED` / `INVALID_TOKEN`) — تم التحقق.

---

## 8. التحقق من السجلات في Supabase Table Editor

1. افتح لوحة مشروع Supabase ثم **Table Editor**.
2. اختر مخطط `public`.
3. افتح الجداول وتحقق مما يلي (تم التحقق البرمجي الكامل في التقرير):
   - `farming_types`: وجود صف `mixed_crops` مع `Mixed Crops` و`محاصيل متنوعة` و`is_active=true`.
   - `users`: وجود المستخدم الاختباري بالبريد الوهمي. لا تنسخ أو تنشر `hashed_password`؛ تحقق فقط من أنه ليس نصًا واضحًا وأنه يبدأ بـ `$argon2id$`.
   - `scan_records`: وجود السجل الاختباري مع `crop_name` و`disease_name` و`confidence` و`diagnosis_result` و`user_id` الصحيح.
   - `guest_sessions`: يظهر صف عند إنشاء جلسة ضيف (`session_id` فريد و`expires_at` مستقبلي).
   - `alembic_version`: القيمة `0001_initial`.
4. النتائج الفعلية: `users=2`، `guest_sessions=1`، `scan_records=3` (بعد حذف السجل القابل للحذف)، `farming_types=1`، `alembic_version=1`.
5. لا تعدّل البيانات يدويًا من Table Editor إلا لسجلات اختبارية أنشأتها أنت.
6. للتحقق الأمني (RLS والصلاحيات) استخدم `backend/docs/SUPABASE_VERIFY.sql` في SQL Editor فهو للقراءة فقط ولا يعرض سجلات المستخدمين أو الـ hashes. لا تُعد تشغيل `SUPABASE_SCHEMA.sql`.
   - نتيجة التحقق الفعلي: RLS مفعّل على الجداول الخمسة وعدد policies = 0 في كل منها؛ صلاحيات `anon`/`authenticated`/`service_role` على الجداول والتسلسلات كلها `false`؛ لا توجد صلاحيات لـ `PUBLIC`؛ جميع المالكين `postgres`.
   - ملاحظة غير معيقة: `supabase_admin` يحتفظ بصلاحيات افتراضية لكائنات مستقبلية ينشئها هو فقط؛ الجداول الحالية غير متأثرة ولا تملكها هذه الأدوار. لا تُجرَ أي تغييرات صلاحيات على المنصة بدون موافقة.

---

## 9. التحقق من الاستمرارية بعد إعادة التشغيل

1. في نافذة الخادم اضغط `Ctrl+C` لإيقاف FastAPI (أو أوقف العملية).
2. أعد تشغيله بنفس أمر القسم 2.
3. نفّذ `POST /api/v1/auth/login` من جديد (أو استخدم توكنًا صالحًا).
4. نفّذ `GET /api/v1/users/me` و`GET /api/v1/scans` وتأكد من بقاء المستخدم والسجلات المحفوظة بنفس المعرفات.
5. ارجع إلى Supabase Table Editor وتأكد من بقاء نفس الصفوف.
6. يمكن حذف سجل اختباري مخصص للحذف عبر `DELETE /api/v1/scans/{scan_id}` ثم التأكد من اختفائه من القائمة ومن Supabase.

تم تنفيذ ذلك فعليًا:
- توقف الخادم وتأكد إغلاق المنفذ `8000`، ثم أُعيد تشغيله وتأكد أن `/api/v1/health/ready` أعاد `200` مع `database.status=ok`.
- نجحت 22/22 فحصًا بعد إعادة التشغيل: تسجيل الدخول للمستخدمين `id=1,2` بنفس المعرفات، بقاء `full_name` المحدث، بقاء سجلات الفحص `id=1,2,4` بحقولها، بقاء السجل المحذوف `id=3` غير موجود (`404`)، واستمرار قيود الملكية (`404` عبر المستخدمين)، وبقاء جلسة الضيف صالحة، وبقاء عدادات Supabase مطابقة، وعدم تغير SQLite المحلية.

---

## 10. التبديل الآمن بين SQLite وSupabase

عدّل `backend/.env` محليًا فقط، ثم أعد تشغيل FastAPI بعد أي تغيير. لا ترفع `.env` إلى Git.

### استخدام SQLite المحلية

```dotenv
DATABASE_URL=sqlite:///./plant_health.db
```

- لا تحذف `backend/plant_health.db`.
- SQLite منفصلة تمامًا عن Supabase؛ البيانات لا تُزامن تلقائيًا بينهما.

### استخدام Supabase (Session Pooler)

استخدم نص الاتصال من Supabase Dashboard → **Connect** → **Session pooler** مع التحويلات التالية:

- غيّر البداية إلى `postgresql+psycopg://`.
- اسم المستخدم `postgres.<project-ref>`.
- المنفذ `5432` واسم القاعدة `postgres`.
- أضف `?sslmode=require`.
- **رمّز كلمة المرور** بترميز URL. مثال لترميز كلمة المرور محليًا دون طباعتها:
  ```powershell
  Set-Location "C:\Users\MAHDI\Documents\Default Project\backend"
  .\.venv\Scripts\python.exe -c "import getpass, urllib.parse; print(urllib.parse.quote(getpass.getpass('DB password: '), safe=''))"
  ```
  انسخ الناتج المرمّز إلى مكان `<ENCODED_PASSWORD>` في `.env` فقط، ولا تطبعه في محادثة.
- صيغة المثال (قيم وهمية):
  ```dotenv
  DATABASE_URL=postgresql+psycopg://postgres.<project-ref>:<ENCODED_PASSWORD>@<pooler-host>:5432/postgres?sslmode=require
  ```
- احتفظ بـ `JWT_SECRET_KEY` قويًا (32 حرفًا عشوائيًا على الأقل) ولا تستخدم قيمة `.env.example`.
- بعد التعديل أعد التشغيل وتحقق من `/api/v1/health/ready`.

---

## 11. استكشاف أخطاء الاتصال

| العرض | السبب المحتمل | الحل |
|---|---|---|
| `FATAL: password authentication failed for user "postgres"` | كلمة مرور قاعدة البيانات غير صحيحة، أو نسخة `.env` قديمة، أو خطأ في نسخ/ترميز كلمة المرور | تحقق من كلمة المرور في مدير كلمات المرور أو أعد تعيينها من Supabase: Project Settings → Database → Reset database password، ثم حدّث `.env` محليًا. لا تشارك كلمة المرور في المحادثة. |
| `Tenant or user not found` | `project-ref` أو host الخاص بالـ Pooler غير متطابقين | انسخ host واسم المستخدم `postgres.<project-ref>` معًا من لوحة Supabase (Session pooler). |
| `could not translate host name` | خطأ في host أو DNS | تحقق من اسم المضيف من لوحة Supabase ومن اتصال الإنترنت. |
| فشل SSL / `server does not support SSL` | host/port خاطئ أو `sslmode` غير موجود | استخدم Session Pooler على المنفذ `5432` مع `?sslmode=require` دائمًا. ملاحظة: TLS ينتهي عند الـ Pooler، لذا قد يظهر `pg_stat_ssl` من جهة الخادم `ssl=false` بينما اتصال العميل مؤمَّن (`ssl_in_use=True`). |
| `ModuleNotFoundError: psycopg2` | رابط يبدأ بـ `postgresql://` | استخدم `postgresql+psycopg://` (psycopg v3). |
| انتهاء المهلة أو رفض الاتصال | جدار ناري أو منفذ 5432 محجوب أو مشروع Supabase متوقف مؤقتًا | تأكد من أن المشروع `Active`، واسمح بالاتصال الخارجي على 5432، وتأكد أنك لا تستخدم 6543. |
| فشل اختبارات pytest بسبب `.env` | اختبارات قديمة قد تقرأ `.env` | تم إصلاح عزل الاختبارات في `tests/conftest.py` و`tests/test_database.py` و`tests/test_providers.py` باستخدام `_env_file=None`؛ شغّل الاختبارات من `backend`. |
| `password authentication failed` مع وجود مسافات/أقواس في كلمة المرور | كلمة المرور تحتوي رموزًا خاصة غير مرمّزة في URL | استخدم `urllib.parse.quote(password, safe='')` لإنتاج الجزء المرمّز، ثم أعد المحاولة. |

### تشغيل اختبارات الانحدار المحلية (SQLite معزولة فقط)

```powershell
Set-Location "C:\Users\MAHDI\Documents\Default Project\backend"
$env:PYTHONIOENCODING = "utf-8"
.\.venv\Scripts\python.exe -m pytest -q
```

النتيجة الفعلية المؤكدة: `120 passed, 1 warning in 28.86s` (تحذير deprecation واحد من Starlette/httpx). الاختبارات لا تتصل بـ Supabase ولا تقرأ `.env`؛ وقد تم التحقق من بقاء SQLite المحلية بنفس الـ SHA-256 وعدم تغير عدادات Supabase بعد تشغيلها.
