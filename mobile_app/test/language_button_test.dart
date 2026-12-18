import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:multi_crop_disease_detector/main.dart';
import 'package:multi_crop_disease_detector/screens/settings_screen.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _boot(WidgetTester tester, Size size) async {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;

  SharedPreferences.resetStatic();
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({'auth_guest_mode': true});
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
  return preferences;
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.text('Settings'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final size in const [
    Size(360, 800), // typical Android phone
    Size(412, 915), // large Android phone
    Size(800, 600), // test default
  ]) {
    testWidgets('language controls are available in Settings at ${size.width.toInt()}dp', (
      tester,
    ) async {
      await _boot(tester, size);

      expect(tester.takeException(), isNull, reason: 'layout error before opening settings');

      await _openSettings(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);

      final english = find.text(AppLanguage.english.label);
      final arabic = find.text(AppLanguage.arabic.label);
      await tester.ensureVisible(arabic);
      await tester.pump();

      expect(english, findsOneWidget, reason: 'English option missing at this width');
      expect(arabic, findsOneWidget, reason: 'Arabic option missing at this width');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('selecting Arabic applies RTL and persists at phone width', (
    tester,
  ) async {
    final preferences = await _boot(tester, const Size(360, 800));

    await _openSettings(tester);
    final arabic = find.text(AppLanguage.arabic.label);
    await tester.ensureVisible(arabic);
    await tester.pump();
    await tester.tap(arabic);
    await tester.pumpAndSettle();

    expect(preferences.getString('selected_language'), 'ar');
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.locale, const Locale('ar'));

    // ensureVisible scrolled the lazy ListView to the language controls, so
    // return to the top before checking the localized screen title.
    await tester.drag(find.byType(ListView), const Offset(0, 1200));
    await tester.pumpAndSettle();

    final arabicTitle = find.text('الملف الشخصي والإعدادات');
    expect(arabicTitle, findsOneWidget);
    expect(find.text('Profile & Settings'), findsNothing);
    expect(
      Directionality.of(tester.element(arabicTitle)),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('language switch works both ways after applying RTL', (
    tester,
  ) async {
    final preferences = await _boot(tester, const Size(360, 800));

    await _openSettings(tester);
    for (final language in const [AppLanguage.arabic, AppLanguage.english]) {
      final option = find.text(language.label);
      await tester.ensureVisible(option);
      await tester.pump();
      await tester.tap(option);
      await tester.pumpAndSettle();

      expect(
        preferences.getString('selected_language') ?? 'en',
        language.code,
        reason: 'selecting ${language.label} did not persist',
      );
      expect(tester.takeException(), isNull);
    }
    await tester.drag(find.byType(ListView), const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(find.text('Profile & Settings'), findsOneWidget);
  });
}
