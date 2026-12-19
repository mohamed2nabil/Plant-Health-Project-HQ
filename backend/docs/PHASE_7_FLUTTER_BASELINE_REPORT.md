# Phase 7 - Flutter / Android Baseline Verification Report

**Date:** 2026-12-17
**Branch:** `feature/flutter-backend-integration`
**Phase 6 checkpoint (HEAD):** `6c978cc7e2d1d656eac3213edc3f3fe6a17bc344` (preserved)
**Backup branch:** `backup/phase6-supabase-integration` (preserved at the same commit)

**Phase 7 status:** **Completed** for the Windows toolchain setup, Flutter analyze/tests, debug APK build, and physical-device smoke/runtime verification. Remaining feature-level manual checks are listed in §8; no unverified behavior is claimed as verified.

> Phase 7 changes were **not committed or pushed**. Phase 8 was not started.

---

## 1. Summary of results

| Check | Result |
|---|---|
| Flutter toolchain health | PASS - Flutter `3.47.9` / Dart `3.13.7`, Android SDK 36, Build-Tools 36.0.0, Java 17, licenses accepted |
| Dependency resolution | PASS - `flutter pub get` succeeds; original `pubspec.lock` unchanged |
| `flutter analyze` | PASS - `No issues found!` (exit `0`) |
| `flutter test` | PASS - **49 passed, 1 skipped** (expected Windows TFLite DLL skip) |
| Debug APK build | PASS - `app-debug.apk` built (exit `0`, 204.08 MB) |
| Physical device install/launch | PASS - installed and launched on realme RMX3760 (Android 15 / API 35 / arm64-v8a) |
| Device UI / navigation / language | PASS - login, dashboard, History, Crops, Settings, English/Arabic RTL, persistence verified |
| Device camera initialization | PASS - permission granted; camera device 0 opened by the app |
| Device gallery picker | PASS - system photo picker opened and returned/cancelled cleanly |
| Device offline inference + SQLite | PASS - TFLite inference ran on a synthetic test image; result rendered; row saved to local SQLite and shown in History |
| Backend isolated regression | PASS - **120 passed, 1 warning** (exit `0`); backend source/tests unchanged |
| Phase 6 checkpoint / backup / model / lockfile | PASS - all intact; see §7 |

---

## 2. Environment verified

Full setup details are in `backend/docs/PHASE_7_FLUTTER_ENVIRONMENT_SETUP.md`.

- Flutter `3.47.9` at `C:\Users\MAHDI\dev\flutter` (Framework `c197ca5199`, Engine `89c39edfdf`, Dart `3.13.7`, DevTools `2.60.0`).
- Microsoft Build of OpenJDK `17.0.21.1+2` at `C:\Users\MAHDI\dev\jdk-17`.
- Android SDK at `C:\Users\MAHDI\AppData\Local\Android\Sdk`:
  - command-line tools `24.0`
  - platform-tools `37.0.3`
  - platforms `android-36`, `android-35`, `android-34`
  - build-tools `36.0.0`
  - NDK `28.2.13676358` (complete reinstall during Phase 7; see §5)
  - CMake `3.22.1`
- Project `pubspec.lock` SHA-256: `e61e6ee2a42a66b78ec53775f7f798cb101c8eb04085e336b0b21aa632891303` (matches Phase 6 checkpoint `HEAD:mobile_app/pubspec.lock`).
- TFLite model asset `mobile_app/assets/models/efficientnet_b0_20261121_130717.tflite`:
  - size `17,535,648` bytes
  - SHA-256 `02fa0abebfb40d9264e07168a784e99741d59b790b2d46239b36b469500bd8cf`
  - labels asset `mobile_app/assets/labels/labels.txt` unchanged.

---

## 3. Flutter static analysis and automated tests

### Commands

Run from `C:\Users\MAHDI\Documents\Default Project\mobile_app` with user-scope Java/Android/Flutter environment variables applied, using `--no-version-check`:

```powershell
flutter --no-version-check pub get
flutter --no-version-check analyze
flutter --no-version-check test --reporter expanded
flutter --no-version-check build apk --debug
```

### Results

- `flutter --no-version-check pub get`: succeeded; no `pubspec.lock` changes.
- `flutter --no-version-check analyze`: `No issues found! (ran in 58.2s)`, exit code `0`.
- `flutter --no-version-check test --reporter expanded`: **`+49 ~1: All tests passed!`**, exit code `0` (about 13 seconds).
- The one intentional skip is `test/ml_service_test.dart` ("packaged TFLite model has the expected inference contract"):
  - Reason: `The Windows Flutter SDK does not bundle the TensorFlow Lite DLL.`
  - Host Windows TFLite inference is therefore **not** claimed as verified. On-device Android inference was verified separately in §6.5.

### Baseline test and layout fixes made

The imported Flutter tests were documented as stale in `backend/docs/PHASE_4_INTEGRATION_PLAN.md` §8.3. They were updated to the current English/Arabic Figma-aligned UI contract without skipping, deleting, or weakening assertions:

- `test/app_localizations_test.dart`: aligned expectations to the current localization content.
- `test/language_button_test.dart`: added provider/AuthService guest-mode harness setup; retains persistence, RTL, locale, and Settings-title assertions; scrolls the lazy `ListView` back to the top before checking the Settings header after `ensureVisible` scrolled to the language controls.
- `test/widget_test.dart` and `test/ui_interaction_smoke_test.dart`: provider/guest-mode harness setup, current UI strings, 500 ms pump for Flutter 3.47's 450 ms Material page transition, outer scrollable selection, and explicit pumps after the gallery snackbar instead of `pumpAndSettle` (which would wait forever on the camera initialization progress indicator in tests).

Minimal non-visual lint and responsiveness fixes (no Figma restyling or behavior changes):

- `lib/screens/camera_screen.dart`, `history_screen.dart`, `login_screen.dart`, `register_screen.dart`, `splash_screen.dart`: non-visual lint fixes.
- `lib/screens/home_screen.dart`: responsive `Flexible`/`Expanded` constraints with single-line ellipsis for section headers and crop cards to prevent narrow-width overflows.
- `lib/screens/settings_screen.dart`: `Material` wrapper for ink-safe `ListTile` cards; `Expanded` header text for language/privacy rows.
- `lib/screens/history_screen.dart`: `Expanded` header title with ellipsis and preserved gap before the scan-count badge.
- `lib/screens/browse_diseases_screen.dart`: wrapped crop card title/subtitle `Column` in `Flexible` with single-line ellipsis to remove a 20 px vertical overflow at 360dp.
- No `pubspec.yaml` / `pubspec.lock` dependency changes; no UI copy or localization contract changes (English and Arabic remain the supported app languages).

---

## 4. Debug APK build

**Result:** PASS (`flutter --no-version-check build apk --debug`, exit code `0`, 151.0s on the successful run).

- Path: `mobile_app/build/app/outputs/flutter-apk/app-debug.apk`
- Size: `213,989,923` bytes (~204.08 MB)
- SHA-256: `4f4fdc9adae0c4333e4244ed09d13d53208fa637131a08ecd1f29512fb7b4250`

APK content spot checks (ZIP entries and extracted asset check):

- `assets/flutter_assets/assets/models/efficientnet_b0_20261121_130717.tflite` present:
  - size `17,535,648` bytes
  - SHA-256 `02fa0abebfb40d9264e07168a784e99741d59b790b2d46239b36b469500bd8cf` (matches original)
- `assets/flutter_assets/assets/labels/labels.txt` present.
- Native libraries present for `arm64-v8a`, `armeabi-v7a`, and `x86_64`, including `libflutter.so`, `libtensorflowlite_jni.so`, and `libtensorflowlite_gpu_jni.so`.

### Build warnings (no project dependency changes made)

1. Flutter warns that support for Kotlin `2.2.20` will be dropped in the future and recommends `2.3.20`. Kept `2.2.20` to avoid an unnecessary baseline upgrade.
2. Android SDK XML version warning: command-line tools understand SDK XML up to version 3 while newer build tooling emits version 4. Warning only; build succeeded.
3. Gradle auto-installed `platforms;android-35`, `platforms;android-34`, and `cmake;3.22.1` into the local Android SDK under the already user-approved local license acceptance.

---

## 5. Issue encountered: incomplete NDK installation

The first APK build failed after ~20m55s in `:jni:configureCMakeDebug[arm64-v8a]`. Clang could not link a test program because NDK runtime/sysroot files were missing (`crtbegin_dynamic.o`, `libatomic`, `libm`, `libclang_rt.builtins-aarch64-android.a`, `libunwind.a`, `libdl`, `libc`).

Diagnosis: the initially installed `ndk/28.2.13676358` directory was only ~1.1 GB / 1,742 files, with `toolchains\llvm\prebuilt\windows-x86_64\sysroot` and `lib\clang\19` empty, even though `android.exe sdk list` showed the package as installed. Disk space was not the issue (~30 GB free).

Resolution:

1. Removed the incomplete `ndk\28.2.13676358` directory.
2. Reinstalled the exact same NDK version via `android.exe sdk install "ndk;28.2.13676358"` (downloaded 713.5 MB archive, unzipped 2.1 GB, exit `0`).
3. Verified complete install: 7,673 files / ~2,173 MB; `sysroot` 4,415 files; `lib\clang` 444 files; required `.o`/`.a` files present.
4. Re-ran `flutter --no-version-check build apk --debug`: succeeded (151.0s, exit `0`).

No Gradle/NDK version change was required. Details and commands are in `PHASE_7_FLUTTER_ENVIRONMENT_SETUP.md` §7.

---

## 6. Physical-device runtime verification

**Device:** user-provided physical **realme RMX3760**, **Android 15 (API 35)**, **arm64-v8a**. No emulator was installed or used.

**Install:** `adb -s <device> install -r mobile_app/build/app/outputs/flutter-apk/app-debug.apk` -> `Success`.

No `FATAL EXCEPTION` or `E/flutter` errors appeared in `adb logcat` during the checks below. Screenshots/UI dumps used for verification were stored only in the temporary OpenCode directory, not in the repository.

### 6.1 Launch and login screen

- Launched `com.example.multi_crop_disease_detector/.MainActivity`; process alive; `topResumedActivity` was the app's `MainActivity`.
- Login screen rendered correctly in English (logo, Email/Password fields, Sign In, Create Account, Continue as Guest).

### 6.2 Guest mode, dashboard, and bottom navigation

- Tapped **Continue as Guest** -> dashboard rendered with **Plant Health**, **Offline Ready**, Scan/Gallery actions, Supported Crops cards, and bottom navigation.
- Tapped each bottom navigation destination:
  - **History**: rendered empty state `No Saved Scans Yet`, `0 scans`.
  - **Crops**: rendered `Explore Crops`, 4 supported crop cards (Tomato, Potato, Bell Pepper, Grape), and common leaf conditions list.
  - **Settings**: rendered `Profile & Settings`, Guest Mode, Language controls, Supported Crops, On-Device AI Model `Active`, Privacy & AI Limitations.
- No layout overflow or crash observed on device (720x1600 screen).

### 6.3 Language switching (English <-> Arabic/RTL)

- On Settings, tapped **العربية (RTL)**:
  - UI switched to RTL layout and Arabic labels (Settings title `الملف الشخصي والإعدادات`, Arabic navigation labels).
  - `shared_prefs/FlutterSharedPreferences.xml` stored `flutter.selected_language` = `ar`.
- Switched back to **English (LTR)**:
  - UI returned to English layout/title.
  - `flutter.selected_language` = `en`.
- No errors logged during either transition.

### 6.4 Camera permission and camera initialization

- Tapped the scan/gallery scanner flow -> Android camera runtime permission dialog appeared:
  `Allow Multi-Crop Disease Detector to take pictures and record video?`
- Granted **While using the app**.
- `dumpsys package` confirmed `android.permission.CAMERA: granted=true`.
- `dumpsys media.camera` showed the app as an active camera client on device 0:
  `Client Package Name: com.example.multi_crop_disease_detector`, `Device status: ACTIVE`.
- `Scan Plant Leaf` scanner UI rendered (crop type selector, etc.); no camera errors in logcat.
- Returned to Home via system Back.

> Note: Camera preview initialization was verified, but taking an actual `takePicture()` photo of a real leaf was not performed in Phase 7.

### 6.5 Gallery picker, offline TFLite inference, and SQLite history

- From Home tapped **Choose from Gallery**:
  - Opened scanner in picker mode and showed the snackbar `Please select the fruit or vegetable type first` (matches app logic: crop type must be selected before gallery pick).
- Selected **Grape** in the crop selector:
  - System photo picker (`com.google.android.photopicker/.PhotopickerGetContentActivity`) opened with no errors.
- Cancelled the picker with Back -> app resumed cleanly (no errors).
- For an on-device inference/SQLite smoke test:
  - Generated a synthetic 512x512 green leaf-shaped JPEG on the host, pushed it to `/sdcard/Pictures/phase7_synthetic_leaf.jpg`, and triggered a media scan.
  - Entered gallery mode again, selected **Grape**, opened the system photo picker, selected the newest thumbnail (`Selected Photo taken on Dec 17, 2026 4:01 PM`), and tapped **Done**.
  - App returned to `MainActivity` (process alive) and rendered the **Scan Result** screen with the synthetic image and top predictions:
    - Result: `Invalid Image`, crop label `General`, model match score `0.01`
    - Top predictions included `Invalid 0.01`, `Grape · healthy 0.01`, `Grape · Esca (Black Measles) 0.01`
    - This confirms the TFLite interpreter loaded the packaged model and completed an on-device inference pass. Because the test image was synthetic/non-photographic, the low-confidence `Invalid` result is expected and is **not** a validation of real-leaf disease classification accuracy.
  - Pulled the app's local SQLite database (`databases/scan_history.db`, 28,672 bytes):
    - `pragma integrity_check` = `ok`
    - table `scans` contained 1 row: `crop_name=Grape`, `disease_name=Invalid`, `disease_id=invalid`, `confidence≈0.0145957`, `timestamp=2026-12-17T16:03:52.428551`, image path under app captures directory and JPEG bytes stored locally.
  - Opened **History** tab: showed `1 scan` and the saved row (`General · Invalid Image`, date/time, thumbnail).
- Cleanup after verification:
  - `adb shell pm clear com.example.multi_crop_disease_detector` succeeded (cleared test scan, guest session, and test preferences).
  - Removed `/sdcard/Pictures/phase7_synthetic_leaf.jpg`, temporary UI dump XMLs, and host temp synthetic image.
  - Debug app package remains installed on the device.

### 6.6 What was NOT verified on device

Not claimed as verified:

- Real-leaf camera capture (`takePicture`) and classification accuracy/confidence on real plant photos.
- PDF export/share from the result screen.
- Real-account login/registration (no real credentials were used; guest mode only).
- History delete/filter/search interactions, statistics charts, disease detail pages, app restart/persistence across cold start.
- Explicit airplane-mode / network-disabled operation (device connectivity was not toggled; however no backend/cloud integration exists in `mobile_app` and inference/history used local assets and local SQLite).
- Devices/Android versions other than the tested realme RMX3760 on Android 15 (API 35).
- Host Windows TFLite inference (intentionally skipped; see §3).

---

## 7. Backend regression and boundary checks

### Backend isolated regression

Run from `C:\Users\MAHDI\Documents\Default Project\backend` using the existing venv:

```powershell
.\.venv\Scripts\python.exe -m pytest -q
```

Result: **`120 passed, 1 warning in 42.13s`**, exit code `0`.

The single warning is pre-existing:
`StarletteDeprecationWarning: Using httpx with starlette.testclient is deprecated; install httpx2 instead.`

### Backend state preserved

- Backend source and tests were not modified during Phase 7 (only new docs were added under `backend/docs/`).
- `backend/plant_health.db` SHA-256 remained `e097bf9d4a9bcaac92a3421790ef34e02bcd729e233a601c2e7859edfc5d7a2f`; `pragma integrity_check` = `ok`.
- `backend/.env` was not printed or modified.
- No remote Supabase changes were made.
- No Flutter-to-FastAPI/cloud integration, HTTP/API client, or direct Flutter-to-Supabase connection was added.

### Repository / checkpoint state

- Current branch: `feature/flutter-backend-integration`.
- `HEAD` and `backup/phase6-supabase-integration` both remain `6c978cc7e2d1d656eac3213edc3f3fe6a17bc344`.
- Phase 6 backup at `C:\Users\MAHDI\Documents\Backups\phase6_checkpoint_20261216-223037` remains untouched (not modified in Phase 7).
- Original TFLite model and labels files unchanged (model hash matches before/after APK build and inside APK).
- No Phase 7 commit or push.
- Phase 8 not started.
- Uncommitted Phase 7 working-tree changes consist of:
  - modified Flutter lib screens listed in §3,
  - modified Flutter tests listed in §3,
  - new docs `backend/docs/PHASE_7_FLUTTER_ENVIRONMENT_SETUP.md` and `backend/docs/PHASE_7_FLUTTER_BASELINE_REPORT.md`.
  - Tooling-generated desktop plugin registrant line-ending-only diffs were restored with `git restore`; they are no longer in the working tree.

---

## 8. Remaining manual device test checklist (for feature acceptance)

Recommended manual checks on a physical device with a real leaf photo/plant for full feature sign-off:

1. Launch app, choose **Continue as Guest**, verify dashboard and bottom navigation.
2. On Settings, switch English <-> العربية and confirm RTL layout and persistence after app restart.
3. Tap **Scan Plant Leaf**, select a supported crop (Tomato, Potato, Bell Pepper, or Grape), allow camera permission, verify live preview, and capture a real leaf photo.
4. Verify the Result screen shows a plausible prediction, confidence, top predictions, and the captured image.
5. Repeat via **Choose from Gallery** with a real leaf image for a supported crop.
6. Open **History** and verify the saved scans, thumbnail, delete action, and filters/search.
7. Verify **Crops** disease library details and **Settings** offline model status.
8. Export/share a PDF report from a result (if in scope) and verify it opens correctly.
9. Toggle airplane mode and repeat steps 3-6 to confirm offline operation explicitly.
10. Confirm no crashes/overflow dialogs on the target screen size and Android version.
