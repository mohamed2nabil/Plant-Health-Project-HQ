# Phase 7 - Deferred Tasks

**Created:** 2026-12-17
**Status:** Deferred beyond Phase 7; not required to close Phase 7.

> Preserve the existing Phase 6 deferred items in `PHASE_6_DEFERRED_TASKS.md` as well. The items below are specifically deferred from Phase 7 verification.

---

## 1. Remaining manual device tests

Phase 7 verified Windows toolchain setup, analysis, tests, debug APK build, and a physical-device smoke test (launch, navigation, English/Arabic RTL, camera initialization, gallery picker, synthetic-image TFLite inference, SQLite history). The following feature-level checks remain for manual acceptance on a physical device:

- [ ] Real-leaf camera capture (`takePicture`) on a supported crop (Tomato, Potato, Bell Pepper, Grape) and confirmation of the Result screen image/prediction.
- [ ] Real-leaf gallery selection for each supported crop.
- [ ] Accuracy/confidence sanity review of on-device predictions using real leaf photos (Phase 7 used a synthetic test image, which correctly returned a low-confidence `Invalid Image` result).
- [ ] PDF report export and share/open verification from the Result screen.
- [ ] Real-account login/registration testing with non-production test credentials (no real credentials used in Phase 7).
- [ ] History delete, filter, search, and re-open detail interactions.
- [ ] Statistics charts and disease library detail navigation.
- [ ] Cold-restart persistence check for language, guest session, and saved scans.
- [ ] Explicit airplane-mode / network-disabled verification of scan, gallery, history, and PDF flows.
- [ ] Android versions/devices other than the tested realme RMX3760 on Android 15 (API 35).
- [ ] Host Windows TFLite inference test (intentionally skipped because the Windows Flutter SDK does not bundle the TensorFlow Lite DLL; Android inference was verified on-device).

## 2. Final application branding review

Deferred to the final application branding/packaging pass before release:

- [ ] Review application display name and consistency across English/Arabic UI, launcher, Android manifest, Windows/Web metadata, and documentation.
- [ ] Review package/application ID `com.example.multi_crop_disease_detector` and decide whether to replace the placeholder `com.example` namespace before release.
- [ ] Review app logo, launcher icons, splash screen, and asset quality/consistency with the Figma-aligned design.
- [ ] Review branding/copy on PDF reports, app title strings, About/Privacy text, and store/marketing metadata.
- [ ] Confirm no placeholder names, demo labels, or sample package identifiers remain in release configuration.
