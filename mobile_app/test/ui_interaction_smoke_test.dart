import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:multi_crop_disease_detector/main.dart';
import 'package:multi_crop_disease_detector/screens/browse_diseases_screen.dart';
import 'package:multi_crop_disease_detector/screens/camera_screen.dart';
import 'package:multi_crop_disease_detector/screens/history_screen.dart';
import 'package:multi_crop_disease_detector/screens/settings_screen.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Boots the real app at a fixed logical size with the given language.
Future<void> _boot(
  WidgetTester tester, {
  required Size size,
  String? language,
}) async {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;

  SharedPreferences.resetStatic();
  FlutterSecureStorage.setMockInitialValues({});
  final initialValues = <String, Object>{'auth_guest_mode': true};
  if (language != null) {
    initialValues['selected_language'] = language;
  }
  SharedPreferences.setMockInitialValues(initialValues);
  final preferences = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageService(preferences)),
        ChangeNotifierProvider(create: (_) => ThemeService(preferences)),
        ChangeNotifierProvider(create: (_) => AuthService(preferences)),
      ],
      child: const CropDiseaseApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
}

/// Fails the test with the captured exception, if any appeared.
void _expectNoException(WidgetTester tester, String when) {
  final exception = tester.takeException();
  expect(exception, isNull, reason: 'unexpected exception $when: $exception');
}

const _phoneSizes = [Size(320, 640), Size(360, 800), Size(412, 915)];
const _languages = [null, 'ar'];

/// Pumps a few frames without waiting for animations to settle.
///
/// Screens backed by a database `FutureBuilder` keep a `CircularProgressIndicator`
/// spinning forever under the test harness (sqflite has no platform channel),
/// so `pumpAndSettle` would time out.
Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Taps a taskbar destination and lets the tab's first frame land.
Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await _pumpFrames(tester);
}

void main() {
  group('dashboard renders without exceptions', () {
    for (final size in _phoneSizes) {
      for (final language in _languages) {
        testWidgets(
          'layout at ${size.width.toInt()}dp ${language ?? 'en'}',
          (tester) async {
            await _boot(tester, size: size, language: language);
            _expectNoException(tester, 'while building the dashboard');

            // All four destinations must be present at every width. Labels are
            // localized, so assert the NavigationDestination count and labels.
            final destinations = tester
                .widgetList<NavigationDestination>(
                  find.byType(NavigationDestination),
                )
                .toList();
            expect(
              destinations,
              hasLength(4),
              reason: 'taskbar destinations missing at ${size.width.toInt()}dp',
            );
            for (final destination in destinations) {
              expect(
                destination.label,
                isNotEmpty,
                reason: 'taskbar destination label empty at ${size.width.toInt()}dp',
              );
            }
            expect(
              find.text(language == 'ar' ? 'صحة النبات' : 'Plant Health'),
              findsOneWidget,
            );
          },
        );
      }
    }
  });

  group('dashboard controls respond to taps', () {
    for (final size in _phoneSizes) {
      testWidgets('taskbar navigation at ${size.width.toInt()}dp', (tester) async {
        await _boot(tester, size: size);

        await tester.tap(find.byIcon(Icons.person_outline_rounded));
        await _pumpFrames(tester);
        expect(find.byType(SettingsScreen), findsOneWidget);
        _expectNoException(tester, 'while opening Settings');

        await tester.tap(find.byIcon(Icons.home_outlined));
        await _pumpFrames(tester);
        expect(find.byType(SettingsScreen), findsNothing);
        expect(find.text('Scan Plant Leaf'), findsOneWidget);
        _expectNoException(tester, 'while returning Home');
      });
    }

    for (final size in _phoneSizes) {
      for (final language in _languages) {
        testWidgets(
          'language controls visible in Settings at ${size.width.toInt()}dp '
          '${language ?? 'en'}',
          (tester) async {
            await _boot(tester, size: size, language: language);
            await tester.tap(
              find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
            );
            await _pumpFrames(tester);
            expect(find.byType(SettingsScreen), findsOneWidget);

            final arabicOption = find.text(AppLanguage.arabic.label);
            await tester.ensureVisible(arabicOption);
            await tester.pump();
            _expectNoException(tester, 'while opening Settings');

            // Every supported language must be offered at every width.
            for (final option in AppLanguage.values) {
              expect(
                find.text(option.label),
                findsOneWidget,
                reason: 'language option ${option.label} missing',
              );
            }
          },
        );
      }
    }
  });

  testWidgets('every language can be selected at phone width', (tester) async {
    await _boot(tester, size: const Size(360, 800));
    final preferences = await SharedPreferences.getInstance();

    await _tapTab(tester, 'Settings');
    expect(find.byType(SettingsScreen), findsOneWidget);

    for (final language in const [AppLanguage.arabic, AppLanguage.english]) {
      final option = find.text(language.label);
      await tester.ensureVisible(option);
      await tester.pump();
      await tester.tap(option);
      await _pumpFrames(tester);

      expect(
        preferences.getString('selected_language') ?? 'en',
        language.code,
        reason: 'selecting ${language.label} did not persist',
      );
      _expectNoException(tester, 'after selecting ${language.label}');
    }
  });

  testWidgets('the scan action opens the scanner', (tester) async {
    await _boot(tester, size: const Size(360, 800));

    // The camera preview keeps animating under the test harness, so settle
    // with explicit frames instead of pumpAndSettle.
    await tester.tap(find.text('Scan Plant Leaf'));
    await _pumpFrames(tester);
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CameraScreen),
        matching: find.text('Scan Plant Leaf'),
      ),
      findsOneWidget,
    );
    _expectNoException(tester, 'after tapping Scan Plant Leaf');
  });

  testWidgets('the gallery action opens the scanner in picker mode', (
    tester,
  ) async {
    await _boot(tester, size: const Size(360, 800));

    await tester.ensureVisible(find.text('Choose from Gallery'));
    await tester.pump();
    await tester.tap(find.text('Choose from Gallery'));
    await _pumpFrames(tester);

    final screen = tester.widget<CameraScreen>(find.byType(CameraScreen));
    expect(screen.openGalleryOnStart, isTrue);
    _expectNoException(tester, 'after tapping Choose from Gallery');

    // Let the gallery-mode hint snackbar expire and dismiss. The camera screen
    // keeps a progress indicator animating in tests, so pumpAndSettle would
    // never settle.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('taskbar switches through all destinations at 360dp', (
    tester,
  ) async {
    await _boot(tester, size: const Size(360, 800));

    await _tapTab(tester, 'History');
    expect(find.byType(HistoryScreen), findsOneWidget);
    _expectNoException(tester, 'after switching to History');

    await _tapTab(tester, 'Crops');
    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);
    _expectNoException(tester, 'after switching to Crops');

    await _tapTab(tester, 'Settings');
    expect(find.byType(SettingsScreen), findsOneWidget);
    _expectNoException(tester, 'after switching to Settings');

    await _tapTab(tester, 'Home');
    expect(find.text('Scan Plant Leaf'), findsOneWidget);
    _expectNoException(tester, 'after switching back to Home');
  });

  testWidgets('settings opens the disease library at 360dp', (tester) async {
    await _boot(tester, size: const Size(360, 800));

    await _tapTab(tester, 'Settings');
    await tester.ensureVisible(find.text('Supported Crops'));
    await tester.pump();
    await tester.tap(find.text('Supported Crops'));
    await _pumpFrames(tester);

    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);
    _expectNoException(tester, 'while opening the library from Settings');
  });

  testWidgets('crops section opens the browser at 360dp', (tester) async {
    await _boot(tester, size: const Size(360, 800));

    await tester.ensureVisible(find.text('Explore all'));
    await tester.pump();
    await tester.tap(find.text('Explore all'));
    await _pumpFrames(tester);
    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);
    _expectNoException(tester, 'after tapping Explore all');
  });

  testWidgets('system back returns to Home instead of exiting at 360dp', (
    tester,
  ) async {
    await _boot(tester, size: const Size(360, 800));

    // Leave the dashboard so the back button has something to undo.
    await _tapTab(tester, 'Settings');
    expect(find.byType(SettingsScreen), findsOneWidget);

    // Simulate the Android system back gesture. `handlePopRoute` walks the
    // navigator, honouring the `PopScope` in HomeScreen.
    await tester.binding.handlePopRoute();
    await _pumpFrames(tester);

    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.text('Scan Plant Leaf'), findsOneWidget);
    _expectNoException(tester, 'while handling the system back button');
  });
}
