# إعداد Supabase PostgreSQL — المرحلة 5

**التاريخ:** 2026-12-16
**الحالة:** إعداد مخطط وقواعد أمان وتوثيق فقط. **لم يتم الاتصال بأي قاعدة بيانات بعيدة، ولم تُنفَّذ أي أوامر على Supabase، ولم يُعدَّل كود التطبيق أو قاعدة SQLite المحلية.**

**المعمارية المعتمدة:**

```text
Flutter  →  FastAPI REST API  →  SQLAlchemy / psycopg  →  Supabase PostgreSQL
```

- Supabase يُستخدم **كقاعدة بيانات PostgreSQL مستضافة فقط**.
- لا Supabase Auth، ولا اتصال مباشر من Flutter إلى Supabase، ولا استخدام لـ Supabase Data API لتطبيقنا.
- تبقى مصادقة FastAPI عبر JWT وتشفير كلمات المرور عبر Argon2id كما هي.
- تبقى SQLite للتطوير المحلي والاختبارات كما هي.

---

## 1. الملفات المرتبطة بالمرحلة

| الملف | الغرض |
|---|---|
| `backend/docs/SUPABASE_SCHEMA.sql` | إنشاء المخطط الكامل + بيانات `farming_types` الأولية + إعدادات الأمان + تسجيل إصدار Alembic |
| `backend/docs/SUPABASE_VERIFY.sql` | استعلامات قراءة فقط للتحقق من الجداول والأعمدة والقيود والفهارس والبذور وإصدار Alembic والصلاحيات و RLS |
| `backend/docs/SUPABASE_SETUP.md` | هذا الدليل |
| `backend/alembic/versions/0001_initial.py` | مصدر الحقيقة للمخطط (Revision `0001_initial`) |
| `backend/.env.example` | أمثلة اتصال SQLite وPostgreSQL / Supabase (بدون بيانات حقيقية) |

---

## 2. المخطط المولَّد (ملخص)

تم توليد SQL PostgreSQL عبر Alembic offline:

```powershell
cd backend
$env:DATABASE_URL = "postgresql+psycopg://placeholder:placeholder@localhost:5432/placeholder"
.\.venv\Scripts\python.exe -m alembic upgrade head --sql
```

ثم أُضيفت حول DDL إعدادات أمان Supabase وحراسة عدم الكتابة فوق قاعدة قائمة، مع الإبقاء على نفس الجداول والأعمدة والقيود والفهارس.

**الجداول:**

| الجدول | الأعمدة | القيود الأساسية |
|---|---|---|
| `farming_types` | `id`, `code` (64), `name_en` (120), `name_ar` (120), `is_active`, `created_at` | PK `id`، UNIQUE `code` (`uq_farming_types_code`)، بذرة `mixed_crops` |
| `users` | `id`, `full_name` (120), `email` (320), `hashed_password` (255), `farming_type` (64), `is_active`, `created_at`, `updated_at` | PK `id`، UNIQUE INDEX `ix_users_email`، INDEX `ix_users_farming_type`، FK `farming_type → farming_types.code` (`ON UPDATE CASCADE`, `ON DELETE RESTRICT`) |
| `guest_sessions` | `id`, `session_id` (36), `created_at`, `expires_at` | PK `id`، UNIQUE INDEX `ix_guest_sessions_session_id`، INDEX `ix_guest_sessions_expires_at` |
| `scan_records` | `id`, `user_id`, `crop_name` (80), `disease_name` (120), `confidence`, `image_path` (1024, nullable), `diagnosis_result` (JSON), `created_at` | PK `id`، FK `user_id → users.id` (`ON DELETE CASCADE`)، CHECK `confidence` بين 0 و1، فهارس `ix_scan_records_created_at` و`ix_scan_records_user_created_at` و`ix_scan_records_user_crop` و`ix_scan_records_user_id` |
| `alembic_version` | `version_num` (32) | PK `version_num`، القيمة `0001_initial` |

**ملاحظات توافق PostgreSQL:**

- `DateTime(timezone=True)` يتحول إلى `TIMESTAMP WITH TIME ZONE`، والقيم الافتراضية `CURRENT_TIMESTAMP`.
- `JSON` يتحول إلى نوع `JSON` في PostgreSQL (وليس `JSONB`) مطابقًا للـ migration الحالي؛ لا حاجة لتغيير.
- `diagnosis_result` هو `NOT NULL` **بدون server default** في الـ migration، بينما الـ ORM يمرر `{}` افتراضيًا. هذا مطابق للمخطط الفعلي ولم يُغيَّر.
- `SERIAL` يولّد sequences بأسماء `farming_types_id_seq` و`guest_sessions_id_seq` و`users_id_seq` و`scan_records_id_seq`.
- `ON DELETE CASCADE` و`ON DELETE RESTRICT` مدعومة أصلًا في PostgreSQL.
- ملف SQL لا يحتوي أي أوامر حذف/تفريغ جدول، ولا يلمس مخططات Supabase الأخرى (`auth`, `storage`, `realtime` ...).

---

## 3. تعليمات للزميل: إنشاء مشروع Supabase وتنفيذ المخطط

### الخطوة 1 — إنشاء مشروع Supabase

1. سجّل الدخول إلى Supabase وأنشئ مشروعًا جديدًا (Project).
2. احفظ **Database Password** في مكان آمن عند إنشاء المشروع؛ ستحتاجه لاحقًا في سلسلة الاتصال.
3. انتظر حتى تظهر حالة المشروع `Active`.
4. لا تستخدم Supabase Auth ولا تُنشئ مفاتيح/سياسات لتطبيق Flutter.

### الخطوة 2 — فتح SQL Editor

1. من لوحة المشروع افتح **SQL Editor**.
2. أنشئ استعلامًا جديدًا (New query).

### الخطوة 3 — تنفيذ `SUPABASE_SCHEMA.sql`

1. افتح الملف `backend/docs/SUPABASE_SCHEMA.sql` من المستودع.
2. انسخ كامل محتواه إلى SQL Editor.
3. اضغط **Run** مرة واحدة فقط.
4. يجب أن ينتهي التنفيذ بنجاح دون أخطاء.

> **مهم:** لا تُعد تشغيل السكربت على قاعدة مهيأة مسبقًا. السكربت يحتوي حارسًا يرفض التنفيذ برسالة واضحة إذا وُجد أي جدول من جداول التطبيق، ويلغي المعاملة بالكامل دون تعديل البيانات. السكربت **غير idempotent**؛ إعادة التشغيل على قاعدة فارغة فقط آمنة.

### الخطوة 4 — التحقق من إنشاء الجداول

نفّذ محتوى `backend/docs/SUPABASE_VERIFY.sql` في SQL Editor. جميع استعلاماته قراءة فقط ولا تعرض أي سجلات مستخدمين أو كلمات مرور.

تحقق من:

- الاستعلام 1: الجداول الخمسة موجودة (`table_exists = true`).
- الاستعلام 2: عدد الأعمدة صحيح (`alembic_version=1`, `farming_types=6`, `guest_sessions=4`, `users=8`, `scan_records=8`).
- الاستعلام 3: أنواع الأعمدة والقيم الافتراضية صحيحة.
- الاستعلام 4: المفاتيح الأساسية والأجنبية وقيود `UNIQUE` و`CHECK` موجودة بأسمائها.
- الاستعلام 5: جميع الفهارس المطلوبة موجودة.
- الاستعلام 6: صف `mixed_crops` موجود بالقيم:
  - `name_en = Mixed Crops`
  - `name_ar = محاصيل متنوعة`
  - `is_active = true`
  - `seed_values_ok = true`

### الخطوة 5 — التحقق من الإصدار

من الاستعلام 7 في `SUPABASE_VERIFY.sql` يجب أن تكون النتيجة:

```text
version_num = 0001_initial
is_expected_revision = true
version_row_count = 1
```

هذا يضمن أن Alembic سيرى المخطط الحالي كـ `head` وأن الترحيلات المستقبلية ستعمل فوقه بشكل طبيعي.

### الخطوة 6 — إعداد أمان قاعدة البيانات (يدويًا من لوحة Supabase)

السكربت ينفذ بالفعل:

- تفعيل RLS على الجداول الخمسة **بدون أي سياسات** (رفض افتراضي لأدوار Data API).
- سحب كل الصلاحيات على الجداول والـ sequences من `PUBLIC` ومن `anon` و`authenticated` و`service_role` إن وُجدت.
- سحب الصلاحيات الافتراضية المستقبلية في مخطط `public` من أدوار Data API.
- منح دور `postgres` الصلاحيات اللازمة للتطبيق والترحيلات.

يجب عليك أيضًا التحقق/ضبط ما يلي يدويًا من لوحة Supabase:

1. **Project Settings → API / Data API:**
   - لا تُعرِّض مخطط `public` عبر Data API إن كان الخيار متاحًا (أزل `public` من Exposed schemas أو عطّل Data API exposure).
   - لا تُنشئ سياسات RLS لـ `anon` أو `authenticated` على جداول التطبيق.
2. **مفاتيح API:**
   - لا ترسل لي `anon key` أو `service_role key` على أساس أنها بيانات اتصال قاعدة البيانات؛ فهي **ليست بديلًا** عن PostgreSQL connection string.
   - لا تشارك `service_role key` مع أي طرف، ولا تضعه في Flutter.
3. **SSL:**
   - أبقِ اتصال قاعدة البيانات عبر SSL (Supabase يتطلبه افتراضيًا). لا تُعطّل SSL enforcement.
4. **كلمة مرور قاعدة البيانات:**
   - لا ترسلها في Git أو محادثة عامة أو ملفات المشروع.
   - إذا كُشفت، غيّرها فورًا من **Project Settings → Database → Reset database password**.
5. **Supabase Auth:** لا تفعّل/تربط أي مستخدمي Auth بهذا التطبيق؛ المصادقة كلها في FastAPI.
6. **اختياري:** إن توفرت Network Restrictions في لوحة المشروع يمكن تقييد الوصول حسب الحاجة، مع الانتباه إلى أن عنوان IP لجهاز التطوير قد يتغير.

### الخطوة 7 — الحصول على سلسلة اتصال PostgreSQL

من لوحة المشروع: **Connect** (أو **Project Settings → Database → Connection string**).

استخدم **أحد الخيارين**:

#### الخيار A — Direct Connection (مباشر)

```text
Host     : db.<project-ref>.supabase.co
Port     : 5432
Database : postgres
User     : postgres
Password : <database-password>
SSL      : sslmode=require
```

مثال SQLAlchemy + psycopg:

```text
postgresql+psycopg://postgres:<ENCODED_PASSWORD>@db.<project-ref>.supabase.co:5432/postgres?sslmode=require
```

#### الخيار B — Session Pooler (مفضّل عند تعذّر الاتصال المباشر)

Supabase قد يعطي عنوان Pooler خاصًا بالمنطقة. انسخ القيم الفعلية من لوحة المشروع:

```text
Host     : <pooler-host>   (مثال: aws-0-<region>.pooler.supabase.com)
Port     : 5432            (Session mode — وليس 6543)
Database : postgres
User     : postgres.<project-ref>
Password : <database-password>
SSL      : sslmode=require
```

مثال SQLAlchemy + psycopg:

```text
postgresql+psycopg://postgres.<project-ref>:<ENCODED_PASSWORD>@<pooler-host>:5432/postgres?sslmode=require
```

**ملاحظات مهمة:**

- استخدم **Session Pooler (المنفذ 5432)** عندما لا يعمل الاتصال المباشر، وخصوصًا لترحيلات Alembic والاتصالات طويلة العمر.
- **Transaction Pooler (المنفذ 6543)** غير مفضل هنا لأنه قد يتعارض مع prepared statements/DDL.
- يجب تحويل السلسلة المنسوخة من Supabase إلى صيغة SQLAlchemy:
  - استبدل `postgresql://` بـ `postgresql+psycopg://`.
  - لأن المشروع يستخدم `psycopg` v3 (وليس `psycopg2`).
- لا تضع كلمة المرور الحقيقية في أي ملف داخل Git؛ فقط في `backend/.env` (مستثنى من Git) أو متغيرات البيئة.

### الخطوة 8 — ترميز كلمة المرور في الرابط (Password URL Encoding)

إذا كانت كلمة المرور تحتوي رموزًا مثل `@ : / ? # % &` فيجب ترميزها قبل وضعها في `DATABASE_URL`.

مثال باستخدام Python:

```powershell
.\.venv\Scripts\python.exe -c "import urllib.parse; print(urllib.parse.quote('ضع_كلمة_المرور_هنا', safe=''))"
```

ثم استخدم الناتج مكان `<ENCODED_PASSWORD>`. لا تستخدم `quote_plus` إلا إذا كنت تعرف تأثيره على المسافات؛ `quote(..., safe='')` هو الأنسب لجزء userinfo.

### الخطوة 9 — إرسال بيانات الاتصال بشكل آمن

أرسل لي عبر قناة آمنة متفق عليها (مثل مدير كلمات مرور مشترك أو رسالة مشفرة، وليس Git):

1. اسم مشروع Supabase / `project-ref` (ليس سرًا بالضرورة لكنه مطلوب للتنسيق).
2. نوع الاتصال المستخدم: Direct أم Session Pooler.
3. `host` الفعلي و`port`.
4. اسم قاعدة البيانات (`postgres` عادة).
5. اسم المستخدم (`postgres` للاتصال المباشر أو `postgres.<project-ref>` للـ session pooler).
6. كلمة مرور قاعدة البيانات (أو `DATABASE_URL` كاملة مع ترميز كلمة المرور)، ويُفضّل إرسالها في رسالة منفصلة عن باقي التفاصيل.
7. نتيجة تنفيذ `SUPABASE_VERIFY.sql` (لقطة/نتائج مختصرة تؤكد نجاح الجداول والإصدار والصلاحيات).
8. أي قيود شبكة لديك (IPv4/IPv6) أو إذا فشل الاتصال المباشر.

**لا ترسل:** `JWT_SECRET_KEY` الخاص بالـ Backend، أو مفاتيح AI، أو `service_role key`. البيانات المطلوبة هي **PostgreSQL connection details فقط**.

---

## 4. إعداد الـ Backend بعد استلام بيانات الاتصال (للمرحلة التالية بعد الموافقة)

1. أنشئ `backend/.env` من القالب (الملف مستثنى من Git):
   ```powershell
   Copy-Item .\backend\.env.example .\backend\.env
   ```
2. ضع في `.env` قيمة `DATABASE_URL` بصيغة `postgresql+psycopg://...?...sslmode=require` مع كلمة المرور المرمّزة.
3. تأكد من:
   - `ENVIRONMENT=production` عند الإنتاج مع `JWT_SECRET_KEY` قوي (32+ حرفًا) وليس القيمة الافتراضية.
   - `AI_PROVIDER=mock` ما لم يُطلب مزود آخر.
   - عدم وجود أي بيانات حقيقية داخل `.env.example`.
4. من مجلد `backend/` تحقق من رؤية الإصدار (قراءة فقط):
   ```powershell
   .\.venv\Scripts\python.exe -m alembic current
   ```
   المتوقع: `0001_initial (head)`.
5. لا تُشغّل ترحيلًا جديدًا ولا `alembic upgrade head` على قاعدة بعيدة إلا بعد موافقة صريحة ضمن مرحلة لاحقة. إذا كان الإصدار مطابقًا فإن `upgrade head` سيكون no-op، لكن التحقق أولًا عبر `alembic current` هو الأكثر أمانًا.
6. تحقق من الاتصال عبر تشغيل الـ Backend ثم:
   ```powershell
   curl.exe http://127.0.0.1:8000/api/v1/health/ready
   ```
   المتوقع: `checks.database.status = ok` دون ظهور أي بيانات اتصال.
7. تحقق من أن اختبارات المشروع ما زالت تعمل على SQLite المعزولة:
   ```powershell
   $env:PYTHONIOENCODING='utf-8'
   .\.venv\Scripts\python.exe -m pytest -q
   ```

> **تنبيه:** لم يتم تنفيذ الخطوات 4–7 على قاعدة حقيقية في هذه المرحلة. لا تدّعِ نجاح اتصال Supabase حتى يتم اختباره فعليًا ببيانات حقيقية.

---

## 5. استكشاف الأخطاء

### مشاكل SSL

| العرض | السبب المحتمل | الحل |
|---|---|---|
| `server does not support SSL` / فشل handshake | مضيف/منفذ خاطئ أو Pooler غير صحيح | تأكد من نسخ host/port من لوحة Supabase واستخدم `?sslmode=require` |
| `SSL connection has been closed unexpectedly` | شبكة/جدار ناري يحجب الاتصال أو Pooler خاطئ | جرّب Session Pooler، وتأكد من السماح بالخروج على المنفذ 5432 |
| `sslmode` مفقود | بعض الإعدادات ترفض غير المشفر | أضف `?sslmode=require` دائمًا |

لا تستخدم `sslmode=disable` مع Supabase.

### IPv4 / IPv6

- الاتصال المباشر `db.<project-ref>.supabase.co` قد يحل إلى عنوان **IPv6 فقط** في المشاريع الحديثة. إذا كانت شبكتك لا تدعم IPv6 فقد يفشل الاتصال أو يتأخر.
- الحل المفضّل: استخدم **Session Pooler** الذي يعمل عبر IPv4 عادة.
- أو إذا توفر لديك IPv4 مخصص في مشروع Supabase استخدم عنوانه المباشر حسب ما تعرضه اللوحة.
- أوامر فحص مفيدة على Windows:
  ```powershell
  Resolve-DnsName db.<project-ref>.supabase.co
  Test-NetConnection <pooler-host> -Port 5432
  ```

### فشل المصادقة (Authentication failures)

| الخطأ | السبب المحتمل | الحل |
|---|---|---|
| `password authentication failed for user "postgres"` | كلمة المرور خاطئة أو لم تُرمَّز | تحقق من كلمة المرور، وأعد ترميزها بـ `quote(..., safe='')` |
| فشل مع مستخدم `postgres` عبر Pooler | Pooler يتطلب `postgres.<project-ref>` | استخدم اسم المستخدم الظاهر في لوحة Supabase للـ Session Pooler |
| `role "postgres.<ref>" does not exist` على الاتصال المباشر | اسم Pooler مستخدم مع Direct host | استخدم `postgres` مع الاتصال المباشر |
| `could not translate host name` | خطأ في اسم المضيف أو نسخه | أعد نسخ host من لوحة Supabase |
| `database "..." does not exist` | اسم قاعدة البيانات خاطئ | استخدم `postgres` كما في لوحة المشروع |
| `ModuleNotFoundError: psycopg2` أو خطأ driver | السلسلة تبدأ بـ `postgresql://` وليس `postgresql+psycopg://` | غيّر البادئة إلى `postgresql+psycopg://` |
| `FATAL: Tenant or user not found` | host/user الخاص بالـ Pooler غير متطابقين | انسخ الاثنين معًا من لوحة Supabase |

### Connection Pooling

- استخدم **Session Pooler (5432)** مع SQLAlchemy وAlembic.
- الاتصال Transaction Pooler (6543) غير موصى به في هذه المرحلة؛ إذا استُخدم مستقبلًا فقد يحتاج psycopg إلى تعطيل prepared statements (`prepare_threshold=0`) وتغييرات إعداد إضافية تتطلب اختبارًا.
- التطبيق يستخدم `pool_pre_ping=True` في `app/db/session.py` لاكتشاف الاتصالات الميتة.
- راقب حدود اتصالات خطة Supabase؛ لا تفتح عددًا كبيرًا من العمال/الاتصالات المتزامنة في بيئة الإنتاج المجانية/المحدودة.

### Timeout / رفض الاتصال

- تحقق من أن جهازك يسمح بالاتصال الخارجي الصادر على المنفذ 5432 (أو 6543 للـ transaction pooler).
- جرّب Session Pooler إذا فشل المباشر.
- تأكد من أن مشروع Supabase غير متوقف مؤقتًا (Paused) بسبب عدم النشاط.

---

## 6. المهام المؤجلة — ليست جزءًا من المرحلة 5

المشاكل التالية موثقة من المرحلة 4 و**لم يتم إصلاحها في هذه المرحلة**:

1. كلمات المرور النصية في `SharedPreferences` داخل Flutter.
2. التخزين الآمن لتوكن JWT في Flutter (`flutter_secure_storage`).
3. عميل HTTP في Flutter و`API_BASE_URL`.
4. إذن `INTERNET` في Android manifest الرئيسي وإعدادات الشبكة التطويرية.
5. توافق أنواع الزراعة بين واجهة Flutter والـ Backend (`mixed_crops` حاليًا).
6. مزامنة سجل الفحص بين SQLite المحلي والـ Backend.
7. منع تكرار رفع الفحوصات (Idempotency) — يشمل مقترح تحسين مستقبلي للـ Backend.
8. تحديث اختبارات Flutter القديمة/المتأخرة عن الواجهة.
9. معالجة أخطاء المصادقة وعرض رسائل AR/EN في Flutter.
10. ربط واجهة المساعد الذكي (Chatbot) بالـ API مع الإبقاء على البديل المحلي.

**AI disease detection model** و**AI Chatbot** مهام منفصلة موكلة لأعضاء آخرين؛ لا يتم تطوير بدائل لها ولا تعديل نموذج TFLite أو تنفيذ المساعد الحالي في هذه المرحلة. سيتم تكاملها بعد استلام مخرجاتهم.

---

## 7. قيود التحقق الحالية

- لا يوجد PostgreSQL محلي أو عميل `psql` أو Docker على جهاز التطوير الحالي.
- تم توليد SQL عبر Alembic offline dialect `postgresql+psycopg`، وتمت مراجعة المخطط مقابل الـ migration والـ ORM واختبارات قاعدة البيانات.
- **تنفيذ SQL على PostgreSQL حقيقي واتصال Supabase الفعلي لم يتم اختبارهما بعد**؛ يحتاج ذلك إلى مشروع Supabase وبيانات الاتصال الحقيقية.
- اختبارات الـ Backend الحالية تستخدم SQLite معزولة ولا تتصل بأي قاعدة بعيدة.
