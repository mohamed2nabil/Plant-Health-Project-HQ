# Phase 7 - Flutter / Android Environment Setup (Windows)

**Date:** 2026-12-17
**Branch:** `feature/flutter-backend-integration`
**Phase 6 checkpoint:** `6c978cc7e2d1d656eac3213edc3f3fe6a17bc344` (preserved)
**Backup branch:** `backup/phase6-supabase-integration` (preserved)

> This document records the local Windows toolchain setup used to verify the existing `mobile_app/` Flutter project. No backend, Supabase, AI model, or Figma-aligned UI design changes were made as part of the environment setup.

---

## 1. Scope and constraints

- Phase 7 only: configure the Windows Flutter/Android toolchain, verify the offline Flutter baseline, build a debug APK, and verify the app on a physical Android device (realme RMX3760, Android 15/API 35, arm64-v8a).
- No Flutter-to-FastAPI/cloud integration, HTTP/API client, or direct Flutter-to-Supabase connection was added.
- Remote Supabase was not modified.
- The packaged TFLite model and labels were not replaced or modified.
- The English/Arabic Figma-aligned UI design and localization contract were preserved. Only non-visual lint fixes and responsive layout constraints (to prevent overflows at narrow widths) were applied.
- No emulator was installed. Runtime verification was performed on the user-provided physical Android device (see `PHASE_7_FLUTTER_BASELINE_REPORT.md` for exactly what was and was not verified).
- No Phase 7 changes were committed or pushed. Phase 8 was not started.
- No real credentials, secrets, tokens, hashes, or complete `DATABASE_URL` values were printed or written to repository files.

---

## 2. Host and preflight

| Item | Value |
|---|---|
| OS | Windows 10.0.19045 x64 |
| Host shell | PowerShell |
| Free disk on `C:` at preflight | ~46.76 GB |
| Process privileges | Standard user (not administrator) |
| Virtualization firmware | Enabled, but `HypervisorPresent=False` |
| Existing physical Android device | None detected at preflight |
| Project directory | `C:\Users\MAHDI\Documents\Default Project` |
| Mobile app directory | `C:\Users\MAHDI\Documents\Default Project\mobile_app` |
| Backend directory | `C:\Users\MAHDI\Documents\Default Project\backend` |

### Existing project requirements inspected

- `mobile_app/pubspec.lock` requires Dart `>=3.12.0 <4.0.0` and Flutter `>=3.44.0`.
- Android project configuration:
  - Android Gradle Plugin: `9.0.1`
  - Kotlin: `2.2.20`
  - Gradle wrapper: `9.6.1`
  - Java: 17
  - `compileSdk` / `targetSdk`: 36
  - `minSdk`: 24
  - NDK: `28.2.13676358`
- Model asset: `mobile_app/assets/models/efficientnet_b0_20261121_130717.tflite`
  - Size: `17,535,648` bytes
  - SHA-256: `02fa0abebfb40d9264e07168a784e99741d59b790b2d46239b36b469500bd8cf`
  - Labels: `mobile_app/assets/labels/labels.txt`
- No model, label, or dependency replacement was performed.

---

## 3. Installed toolchain

### Flutter and Dart

| Item | Value |
|---|---|
| Flutter SDK | `3.47.9` (stable channel) |
| Flutter location | `C:\Users\MAHDI\dev\flutter` |
| Framework revision | `c197ca5199` (2026-10-29) |
| Engine revision | `89c39edfdf` |
| Dart SDK | `3.13.7` |
| DevTools | `2.60.0` |
| Archive SHA-256 | `d8e2b5977e09082c6440f89dc1aa887b94c8fbcc3b39222797046295a3f68a9e` |
| Previous Flutter SDK retained | `C:\Users\MAHDI\dev\flutter-3.44.0-old` (not used for final verification) |

Why Flutter 3.47.9: its pinned SDK dependencies match the original `pubspec.lock`, so no dependency downgrades or unnecessary major upgrades were required. Flutter 3.44.0 had been tried initially but did not match all locked SDK dependency versions.

### Java

| Item | Value |
|---|---|
| Distribution | Microsoft Build of OpenJDK |
| Version | `17.0.21.1+2` (LTS, 2026-11-17) |
| Location | `C:\Users\MAHDI\dev\jdk-17` |
| Archive SHA-256 | `364901796b376c427b4a0ff1caebc7ed37c0b055d6a1846b2e2258fc3b166683` |

### Android SDK

| Item | Value |
|---|---|
| SDK location | `C:\Users\MAHDI\AppData\Local\Android\Sdk` |
| Command-line tools | `24.0` |
| Platform tools | `37.0.3` |
| Platform | `android-36` (installed explicitly) |
| Build tools | `36.0.0` |
| CMake | `3.22.1` (installed by Gradle during the first build, using the already accepted local license) |
| NDK | `28.2.13676358` (reinstalled completely during Phase 7; see §7) |
| Emulator | Not installed (physical device planned) |
| Android licenses | Accepted locally with user approval via `android.exe sdk install` / license acceptance flow |

During the Gradle build, the Android Gradle Plugin also requested and installed supported compile platforms and CMake into the same local Android SDK, using the already accepted local licenses:
- `platforms;android-35` (revision 2)
- `platforms;android-34` (revision 3)
- `cmake;3.22.1`

No system-wide administrator changes or remote service changes were made.

`android.exe sdk install ...` from the command-line tools was used instead of the deprecated legacy `sdkmanager` wrapper.

### Environment variables (user scope)

Set for the current Windows user (not machine-wide, so no administrator elevation was needed):

- `JAVA_HOME=C:\Users\MAHDI\dev\jdk-17`
- `ANDROID_HOME=C:\Users\MAHDI\AppData\Local\Android\Sdk`
- `ANDROID_SDK_ROOT=C:\Users\MAHDI\AppData\Local\Android\Sdk`
- `FLUTTER_ROOT=C:\Users\MAHDI\dev\flutter`
- `PATH` entries for:
  - `C:\Users\MAHDI\dev\flutter\bin`
  - `C:\Users\MAHDI\dev\jdk-17\bin`
  - `C:\Users\MAHDI\AppData\Local\Android\Sdk\platform-tools`
  - `C:\Users\MAHDI\AppData\Local\Android\Sdk\cmdline-tools\latest\bin`
  - `C:\Users\MAHDI\AppData\Local\Android\Sdk\emulator`

### Commands used for verification

From `C:\Users\MAHDI\Documents\Default Project\mobile_app` with the above environment variables applied:

```powershell
flutter --no-version-check --version
flutter --no-version-check doctor -v
flutter --no-version-check devices
flutter --no-version-check pub get
flutter --no-version-check pub deps
flutter --no-version-check analyze
flutter --no-version-check test --reporter expanded
flutter --no-version-check build apk --debug
```

### `flutter doctor` result

- Flutter: healthy (`3.47.9`, Dart `3.13.7`).
- Android toolchain: healthy — Android SDK `36.0.0`, Build-Tools `36.0.0`, Java 17, all Android licenses accepted.
- Chrome: not installed (not required for Android work).
- Visual Studio: not installed (not required for Android work).

---

## 4. Dependency and Developer Mode notes

### Dependency resolution

- `flutter --no-version-check pub get` succeeded using Flutter 3.47.9.
- The original `mobile_app/pubspec.lock` was preserved unchanged (no diff against the Phase 6 checkpoint).
- `flutter pub deps` confirmed the existing expected package set, including:
  - `camera 0.12.2`
  - `image 4.13.1`
  - `image_picker 1.2.4`
  - `sqflite 2.4.6`
  - `tflite_flutter 0.12.1`
  - `provider 6.1.5+1`
  - `shared_preferences 2.5.6`
  - `printing 5.15.1`
  - `pdf 3.13.1`
  - `url_launcher 6.3.3`
  - `flutter_lints 6.0.0`
- `pubspec.lock` was not deleted, regenerated, downgraded, or upgraded.
- The generated Windows/Linux/macOS plugin registrant files showed only line-ending-related working-tree changes from tooling; they were not committed.

### Developer Mode / symlinks

- Windows Developer Mode was not enabled and symlink creation permissions remained restricted for the standard user.
- No administrator privilege, registry bypass, or security control bypass was attempted.
- Flutter 3.47.9 `pub get`, `analyze`, and tests completed without requiring symlink creation changes.
- Any remaining Developer Mode requirement for future tooling is documented as an environment note rather than bypassed.

---

## 5. Build warnings observed

These warnings appeared during `flutter build apk --debug`; none required changing project dependencies in Phase 7:

1. **Kotlin plugin version warning:** Flutter warns that support for the project's current Kotlin version (`2.2.20`) will be dropped in the future and recommends at least `2.3.20`. This was not changed to avoid an unnecessary upgrade of the Phase 6 baseline.
2. **Android SDK XML version warning:** Command-line tools recognize SDK XML up to version 3 while the installed build tooling produced version 4 XML. This is a tooling version mismatch warning, not a build failure.
3. **Gradle SDK component installation:** Gradle installed `android-35`, `android-34`, and CMake `3.22.1` into the local SDK for plugin modules, all covered by the user-approved local license acceptance.

With the complete NDK installation, `flutter --no-version-check build apk --debug` succeeded (`BUILD` exit code `0`). Output:
- Path: `mobile_app/build/app/outputs/flutter-apk/app-debug.apk`
- Size: `213,989,923` bytes (~204.08 MB)
- SHA-256: `4f4fdc9adae0c4333e4244ed09d13d53208fa637131a08ecd1f29512fb7b4250`

---

## 6. Boundaries and safety checks

- Phase 6 checkpoint `6c978cc7e2d1d656eac3213edc3f3fe6a17bc344` remained the repository HEAD.
- Backup branch `backup/phase6-supabase-integration` remained unchanged at the same commit.
- `backend/` source and tests remained unmodified.
- Backend isolated regression suite was run separately and verified (see `PHASE_7_FLUTTER_BASELINE_REPORT.md`).
- `backend/.env` was not printed or modified.
- The original TFLite model and labels assets were not replaced or modified; the model asset inside the built APK matched the original SHA-256.
- `mobile_app/pubspec.lock` remained unchanged (SHA-256 matched the Phase 6 checkpoint version).
- No emulator was installed.
- No Phase 7 commit or push was made.
- Phase 8 was not started.

---

## 7. Issue encountered and resolved: incomplete NDK installation

### Symptom

The first `flutter --no-version-check build apk --debug` attempt failed during Gradle task `:jni:configureCMakeDebug[arm64-v8a]` (after ~20m55s). CMake reported that the NDK's Clang compiler could not link a simple test program:

```text
ld.lld: error: cannot open crtbegin_dynamic.o: No such file or directory
ld.lld: error: unable to find library -latomic
ld.lld: error: unable to find library -lm
ld.lld: error: cannot open .../lib/clang/19/lib/linux/libclang_rt.builtins-aarch64-android.a: No such file or directory
ld.lld: error: unable to find library -l:libunwind.a
ld.lld: error: unable to find library -ldl
ld.lld: error: unable to find library -lc
```

### Diagnosis

The initially installed `ndk/28.2.13676358` directory was incomplete:
- Total extracted size was ~1.1 GB / 1,742 files (a complete NDK r28c is ~2.1 GB / thousands of files).
- `toolchains\llvm\prebuilt\windows-x86_64\sysroot` and `lib\clang\19` existed but were empty.
- The NDK package itself was listed as installed by `android.exe sdk list`, so the partial extraction was not obvious from the package list alone.
- Disk space on `C:` was not the cause (~30 GB free at the time).

### Resolution

1. Removed the incomplete `C:\Users\MAHDI\AppData\Local\Android\Sdk\ndk\28.2.13676358` directory.
2. Reinstalled the NDK using the SDK command-line tool:
   ```powershell
   android.exe sdk install "ndk;28.2.13676358"
   ```
   The tool downloaded `android-ndk-r28c-windows.zip` (713.5 MB) and unzipped 2.1 GB with exit code `0`.
3. Verified the reinstalled NDK: 7,673 files / 2,173 MB, with `sysroot` populated (4,415 files), `lib\clang` populated (444 files), and `crtbegin_dynamic.o` / `libclang_rt.builtins-aarch64-android.a` present.
4. Re-ran `flutter --no-version-check build apk --debug`; the build succeeded in 151.0s.

No project Gradle/NDK version changes were required for this issue.
