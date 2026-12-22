import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:multi_crop_disease_detector/main.dart';
import 'package:multi_crop_disease_detector/screens/browse_diseases_screen.dart';
import 'package:multi_crop_disease_detector/screens/camera_screen.dart';
import 'package:multi_crop_disease_detector/screens/history_screen.dart';
import 'package:multi_crop_disease_detector/screens/settings_screen.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/connection_status_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> pumpApp(
  WidgetTester tester, {
  Map<String, Object> preferences = const {},
  ConnectionStatusService? connection,
}) async {
  SharedPreferences.resetStatic();
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({
    'auth_guest_mode': true,
    ...preferences,
  });
  final sharedPreferences = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => LanguageService(sharedPreferences),
        ),
        ChangeNotifierProvider(create: (_) => ThemeService(sharedPreferences)),
        ChangeNotifierProvider(create: (_) => AuthService(sharedPreferences)),
        if (connection != null)
          ChangeNotifierProvider.value(value: connection),
      ],
      child: const CropDiseaseApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
  return sharedPreferences;
}

void useSize(WidgetTester tester, Size size) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
}

Future<void> pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('home renders the redesigned dashboard', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester);

    // Header block.
    expect(find.text('Plant Health'), findsOneWidget);
    expect(find.text('On-device leaf check'), findsOneWidget);
    expect(find.text('Checking…'), findsOneWidget);

    // Hero copy and the two full-width actions.
    expect(find.textContaining('Check your crop'), findsOneWidget);
    expect(find.textContaining('leaf in seconds'), findsOneWidget);
    expect(find.text('Scan Plant Leaf'), findsOneWidget);
    expect(find.text('Choose from Gallery'), findsOneWidget);

    // Supported crops section.
    expect(find.text('Supported Crops'), findsOneWidget);
    expect(find.text('Tomato'), findsOneWidget);
    expect(find.text('10 classes'), findsOneWidget);
    expect(find.text('Bell Pepper'), findsOneWidget);
    expect(find.text('Explore all'), findsOneWidget);

    // Recent scans section.
    expect(find.text('Recent Scans'), findsOneWidget);
    expect(find.text('No Saved Scans Yet'), findsOneWidget);

    // Four-item taskbar.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Crops'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('connection badge changes state and follows app language', (
    tester,
  ) async {
    useSize(tester, const Size(412, 915));
    var interfaces = [ConnectivityResult.wifi];
    var ready = true;
    final service = ConnectionStatusService(
      monitor: false,
      checkConnectivity: () async => interfaces,
      probe: () async => ready,
    );
    addTearDown(service.dispose);
    await service.refresh();
    await pumpApp(tester, connection: service);
    expect(find.text('Online'), findsOneWidget);

    ready = false;
    await service.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Server Unavailable'), findsOneWidget);

    interfaces = [ConnectivityResult.none];
    await service.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Offline Mode'), findsOneWidget);

    final language = tester.element(find.byType(NavigationBar))
        .read<LanguageService>();
    await language.setLanguage(AppLanguage.arabic);
    await tester.pumpAndSettle();
    expect(find.text('وضع عدم الاتصال'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard keeps actions and crops above the taskbar', (
    tester,
  ) async {
    useSize(tester, const Size(360, 800));
    await pumpApp(tester);

    expect(find.byType(SingleChildScrollView), findsOneWidget);

    final heroTitle = tester.getRect(find.textContaining('Check your crop'));
    final scanButton = tester.getRect(find.text('Scan Plant Leaf'));
    final galleryButton = tester.getRect(find.text('Choose from Gallery'));
    final cropsTitle = tester.getRect(find.text('Supported Crops'));
    final taskbar = tester.getRect(find.byType(NavigationBar));

    expect(scanButton.top, greaterThan(heroTitle.bottom));
    expect(galleryButton.top, greaterThan(scanButton.bottom));
    expect(cropsTitle.top, greaterThan(galleryButton.bottom));
    expect(cropsTitle.bottom, lessThan(taskbar.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard scrolls when content exceeds the viewport', (
    tester,
  ) async {
    useSize(tester, const Size(320, 480));
    await pumpApp(tester);

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scan and gallery actions open the camera screen', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester);

    await tester.tap(find.text('Scan Plant Leaf'));
    await pumpFrames(tester);
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(
      tester.widget<CameraScreen>(find.byType(CameraScreen)).openGalleryOnStart,
      isFalse,
    );
    expect(
      find.descendant(
        of: find.byType(CameraScreen),
        matching: find.text('Scan Plant Leaf'),
      ),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(find.byType(CameraScreen), findsNothing);

    await tester.tap(find.text('Choose from Gallery'));
    await pumpFrames(tester);
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(
      tester.widget<CameraScreen>(find.byType(CameraScreen)).openGalleryOnStart,
      isTrue,
    );
    expect(tester.takeException(), isNull);

    // Let the gallery-mode hint snackbar expire and dismiss. The camera screen
    // keeps a progress indicator animating in tests, so pumpAndSettle would
    // never settle.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('taskbar switches between all four destinations', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester);

    await tester.tap(find.text('History'));
    await pumpFrames(tester);
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.text('Scan History'), findsWidgets);

    await tester.tap(find.text('Crops'));
    await pumpFrames(tester);
    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await pumpFrames(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Profile & Settings'), findsOneWidget);

    await tester.tap(find.text('Home'));
    await pumpFrames(tester);
    expect(find.text('Scan Plant Leaf'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('settings entry points open the disease library', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester);

    await tester.tap(find.text('Settings'));
    await pumpFrames(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.ensureVisible(find.text('Supported Crops'));
    await tester.pump();
    await tester.tap(find.text('Supported Crops'));
    await pumpFrames(tester);
    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard crop shortcuts open the disease browser', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester);

    await tester.ensureVisible(find.text('Tomato'));
    await tester.pump();
    await tester.tap(find.text('Tomato'));
    await pumpFrames(tester);
    expect(find.byType(BrowseDiseasesScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard copy follows Arabic selection and RTL', (tester) async {
    useSize(tester, const Size(412, 915));
    await pumpApp(tester, preferences: {'selected_language': 'ar'});

    expect(find.text('Plant Health'), findsNothing);
    expect(find.textContaining('Check your crop'), findsNothing);
    expect(find.text('صحة النبات'), findsOneWidget);
    expect(find.textContaining('افحص أوراق'), findsOneWidget);
    expect(find.text('فحص ورقة النبات'), findsOneWidget);
    expect(find.text('اختيار من المعرض'), findsOneWidget);
    expect(find.text('المحاصيل المدعومة'), findsOneWidget);
    expect(find.text('أحدث الفحوصات'), findsOneWidget);
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.locale, const Locale('ar'));
    expect(
      Directionality.of(tester.element(find.text('صحة النبات'))),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('theme service updates the app theme', (tester) async {
    useSize(tester, const Size(412, 915));
    final preferences = await pumpApp(tester);

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );

    final themeService = tester
        .element(find.byType(NavigationBar))
        .read<ThemeService>();
    await themeService.toggleTheme();
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(preferences.getString('theme_mode'), 'dark');

    await themeService.toggleTheme();
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    expect(preferences.getString('theme_mode'), 'light');
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard adapts to phone and tablet widths', (tester) async {
    useSize(tester, const Size(360, 800));

    await pumpApp(tester);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final entry in const <String, Map<String, Object>>{
    'en': {},
    'ar': {'selected_language': 'ar'},
  }.entries) {
    testWidgets('no overflow on a 320dp screen (${entry.key})', (tester) async {
      useSize(tester, const Size(320, 640));
      await pumpApp(tester, preferences: entry.value);

      expect(
        tester.takeException(),
        isNull,
        reason: 'the dashboard must fit a 320dp-wide screen',
      );
    });
  }
}
