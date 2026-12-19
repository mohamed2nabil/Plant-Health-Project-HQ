# خطة تكامل Flutter مع الـ Backend — المرحلة 4

**التاريخ:** 2026-12-16
**الفرع المحلي:** `feature/flutter-backend-integration` عند `8a7c5e379e2579b22c14b34f57bdb63f618554f3`
**حالة التنفيذ:** استيراد آمن + فحص فقط. **لم يتم تنفيذ أي تكامل API فعلي، ولم يتم تعديل واجهات Flutter أو نموذج TFLite أو كود الـ Backend الحالي، ولم يتم عمل commit أو push.**
**الوثيقة التالية للمراجعة والموافقة قبل بدء المرحلة 5.**

---

## 1. الملخص التنفيذي

- تم فحص المستودع البعيد `https://github.com/mohamed2nabil/Plant-Health-Project-HQ.git` وكل الفروع المتاحة.
- الفرع الذي يحتوي تطبيق Flutter هو **`mobile-app`** عند الـ commit **`e8ec19db85aa88b8bf91758663df8b26a853039f`**، وليس `main` (فرع `main` عند `fb98773ac5b23359ac82695e31e9b635cf2edc9d` لا يحتوي مشروع Flutter).
- تم استيراد تطبيق Flutter كاملًا إلى المجلد **`mobile_app/`** في جذر المشروع عبر `git archive` من نسخة مؤقتة، بعد التحقق من التطابق الكامل (201 ملفًا متتبعًا، الحجم الإجمالي 25,694,509 بايت).
- لم يتم استيراد الـ `backend/` الموجود عند الزميل؛ الـ Backend الحالي (المراحل 1–3) لم يُمسّ.
- لم توجد أي تعارضات استيراد: لم يكن هناك مجلد Flutter محلي مسبقًا، ولا يوجد `.git` أو ملفات أسرار أو ملفات مولّدة داخل `mobile_app/`.
- تم إنشاء نسخة احتياطية آمنة قبل البدء في:
  `C:\Users\MAHDI\Documents\Backups\plant_health_pre_phase4_20261216-195218`
  (نسخة من `backend/` + لقطة SQLite `database/plant_health.db` مع `integrity_check: ok` + `.gitignore` + `repository.bundle` لكل الفروع المحلية + `BACKUP_MANIFEST.json`، بدون أي ملفات `.env`؛ لا يوجد `.env` أصلًا في المشروع).
- اختبارات الـ Backend ما زالت ناجحة بالكامل: **120 passed** (تحذير deprecation واحد فقط من مكتبة الاختبار).
- **Flutter SDK و Dart و Java و Android SDK غير مثبتة على الجهاز**، لذلك لم يتم تشغيل `flutter pub get` أو `flutter analyze` أو اختبارات Flutter. كما أن الاختبارات الموجودة في فرع `mobile-app` نفسه تبدو متأخرة عن الواجهة الحالية (تفاصيل في §8).
- لم يتم عمل commit أو staging؛ `mobile_app/` وهذه الوثيقة فقط ملفات جديدة غير متتبعة.

---

## 2. فحص GitHub والمستودع المحلي

### 2.1 المستودع البعيد

- **Remote:** `origin https://github.com/mohamed2nabil/Plant-Health-Project-HQ.git`
- **الفروع الموجودة:**

| الفرع | Commit | الملاحظة |
|---|---|---|
| `origin/main` | `fb98773ac5b23359ac82695e31e9b635cf2edc9d` | Backend initial + notebook فقط، **لا يحتوي Flutter** |
| `origin/mobile-app` | `e8ec19db85aa88b8bf91758663df8b26a853039f` | **فرع Flutter المختار** |

- **سجل commits فرع `mobile-app` (الأحدث أولًا):**
  1. `e8ec19d` — Add local authentication flow (Login, Register, Guest mode, and Sign Out)
  2. `48807b1` — Add mandatory crop selector, filter ML predictions by crop, and update app launcher icon
  3. `4b91c23` — Update UI screens to match Figma design, RTL support, and AI Assistant
  4. `9a884d8` — Add initial Flutter project structure
  5. `06ed38c` — Initial Plant Health backend release

### 2.2 فحص `backend/` عند الزميل

- مجلد `backend/` في فرع `mobile-app` مطابق لنسخة الـ commit الأولي `06ed38c` (لا فروقات عن ذلك الـ commit؛ 63 ملفًا مقابل 97 ملفًا في Backend الحالي).
- لذلك **لم يتم استيراده**، والـ Backend الحالي في `backend/` بقي كما هو تمامًا.

### 2.3 حالة Git المحلية

- قبل الاستيراد: الفرع `feature/flutter-backend-integration` نظيف، والـ Backend غير معدّل.
- الفروع المحلية:

| الفرع | Commit |
|---|---|
| `main` | `8a7c5e379e2579b22c14b34f57bdb63f618554f3` |
| `feature/flutter-backend-integration` (الحالي) | `8a7c5e379e2579b22c14b34f57bdb63f618554f3` |
| `backup/backend-before-flutter-integration` | `8a7c5e379e2579b22c14b34f57bdb63f618554f3` |

- بعد الاستيراد والوثيقة: لا تغييرات على ملفات متتبعة؛ فقط `mobile_app/` (201 ملفًا) وهذه الوثيقة كملفات جديدة. لا commit ولا push.

---

## 3. عملية الاستيراد والتحقق منها

1. استُنسخ المستودع البعيد إلى مجلد مؤقت منفصل:
   `C:\Users\MAHDI\AppData\Local\Temp\opencode\teammate_repo_inspect`
2. تم الانتقال إلى الفرع `mobile-app` والتحقق من الـ commit والـ tree.
3. تم تصدير `mobile_app` فقط عبر `git archive --format=zip HEAD mobile_app` ثم فُكّ في `mobile_app/` بجذر المشروع.
4. تم التحقق من تطابق SHA-256 لكل الملفات المستوردة مع شجرة العمل المؤقتة، وعدد الملفات **201**، والحجم **25,694,509 بايت**.
5. لم يُستورد:
   - `.git` (لا يوجد `mobile_app/.git`)
   - أي أسرار أو keystore أو `.env`
   - أي ملفات build/generated (مثل `build/`, `.dart_tool/`, `.idea/`)
   - مجلد `backend/` الخاص بالزميل
6. الهدف المختار `mobile_app/` يطابق بنية الفرع البعيد ولا يتعارض مع أي مجلد محلي سابق.

### 3.1 البنية النهائية لـ `mobile_app/`

| المجلد | عدد الملفات | المحتوى |
|---|---:|---|
| `lib/` | 37 | التطبيق: 12 شاشة، 15 خدمة، 3 موديلات، أدوات وwidgets |
| `test/` | 6 | اختبارات موجودة مسبقًا |
| `assets/` | 12 | نموذج TFLite، labels، بيانات الأمراض/العلاج، خطوط، صور |
| `android/` | 33 | إعدادات Android |
| `ios/` | 40 | إعدادات iOS |
| `linux/` | 10 | إعدادات Linux |
| `macos/` | 28 | إعدادات macOS |
| `web/` | 7 | إعدادات Web |
| `windows/` | 18 | إعدادات Windows |
| `tool/` | 1 | أداة مساعدة |

**ملفات الجذر:** `.gitattributes`, `.gitignore`, `.metadata`, `LICENSE`, `README.md`, `analysis_options.yaml`, `devtools_options.yaml`, `pubspec.lock`, `pubspec.yaml`.

**أبرز الأصول المستوردة:**

- `assets/models/efficientnet_b0_20261121_130717.tflite` (17,535,648 بايت تقريبًا)
- `assets/labels/labels.txt`: **67 صنفًا** موزعة على **16 محصولًا** (Apple, Banana, Cherry, Corn, Grape, Jackfruit, Mango, Peach, Pepper, Potato, Pumpkin, Rice, Strawberry, Sugarcane, Tomato, Wheat)
- `assets/data/disease_info.json`: 72 مدخلًا
- `assets/data/treatment_info.json`: 71 مدخلًا
- `assets/fonts/NotoSansArabic-Regular.ttf`, `NotoSansBengali-Regular.ttf`
- `assets/images/` و`assets/icons/` (شعارات وخلفيات وأيقونة التطبيق)

**بنية `lib/`:**

- `lib/main.dart`
- `lib/models/`: `disease_info.dart`, `prediction.dart`, `scan_record.dart`
- `lib/screens/`: `splash_screen.dart`, `login_screen.dart`, `register_screen.dart`, `home_screen.dart`, `camera_screen.dart`, `result_screen.dart`, `history_screen.dart`, `statistics_screen.dart`, `browse_diseases_screen.dart`, `ai_assistant_screen.dart`, `settings_screen.dart`, `about_screen.dart`
- `lib/services/`: `auth_service.dart`, `database_service*.dart`, `disease_info_service.dart`, `image_storage_service*.dart`, `language_service.dart`, `ml_service*.dart`, `report_service.dart`, `theme_service.dart`, `app_localizations.dart`
- `lib/utils/`: `theme.dart`, `dashboard_palette.dart`
- `lib/widgets/`: `home_ornaments.dart`, `scan_image_view*.dart`

---

## 4. حالة تطبيق Flutter الحالية (Implemented vs Missing)

### 4.1 الميزات المنفذة فعليًا

| المحور | الحالة الحالية | الملفات الرئيسية |
|---|---|---|
| تسجيل الدخول والتسجيل والزائر وتسجيل الخروج | **محلي فقط** عبر `SharedPreferences`؛ لا توجد أي طلبات HTTP | `auth_service.dart`, `login_screen.dart`, `register_screen.dart`, `splash_screen.dart`, `settings_screen.dart` |
| حفظ جلسة المستخدم | `auth_current_user`, `auth_registered_users`, `auth_guest_mode` | `auth_service.dart` |
| الفحص بالكاميرا/المعرض | يعمل محليًا مع اختيار محصول إلزامي قبل الفحص | `camera_screen.dart`, `image_storage_service_*.dart` |
| نموذج TFLite | EfficientNet-B0 محلي، دخل 224×224×3 وخرج 67 صنفًا | `ml_service_io.dart`, `ml_service_web.dart`, أصول النموذج |
| تصفية النتائج حسب المحصول | موجودة (mandatory crop selector + filtering) | `camera_screen.dart`, `ml_service_io.dart` |
| النتيجة والعلاج والتقرير | شاشة نتيجة مع Top predictions وPDF sharing | `result_screen.dart`, `report_service.dart` |
| قاعدة البيانات المحلية | SQLite `scan_history.db` إصدار 4: `id, image_path, image_bytes, disease_name, disease_id, confidence, timestamp, crop_name`؛ بديل Web عبر SharedPreferences | `database_service_io.dart`, `database_service_web.dart`, `scan_record.dart` |
| سجل الفحص | عرض/بحث/تصفية/حذف محلي | `history_screen.dart`, `database_service_io.dart` |
| الإحصائيات | رسوم بيانية من البيانات المحلية | `statistics_screen.dart` |
| دليل الأمراض | بيانات JSON محلية دون إنترنت | `disease_info_service.dart`, `browse_diseases_screen.dart`, `assets/data/*` |
| المساعد الذكي | **محلي فقط**؛ ردود مبنية على `DiseaseInfo` دون أي اتصال شبكي | `ai_assistant_screen.dart` |
| اللغة والاتجاه | `AppLanguage` يدعم حاليًا `en` و`ar` مع RTL للعربية | `language_service.dart`, `app_localizations.dart` |
| الثيم والإعدادات | تبديل الوضع الفاتح/الداكن، شاشة إعدادات وبطاقة حساب للقراءة | `theme_service.dart`, `settings_screen.dart` |
| شاشة About | موجودة | `about_screen.dart` |

### 4.2 ملاحظات مهمة على الحالة الحالية

- **المصادقة محلية بالكامل:** `login` و`register` ينتظران 500ms ثم يقرآن/يكتبان `auth_registered_users`، وكلمة المرور تُخزَّن **نصًا صريحًا** داخل `SharedPreferences` (`'password': password`). هذه ثغرة أمنية يجب استبدالها في المرحلة 5.
- `continueAsGuest()` يضبط علمًا محليًا فقط ولا ينشئ جلسة Guest على الـ Backend.
- `logout()` يحذف `auth_current_user` محليًا فقط.
- شاشة التسجيل الحالية تحتوي قائمة أنواع زراعة من 4 قيم:
  `Mixed Crops`, `Fruits`, `Vegetables`, `Field Crops`، بينما الـ Backend حاليًا يقبل فقط `mixed_crops` ومشتقاته.
- كلمة المرور محليًا تُتحقق بحد أدنى 6 أحرف، بينما الـ Backend يتطلب 8–128 حرفًا.
- لا يوجد في `pubspec.yaml` أي HTTP client مباشر (`http` موجود فقط كاعتمادية transitive وليس direct)، ولا `flutter_secure_storage`، ولا `connectivity_plus`، ولا مكتبة UUID.
- شاشة الإعدادات تعرض بيانات الحساب الحالي للقراءة فقط؛ لا توجد شاشة تعديل ملف شخصي ولا ربط بـ API.
- بيانات الأمراض المحلية تحتوي حقول `en/bn/ur` فقط؛ عند اختيار العربية يتم الرجوع إلى الإنجليزية (`_localizedString` يبحث عن `_ar` ثم `_en`). هذا سلوك قائم حاليًا وليس ناتجًا عن الاستيراد.
- لا توجد أي استدعاءات HTTP في كود Flutter الحالي.

### 4.3 المكونات المفقودة للتكامل (المرحلة 5)

- عميل HTTP موحّد وقراءة إعدادات `API_BASE_URL` (قابل للتغيير دون تعديل الكود).
- تخزين آمن للتوكن (`flutter_secure_storage`) وفصل توكن المستخدم عن توكن الزائر.
- ربط `register/login/guest/logout/auth me` بالـ API مع الحفاظ على العمل المحلي دون إنترنت.
- إدارة انتهاء الجلسة (`401`) دون حذف السجل المحلي أو تعطيل الفحص.
- شاشة/نموذج تعديل الملف الشخصي وربطه `GET/PUT /users/me`.
- ترقية مخطط SQLite لإضافة بيانات المزامنة: `client_scan_id`, `cloud_id`, `sync_status`, `sync_attempts`, `last_sync_error`, وربطها بحساب المستخدم.
- مزامنة سجل الفحص السحابي (رفع/جلب/حذف) مع منع التكرار ومعالجة التعارضات.
- ربط المساعد الذكي بـ `POST /api/v1/assistant/chat` مع الإبقاء على الردود المحلية كبديل Offline.
- خريطة أخطاء API إلى رسائل عربية/إنجليزية واضحة دون إظهار تفاصيل تقنية للمستخدم.
- إذن `INTERNET` في `AndroidManifest.xml` الرئيسي (حاليًا موجود فقط في manifest الـ debug) وإعدادات cleartext تطويرية مؤقتة فقط.
- اختبارات Flutter جديدة/محدّثة للتدفقات الجديدة.

---

## 5. توافق Backend الحالي مع التطبيق

### 5.1 العقود والوثائق التي تمت مراجعتها

- `backend/docs/FLUTTER_API_CONTRACT.md`
- `backend/docs/FLUTTER_INTEGRATION.md`
- `backend/docs/HANDOFF_FLUTTER.md`
- `backend/docs/AUTHENTICATION_API.md`
- `backend/docs/API_EXAMPLES.md`
- `backend/docs/DATABASE_SETUP.md`
- `backend/docs/PRODUCTION_READINESS.md`

### 5.2 نظرة عامة على API

- البادئة: `/api/v1`
- التغليف: نجاح `{"success": true, "data": ...}`، خطأ `{"success": false, "error": {"code", "message", "details"?}}`؛ مسارات الصحة فقط بدون تغليف.
- المصادقة: `Authorization: Bearer <access_token>`.
- توكن المستخدم JWT افتراضيًا 60 دقيقة، وتوكن الزائر 24 ساعة. **لا يوجد refresh token ولا إبطال/قائمة إلغاء من الخادم.**
- جميع الطوابع الزمنية UTC ISO-8601 وتنتهي بـ `Z`.

| # | Endpoint | المصادقة | الاستخدام في Flutter | الحالة المطلوبة في المرحلة 5 |
|---|---|---|---|---|
| 1 | `GET /api/v1/health/live` | عامة | فحص حياة الخدمة | إضافة اختيارية في الإعدادات/التشخيص |
| 2 | `GET /api/v1/health` | عامة | حالة API/DB/AI | اختياري |
| 3 | `GET /api/v1/health/ready` | عامة | جاهزية DB | اختياري |
| 4 | `POST /api/v1/auth/register` | عامة + rate limit | التسجيل | ربط شاشة التسجيل + حفظ التوكن |
| 5 | `POST /api/v1/auth/login` | عامة + rate limit | تسجيل الدخول | ربط شاشة الدخول + حفظ التوكن |
| 6 | `POST /api/v1/auth/guest` | عامة + rate limit | جلسة زائر | ربط زر المتابعة كزائر عند توفر الشبكة |
| 7 | `GET /api/v1/auth/me` | مستخدم أو زائر | التحقق من الهوية الحالية | استعادة الجلسة عند الإقلاع/التحقق |
| 8 | `GET /api/v1/users/me` | مستخدم مسجل فقط | الملف الشخصي | جلب بيانات الملف |
| 9 | `PUT /api/v1/users/me` | مستخدم مسجل فقط | تعديل الملف الشخصي | تعديل الاسم/البريد/نوع الزراعة |
| 10 | `POST /api/v1/scans` | مستخدم مسجل فقط | رفع فحص | مزامنة الفحوصات المحلية |
| 11 | `GET /api/v1/scans` | مستخدم مسجل فقط | جلب السجل السحابي | مزامنة/استعادة/مصالحة |
| 12 | `GET /api/v1/scans/{scan_id}` | مستخدم مسجل فقط | فحص محدد | اختياري |
| 13 | `DELETE /api/v1/scans/{scan_id}` | مستخدم مسجل فقط | حذف سحابي | حذف متزامن عند الحذف المحلي |
| 14 | `POST /api/v1/assistant/chat` | عامة + rate limit | المساعد الذكي | ربط المساعد + Fallback محلي |

### 5.3 مخطط حقول التسجيل

| حقل شاشة Flutter الحالية | حقل API | ملاحظات |
|---|---|---|
| Full Name | `full_name` | إلزامي، 2–120 حرفًا بعد التنظيف |
| Email | `email` | إلزامي، يُخزَّن lowercase، فريد |
| Farming Type | `farming_type` | اختياري، افتراضي `mixed_crops`؛ القيم الأخرى غير المقبولة تعيد `422 INVALID_FARMING_TYPE` |
| Password | `password` | 8–128 حرفًا (يجب تحديث التحقق المحلي من 6 إلى 8) |
| Confirm Password | `confirm_password` | يجب أن يطابق `password` تمامًا |

### 5.4 مخطط `ScanRecord` المحلي إلى `POST /scans`

| الحقل المحلي | حقل API | ملاحظة |
|---|---|---|
| `cropName` | `crop_name` | إلزامي 1–80 |
| `diseaseName` | `disease_name` | إلزامي 1–120 |
| `confidence` | `confidence` | 0.0–1.0 |
| `imagePath` | `image_path` | اختياري، مرجع نصي فقط — **لا يتم رفع الصورة** |
| `diseaseId` + Top-3 + `client_scan_id` + local timestamp | `diagnosis_result` | كائن JSON حر يخزنه الخادم ويعيده |
| `timestamp` المحلي | لا يُرسل كحقل أعلى | يُحفظ داخل `diagnosis_result` مثل `local_created_at`؛ خادم يعيّن `created_at` |

### 5.5 الفجوات والتوافقيات التي يجب مراعاتها

- **نوع الزراعة:** شاشة التسجيل لديها 4 قيم بينما الخادم يقبل حاليًا `mixed_crops` فقط. الحل المؤقت دون تعديل Backend هو إرسال `mixed_crops` فقط أو تقييد الخيارات، والأفضل اعتماد endpoint قائمة أنواع الزراعة بعد موافقة منفصلة.
- **اللغة:** التطبيق حاليًا `en/ar` فقط، بينما وثائق Backend تذكر `en/bn/ur` و`ar` مدعومة. يجب إرسال `language: 'ar'` أو `'en'` حسب لغة التطبيق.
- **قائمة الفحوصات:** `GET /scans` يعيد `items,total,limit,offset`، ويدعم `crop`, `date_from`, `date_to`, `limit`, `offset`. لا يوجد Bulk Upload.
- **المساعد:** الطلب يقبل `message`, `language`, `context` (crop/disease/disease_id/confidence/top_predictions بحد أقصى 3), `conversation_history` بحد أقصى 20 عنصرًا. المهلة المقترحة: اتصال 10 ثوانٍ واستقبال 40 ثانية.
- **حدود الحماية:** `POST /assistant/chat`, `/auth/register`, `/auth/login`, `/auth/guest` عليها Rate Limit افتراضي 30 طلبًا/60 ثانية لكل IP وحد حجم 256 KiB. **`/scans*` لا يوجد عليها Rate Limit حاليًا.**
- **الرسائل الافتراضية:** واجهة API تعيد رسائل إنجليزية؛ يجب ترجمتها/تعيينها محليًا إلى عربية وإنجليزية.

### 5.6 قيود الـ Backend الحالية (لا تُنفَّذ الآن — مقترحات فقط بانتظار موافقة)

| القيد | الأثر على التطبيق | مقترح الحل (غير منفذ) |
|---|---|---|
| لا يوجد Idempotency لـ `POST /scans` | إعادة المحاولة بعد timeout قد تُنشئ سجلين | حل مؤقت في Flutter: `client_scan_id` + مصالحة عبر `GET /scans` قبل إعادة الإرسال. حل دائم: عمود `client_scan_id` بقيد فريد `(user_id, client_scan_id)` وقبول المفتاح في `POST /scans` |
| لا يوجد endpoint لقائمة أنواع الزراعة | لا يمكن جلب القيم المتاحة ديناميكيًا | إضافة `GET /api/v1/farming-types` عام يعيد الأنواع النشطة. حتى الموافقة: استخدام `mixed_crops` فقط |
| لا يوجد Refresh Token / إبطال توكن | المستخدم يُطرد بعد 60 دقيقة ويجب إعادة الدخول | إبقاء العمل offline دائمًا، مسح التوكن عند `401` وإعادة تسجيل الدخول؛ يمكن لاحقًا إضافة Refresh Token/Denylist بقرار منفصل |
| لا يوجد تحقق بريد إلكتروني | يمكن التسجيل بأي بريد صالح شكليًا | إبقاء التسجيل الفوري حاليًا؛ إضافة التحقق لاحقًا إن لزم |
| لا يوجد استعادة كلمة المرور | لا يمكن للمستخدم استعادة حسابه | توفير مسار واضح للتواصل/الدعم مؤقتًا؛ ميزة لاحقة تتطلب بريد/OTP |
| لا يوجد تغيير كلمة مرور أو حذف حساب | `PUT /users/me` يرفض الحقول غير المدعومة | عدم إظهار هذه الخيارات في المرحلة 5، أو التخطيط لها لاحقًا |
| مزود AI افتراضي `mock` | ردود المساعد قوالب محدودة وليست ذكاءً توليديًا حقيقيًا | الاعتماد على ردود محلية عند الفشل، وإظهار أن الردود إرشادية؛ تفعيل مزود حقيقي لاحقًا |
| PostgreSQL غير مختبَر فعليًا | الإنتاج على PostgreSQL غير مؤكد | اختبار ترحيلات وCRUD على PostgreSQL حقيقي قبل الإنتاج |
| لا Rate Limit على `/scans` | حماية أقل من الإساءة | إضافته لاحقًا على الخادم بموافقة منفصلة |

---

## 6. خطة التكامل المقترحة — المرحلة 5 (للتنفيذ بعد الموافقة فقط)

> مبدأ حاكم: **الفحص المحلي TFLite والسجل المحلي والأدلة والمساعد المحلي يجب أن تظل تعمل دائمًا بدون إنترنت أو توكن أو Backend.** التكامل السحابي طبقة اختيارية فوقها.

### الخطوة 0 — تجهيزات وموافقات

- تثبيت Flutter SDK و Dart و Java/Android SDK على جهاز التطوير (غير متوفرة حاليًا).
- الموافقة على إضافة اعتماديات Flutter: `http` (direct) أو `dio`، `flutter_secure_storage`، وربما `uuid`/`connectivity_plus` حسب الحاجة.
- الموافقة على إجراء تعديلات محدودة في Flutter (ربط الخدمات، شاشة الملف الشخصي، ترقية DB) مع الحفاظ على الـ UI الحالي ونموذج TFLite وعدم تغيير منطق التصنيف.
- تشغيل اختبارات Flutter الحالية أولًا لتسجيل خط الأساس ومعالجة الاختبارات المتأخرة عن الواجهة (انظر §8).

### الخطوة 1 — إعداد الشبكة و`API_BASE_URL`

- إنشاء خدمة إعداد مركزية تقرأ base URL من `--dart-define=API_BASE_URL=...` مع قيمة افتراضية للتطوير فقط.
- العناوين:
  - Android Emulator: `http://10.0.2.2:8000`
  - جهاز Android حقيقي على نفس الشبكة: `http://192.168.1.2:8000` (تم التحقق الآن أن IP الجهاز الحالي `192.168.1.2` عبر Wi-Fi والبوابة `192.168.1.1`؛ يجب إعادة التحقق عند التغيير)
  - Desktop/iOS simulator/Web محلي: `http://127.0.0.1:8000`
  - الإنتاج: `https://<domain>` مع HTTPS إلزاميًا
- تشغيل الـ Backend للتطوير: `uvicorn app.main:app --host 0.0.0.0 --port 8000` (مع قاعدة SQLite المحلية و`alembic upgrade head`).
- إضافة `uses-permission android.permission.INTERNET` إلى `android/app/src/main/AndroidManifest.xml` (حاليًا موجود فقط في `src/debug` و`src/profile`).
- السماح بـ HTTP محليًا في **debug فقط** عبر Network Security Config أو `usesCleartextTraffic` في manifest الخاص بالـ debug؛ عدم السماح بـ cleartext في release.
- التحقق من الاتصال عبر `GET /api/v1/health/live` مع مهلة قصيرة، وإظهار حالة الاتصال بشكل غير معطل.
- على جهاز حقيقي: التأكد من أن Windows Firewall به قاعدة Private/LocalSubnet للمنفذ 8000 فقط، دون تعطيل الجدار أو فتح المنفذ للإنترنت العام.

### الخطوة 2 — عميل API موحّد

- إنشاء `ApiClient` موحّد (مثلاً `lib/services/api_client.dart`) يطبق:
  - `Content-Type: application/json` عند الحاجة.
  - إضافة `Authorization: Bearer <token>` للطلبات المحمية.
  - فك تغليف `success/data/error` وتحويل الأخطاء إلى `ApiException(code, message, statusCode, details)`.
  - مهلة افتراضية (مثلاً 10 ثوانٍ للاتصال/الطلبات العادية) ومهلة 40 ثانية للمساعد.
  - قراءة الاستجابة كـ UTF-8 (`utf8.decode(bodyBytes)`) لضمان العربية.
  - عدم تسجيل التوكنات أو البيانات الحساسة في logs.
- ترميز الأخطاء مشترك (رسائل AR/EN — §6.8).

### الخطوة 3 — التخزين الآمن للتوكن وإدارة الجلسة

- إضافة `flutter_secure_storage` وتخزين:
  - `access_token` للمستخدم
  - `access_token` للزائر بشكل منفصل
  - `token_type`/`expires_at`/`principal_type`
  - بيانات المستخدم العامة (`UserData`) بشكل منفصل
- **إزالة تخزين كلمات المرور من `SharedPreferences`** وعدم حفظ كلمة المرور محليًا إطلاقًا بعد الربط.
- ترحيل الجلسات المحلية القديمة: مسح بيانات `auth_registered_users` القديمة أو إهمالها مع إبقاء السجل المحلي للفحوصات؛ منع أي تسجيل دخول محلي غير آمن بعد التحديث.
- حالة التطبيق (`AuthService` أو خدمة جديدة) تدير: `loading/authenticated/guest/unauthenticated/offline`.
- عند `401 TOKEN_EXPIRED`/`INVALID_TOKEN`/`NOT_AUTHENTICATED`:
  - امسح التوكن فقط.
  - لا تحذف السجل المحلي أو إعدادات المستخدم.
  - أظهر رسالة مناسبة ووجّه لإعادة الدخول أو متابعة الاستخدام كزائر/Offline.
- عند `403 ACCOUNT_DISABLED`: امسح التوكن وأظهر رسالة تعطيل الحساب.
- لا يوجد Refresh Token؛ لا تحاول تجديدًا تلقائيًا غير موجود.

### الخطوة 4 — التسجيل والدخول والزائر

- **التسجيل:** `POST /api/v1/auth/register` بالحقول `full_name`, `email`, `farming_type`, `password`, `confirm_password`. على النجاح `201`: احفظ التوكن والـ `UserData`، وانتقل للشاشة الرئيسية. عالج `409 EMAIL_ALREADY_REGISTERED`، `422 VALIDATION_ERROR` (ربط `details` بالحقول)، `422 INVALID_FARMING_TYPE`، `429 RATE_LIMITED` مع `Retry-After`، `413`.
- **نوع الزراعة:** حتى موافقة Backend على `GET /farming-types`، استخدم `mixed_crops` فقط أو اعرض القيم الحالية مع إرسال `mixed_crops` بعد توضيح ذلك؛ لا ترسل قيمًا مثل `Fruits` مباشرة لأنها ستعيد `422`.
- **تحديث التحقق المحلي:** كلمة المرور 8 أحرف على الأقل (بدلًا من 6)، وتنظيف/التحقق من البريد والاسم.
- **الدخول:** `POST /api/v1/auth/login` (`email`, `password`). على `200` احفظ التوكن والملف. عالج `401 INVALID_CREDENTIALS` برسالة عامة «بيانات الدخول غير صحيحة» دون كشف سبب محدد.
- **الزائر:** `POST /api/v1/auth/guest` بدون body ودون مصادقة. على `201` احفظ توكن الزائر وسجل `session_id/expires_at/limits`. يجب أن يظل بإمكان المستخدم متابعة الاستخدام المحلي حتى لو فشل الطلب (Offline).
- **`GET /api/v1/auth/me`:** يُستخدم عند الإقلاع/الاستئناف للتحقق من صلاحية التوكن وتحديث `UserData` أو بيانات جلسة الزائر. لا يعطّل الإقلاع إذا كان الجهاز Offline.
- **تسجيل الخروج:** امسح التوكن المحلي وبيانات الجلسة وأوقف مزامنة ذلك المستخدم؛ أبقِ الفحوصات المحلية. أظهر تأكيدًا مناسبًا.

### الخطوة 5 — الملف الشخصي

- إضافة شاشة/نموذج تعديل ملف شخصي (مع الحفاظ على التصميم العام) لجلب `GET /api/v1/users/me` وتحديث `PUT /api/v1/users/me`:
  - `full_name`, `email`, `farming_type` (كلها اختيارية؛ أرسل فقط المتغير).
  - بعد النجاح حدّث `UserData` المخزّن.
  - عالج `409 EMAIL_ALREADY_REGISTERED`, `422 VALIDATION_ERROR`, `422 INVALID_FARMING_TYPE`, `403 REGISTERED_ACCOUNT_REQUIRED` (للزوار).
- إظهار رسالة واضحة للزوار أن الملف الشخصي يتطلب حسابًا مسجلًا.
- عدم إظهار خيارات غير مدعومة (تغيير كلمة المرور/حذف الحساب) في هذه المرحلة.

### الخطوة 6 — سجل الفحص السحابي وترقية قاعدة البيانات المحلية

- ترقية مخطط SQLite (`database_service_io.dart` و`database_service_web.dart`) إلى إصدار جديد مع حقول:
  - `client_scan_id TEXT` (UUID ثابت يُنشأ مرة واحدة عند حفظ الفحص محليًا)
  - `cloud_id INTEGER NULL`
  - `sync_status TEXT` (`local_only` / `pending` / `synced` / `failed`)
  - `sync_attempts INTEGER`
  - `last_sync_error TEXT`
  - `sync_user_id INTEGER NULL` لفصل بيانات كل مستخدم
- الحفاظ على ترقية آمنة للإصدار 4 الحالي دون فقدان بيانات.
- الفحص الجديد للمستخدم المسجل: يُحفظ محليًا أولًا دائمًا (`local_only` أو `pending`)، ثم يُرفع اختياريًا إذا توفرت الشبكة والتوكن.
- فحص الزائر: يبقى `local_only` ولا يُرفع تلقائيًا. لا تُرفع فحوصات زائر قديم تلقائيًا عند التسجيل دون موافقة صريحة (إن رغب المنتج لاحقًا).
- التصدير إلى API: `POST /api/v1/scans` مع `crop_name`, `disease_name`, `confidence`, `image_path` (مرجع نصي فقط دون رفع الصورة)، و`diagnosis_result` يحتوي `client_scan_id`, `disease_id`, `top_predictions` (حتى 3), `local_created_at`.
- عند نجاح `201`: احفظ `data.id` في `cloud_id` واضبط `sync_status='synced'`.
- الحذف: عند حذف فحص متزامن احذفه محليًا ثم اطلب `DELETE /api/v1/scans/{cloud_id}`؛ اعتبر `404 SCAN_NOT_FOUND` نجاحًا (محذوف مسبقًا).
- الجلب: `GET /api/v1/scans` مع Pagination (`limit`/`offset`) ودمج غير مدمّر مع السجل المحلي دون تكرار، مع الحفاظ على الصور والبيانات المحلية.
- الحساب الخادمي يعيّن `created_at`؛ احفظ التوقيت المحلي داخل `diagnosis_result` للمصالحة والعرض المحلي.

### الخطوة 7 — منع التكرار والمزامنة الآمنة

- توليد `client_scan_id` (UUID) ثابت عند الحفظ المحلي، وإرساله دائمًا داخل `diagnosis_result`.
- رفع واحد فقط لكل فحص في أي وقت (One in-flight upload per scan) — قفل/طابور متسلسل لكل مستخدم.
- لا تُعلَّم الفحوصات `synced` إلا بعد استجابة `201` مؤكدة.
- عند timeout أو فشل غامض بعد إرسال الطلب:
  - لا تعد الإرسال مباشرة.
  - نفّذ مصالحة عبر جلب صفحات `GET /api/v1/scans` والبحث عن عنصر يطابق `diagnosis_result.client_scan_id`؛ إن وُجد احفظ `id` واعتبره `synced`، وإلا أعد المحاولة مرة واحدة بنفس البيانات.
- معالجة الطابور من الأقدم للأحدث مع Backoff (مثلاً 2s/5s/15s/60s) لأخطاء الشبكة.
- توقف عن المزامنة عند `401`/`403` واطلب إعادة الدخول مع إبقاء العناصر المعلقة.
- لا تعد محاولة `422` دون إصلاح البيانات.
- عند تسجيل الخروج: أوقف المزامنة ولا ترفع بيانات مستخدم تحت حساب آخر؛ اربط العناصر بـ `sync_user_id`.
- لا تستخدم مزامنة متوازية لنفس المستخدم لتفادي سباق التكرار.
- **لا يوجد Idempotency على الخادم حاليًا**؛ هذا الحل كله من جهة العميل إلى أن تتم الموافقة على تحسين Backend.

### الخطوة 8 — المساعد الذكي

- ربط `AiAssistantScreen` بـ `POST /api/v1/assistant/chat` مع:
  - `message`
  - `language` حسب لغة التطبيق (`en` أو `ar`)
  - `context`: `crop`, `disease`, `disease_id`, `confidence`, و`top_predictions` (حتى 3)
  - `conversation_history` بحد أقصى 20 عنصرًا
- الحفاظ على المحتوى المحلي من `DiseaseInfo` ظاهرًا دائمًا/كـ Fallback.
- عند فشل الاتصال أو `timeout`/`429`/`5xx`: أظهر إشعارًا لطيفًا + زر إعادة المحاولة + الردود المحلية، دون فقدان نتيجة الفحص أو سجل المحادثة المهم.
- احترم `Retry-After` عند `429 RATE_LIMITED`، ومهلة 40 ثانية للاستقبال.
- عالج `413 REQUEST_TOO_LARGE` بتقليم التاريخ/الرسالة، و`422 VALIDATION_ERROR` برسالة عامة دون إظهار تفاصيل تقنية.
- لا تدّعِ أن الخادم حلل الصورة؛ الصياغة تبقى «نتيجة أولية / Model Match Score».

### الخطوة 9 — معالجة الشبكة والتوكن المنتهي والأخطاء

مصفوفة السلوك المقترحة:

| الحالة | سلوك التطبيق |
|---|---|
| لا إنترنت / DNS / SocketException / Timeout | وضع Offline غير معطل: الفحص والسجل والأدلة تعمل؛ الرسالة «لا يوجد اتصال بالإنترنت» مع إعادة المحاولة |
| Backend متوقف / 5xx | نفس سلوك Offline مع رسالة «الخدمة غير متاحة مؤقتًا» |
| `401 TOKEN_EXPIRED` / `INVALID_TOKEN` / `NOT_AUTHENTICATED` | امسح التوكن، أوقف المزامنة، أظهر رسالة انتهاء الجلسة، أعد التوجيه لتسجيل الدخول أو الزائر/Offline |
| `403 ACCOUNT_DISABLED` | امسح التوكن وأظهر «الحساب معطل» |
| `403 REGISTERED_ACCOUNT_REQUIRED` | أظهر أن الميزة تتطلب حسابًا مسجلًا واعرض التسجيل |
| `401 INVALID_CREDENTIALS` | «البريد الإلكتروني أو كلمة المرور غير صحيحة» (رسالة عامة) |
| `409 EMAIL_ALREADY_REGISTERED` | «هذا البريد مسجل بالفعل» وربط الحقل |
| `422 VALIDATION_ERROR` | استخدم `error.details` لربط الأخطاء بالحقول حيث أمكن مع رسالة عربية/إنجليزية واضحة |
| `422 INVALID_FARMING_TYPE` | «نوع الزراعة المختار غير مدعوم حاليًا» |
| `429 RATE_LIMITED` | انتظر `Retry-After` (أو مدة افتراضية) ثم اسمح بإعادة المحاولة |
| `413 REQUEST_TOO_LARGE` | قلّل حجم الطلب/التاريخ ثم أعد المحاولة |
| `404 SCAN_NOT_FOUND` | اعتبره محذوفًا في المصالحة/الحذف ولا تعرض خطأً للمستخدم |
| `404 NOT_FOUND` / `405 METHOD_NOT_ALLOWED` | خطأ تطويري عام، سجّل داخليًا دون إظهار تفاصيل للمستخدم |

- يجب ألا تظهر أي Stack Traces أو رسائل Python/HTTP خام للمستخدم.
- يجب أن تبقى كل العمليات المحلية (TFLite، SQLite، الأدلة) مستقلة تمامًا عن أي من هذه الحالات.

### الخطوة 10 — رسائل الخطأ بالعربية والإنجليزية

- إنشاء طبقة ترجمة أخطاء (Map) حسب `error.code` واللغة الحالية `isAr`، تشمل على الأقل:
  - `INVALID_CREDENTIALS`: «البريد الإلكتروني أو كلمة المرور غير صحيحة» / "Invalid email or password."
  - `EMAIL_ALREADY_REGISTERED`: «هذا البريد الإلكتروني مسجل بالفعل» / "This email is already registered."
  - `INVALID_FARMING_TYPE`: «نوع الزراعة المختار غير مدعوم حاليًا» / "The selected farming type is not available."
  - `VALIDATION_ERROR`: «يرجى التحقق من البيانات المدخلة» / "Please check the entered data."
  - `TOKEN_EXPIRED`: «انتهت صلاحية الجلسة، يرجى تسجيل الدخول مجددًا» / "Your session has expired. Please sign in again."
  - `ACCOUNT_DISABLED`: «هذا الحساب معطل» / "This account is disabled."
  - `REGISTERED_ACCOUNT_REQUIRED`: «هذه الميزة تتطلب حسابًا مسجلًا» / "This feature requires a registered account."
  - `RATE_LIMITED`: «طلبات كثيرة جدًا، يرجى المحاولة بعد قليل» / "Too many requests. Please try again shortly."
  - `REQUEST_TOO_LARGE`: «الطلب كبير جدًا» / "The request is too large."
  - offline/timeout: «تعذر الاتصال بالخدمة، تحقق من الإنترنت» / "Could not connect. Check your internet connection."
- الاحتفاظ باللغة المختارة في التطبيق (`en/ar`) وتطبيقها على كل الرسائل الجديدة.

### الخطوة 11 — الاختبار والتحقق (بعد الموافقة والتنفيذ)

- اختبارات وحدة لعميل API وفك التغليف وترجمة الأخطاء.
- اختبارات Widget لشاشات الدخول/التسجيل/الملف الشخصي والرسائل.
- اختبارات تكامل محلية مع Backend يعمل على SQLite مؤقتة:
  - تسجيل/دخول/زائر/`auth/me`/`logout`
  - رفع فحص ثم جلبه ثم حذفه ومنع التكرار عند إعادة المحاولة
  - رفض الزائر لـ `/users/me` و`/scans`
  - انتهاء التوكن (توكن منتهي/غير صالح) وسلوك Offline
  - المساعد ذو السياق والردود والـ Fallback
- اختبار حقيقي على Android Emulator (`http://10.0.2.2:8000`) وعلى جهاز حقيقي (`http://<LAN-IP>:8000` مع التحقق من IP الحالي وقتها).
- اختبار أن الفحص المحلي TFLite والسجل والأدلة تعمل وحدها مع إيقاف الشبكة/الـ Backend.
- إعادة تشغيل اختبارات Backend للتأكد من بقائها 120 ناجحة دون كسر العقد.

---

## 7. الوضع الحالي للـ Workspace والملفات

- **ملفات جديدة غير متتبعة فقط:** `mobile_app/` وهذه الوثيقة `backend/docs/PHASE_4_INTEGRATION_PLAN.md`.
- **ملفات متتبعة معدلة:** لا شيء. كود `backend/` الحالي لم يتغير.
- **الفروع:** لم يتغير أي فرع؛ لا commit ولا push.
- **النسخة الاحتياطية:** موجودة في `C:\Users\MAHDI\Documents\Backups\plant_health_pre_phase4_20261216-195218`.

---

## 8. نتائج الاختبارات

### 8.1 اختبارات Backend

- الأمر (من مجلد `backend/`):
  `$env:PYTHONIOENCODING='utf-8'; .\.venv\Scripts\python.exe -m pytest -q`
- النتيجة: **120 passed, 1 warning in 22.49s**
- التحذير: `StarletteDeprecationWarning` حول `httpx` مع `starlette.testclient` (تحذير مكتبة وليس فشلًا، ولم يُعدَّل شيء).

### 8.2 فحص Flutter

- **Flutter SDK:** غير مثبت (`flutter` غير موجود في PATH ولا في المسارات الشائعة مثل `C:\flutter`, `%LOCALAPPDATA%\flutter`, `%USERPROFILE%\flutter`).
- **Dart:** غير مثبت.
- **Java / Android SDK / adb:** غير مثبتة.
- لذلك **لم يتم تشغيل**:
  - `flutter pub get`
  - `flutter analyze`
  - `flutter test`
- لا يمكن الجزم بنتيجة الفحص أو الاختبارات حتى تثبيت البيئة وتشغيلها.

### 8.3 ملاحظة مهمة: اختبارات Flutter الموجودة تبدو متأخرة عن الكود (قائمة في الفرع البعيد نفسه)

هذه الملاحظات ظهرت من الفحص الساكن، وهي **موجودة أصلًا في فرع `mobile-app`** ولم يسببها الاستيراد، ولم يتم تعديل أي ملف Flutter:

- `test/app_localizations_test.dart` يستخدم `AppLanguage.bangla` و`AppLanguage.urdu`، بينما `AppLanguage` الحالي في `language_service.dart` يحتوي فقط `english` و`arabic`؛ غالبًا سيفشل الترجمة/التحليل.
- `test/language_button_test.dart` يتوقع أيقونة `Icons.language_rounded` واختيار اللغة `bn` من قائمة منسدلة، بينما الواجهة الحالية تبدّل اللغة من الإعدادات/شاشة الدخول وتعرض `en/ar` فقط.
- `test/ui_interaction_smoke_test.dart` و`test/widget_test.dart` يتوقعان عناوين وأيقونات قديمة مثل `Multi-Crop`, `Disease Detector`, `Scan with Camera`, `Upload from Gallery`, وتبويب `Stats` بأيقونة `bar_chart`، بينما الشاشة الحالية تستخدم `Scan Plant Leaf` وتبويبات `Home/History/Crops/Settings`.
- هذا يعني أن أول عمل بعد تثبيت Flutter SDK هو تشغيل الاختبارات وتحديد الفشل القائم مسبقًا قبل بدء أي تكامل.

### 8.4 الشبكة

- تم التحقق من IP الجهاز الحالي: **`192.168.1.2`** عبر واجهة Wi-Fi، والبوابة `192.168.1.1`.
- لم يتم تشغيل Backend فعليًا للاختبار من جهاز/محاكي في هذه المرحلة (لا يوجد جهاز/محاكي/Flutter SDK).
- العناوين المطلوبة عند الاختبار الفعلي:
  - Emulator: `http://10.0.2.2:8000`
  - Physical device: `http://192.168.1.2:8000` (مع إعادة التحقق من IP وقت التشغيل؛ قد يتغير DHCP)

---

## 9. التعارضات والقيود الحالية

1. **لا تعارضات استيراد:** لم يكن هناك مجلد Flutter محلي، وتم الاستيراد دون overwrite لأي ملف قائم.
2. **الـ Backend الحالي سليم:** لم يُستورد Backend الزميل ولم يُعدَّل أي ملف متتبع في `backend/`.
3. **عدم توفر Flutter SDK:** يحجب التحقق العملي من `pub get`/`analyze`/tests والتشغيل الفعلي.
4. **اختبارات Flutter قائمة متأخرة عن الواجهة في المستودع البعيد:** تحتاج معالجة منفصلة بعد الموافقة وليس ضمن الاستيراد.
5. **أمان المصادقة المحلية الحالية:** كلمات المرور نص صريح في SharedPreferences — يجب إزالتها عند تنفيذ المرحلة 5.
6. **فجوة أنواع الزراعة:** 4 قيم في الواجهة مقابل `mixed_crops` فقط في الخادم.
7. **حدود الـ Backend المنتجية:** لا Idempotency للفحوصات، لا refresh token/إبطال، لا قائمة أنواع زراعة، لا استعادة كلمة مرور/تحقق بريد، مزود AI = mock، PostgreSQL غير مختبر فعليًا، لا Rate Limit على `/scans`.
8. **إعداد Android الحالي:** إذن INTERNET غير موجود في manifest الرئيسي، ولا إعداد cleartext تطويري بعد؛ مطلوب قبل اختبار الاتصال الفعلي.
9. **عدم تنفيذ أي تكامل فعلي:** هذه الوثيقة تخطيط فقط، ولم تُضف أي حزم أو تعديلات كود Flutter/Backend.

---

## 10. التوصيات والخطوات التالية (بانتظار الموافقة)

1. **الموافقة على هذه الخطة** قبل بدء المرحلة 5.
2. تثبيت **Flutter SDK + Android SDK + JDK** على الأقل لتشغيل خط الأساس: `flutter pub get`, `flutter analyze`, `flutter test` وتسجيل الفشل القائم مسبقًا.
3. الموافقة على الاعتماديات الجديدة: `http` (أو `dio`)، `flutter_secure_storage`، وحسب الحاجة `uuid`/`connectivity_plus`.
4. الموافقة على نطاق تعديلات Flutter في المرحلة 5:
   - إضافة طبقة API وتخزين آمن واستبدال المصادقة المحلية غير الآمنة.
   - إضافة شاشة/نموذج الملف الشخصي.
   - ترقية SQLite لمزامنة الفحوصات ومنع التكرار.
   - ربط المساعد الذكي مع الحفاظ على البديل المحلي.
   - إضافة إذن INTERNET وإعدادات تطوير الشبكة.
   - إصلاح الاختبارات المتأخرة عن الواجهة.
5. قرار حول **فجوة أنواع الزراعة**:
   - مؤقتًا: الاكتفاء بـ `mixed_crops` في التسجيل/الملف الشخصي دون تعديل Backend، أو
   - الموافقة على إضافة `GET /api/v1/farming-types` في مرحلة Backend منفصلة.
6. قرار حول تحسينات Backend الاختيارية لاحقًا (Idempotency للفحوصات، Refresh Token، Rate Limit على `/scans`، PostgreSQL حقيقي) — كلها تتطلب موافقة منفصلة ولا تُنفَّذ تلقائيًا.
7. عدم عمل commit/push إلا بعد المراجعة والموافقة الصريحة.

**الحالة النهائية للمرحلة 4:** تم الاستيراد الآمن والفحص وإعداد خطة التكامل والتحقق من نجاح اختبارات Backend (120). **متوقف بانتظار الموافقة قبل المرحلة 5، ولم يتم تنفيذ أي تكامل API فعلي.**
