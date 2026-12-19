import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:multi_crop_disease_detector/models/scan_record.dart';
import 'package:multi_crop_disease_detector/screens/history_screen.dart';
import 'package:multi_crop_disease_detector/screens/result_screen.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/database_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:multi_crop_disease_detector/widgets/scan_image_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// A valid 1x1 PNG so Image.memory decodes cleanly in widget tests.
const _samplePngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=';

// Fixed historical timestamp that is never "today" in the test run.
final _historicalTimestamp = DateTime(2024, 3, 5, 14, 25);

Future<void> _clearScans() async {
  final db = await DatabaseService().database;
  await db.delete('scans');
}

ScanRecord _makeScan({
  required String clientScanId,
  String? imageBytesBase64,
  String imagePath = '',
  String diseaseName = 'Tomato___Late_blight',
  double confidence = 0.91,
  DateTime? timestamp,
}) {
  return ScanRecord(
    imagePath: imagePath,
    imageBytesBase64: imageBytesBase64,
    diseaseName: diseaseName,
    diseaseId: null,
    confidence: confidence,
    timestamp: timestamp ?? _historicalTimestamp,
    cropName: 'Tomato',
    clientScanId: clientScanId,
    syncStatus: ScanSyncStatus.localOnly,
    syncUserId: null,
    diagnosisResult: null,
  );
}

// Real SQLite FFI I/O runs outside Flutter's fake-async zone, so it must be
// driven with runAsync. Each round lets real I/O progress and then pumps to
// flush the fake-zone microtasks that resume the awaiting widgets.
Future<void> _settleRealAsync(WidgetTester tester, {int turns = 20}) async {
  for (var i = 0; i < turns; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

Future<void> _insertScan(WidgetTester tester, ScanRecord scan) async {
  await tester.runAsync(() async {
    await DatabaseService().insertScan(scan);
  });
}

Future<List<ScanRecord>> _storedScans(WidgetTester tester) async {
  final scans = await tester.runAsync(() => DatabaseService().getAllScans());
  return scans ?? const <ScanRecord>[];
}

Future<void> _pumpHistoryScreen(
  WidgetTester tester, {
  Map<String, Object> preferences = const {},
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
      ],
      child: MaterialApp(
        localizationsDelegates: const [],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: const HistoryScreen(),
      ),
    ),
  );
  await _settleRealAsync(tester);
}

Future<void> _openScanCard(WidgetTester tester, Finder card) async {
  await tester.tap(card);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await _settleRealAsync(tester);
}

Future<void> _closeResultScreen(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await _settleRealAsync(tester);
}

void main() {
  databaseFactory = databaseFactoryFfi;

  setUp(() async {
    await _clearScans();
  });

  tearDown(() async {
    await _clearScans();
  });

  testWidgets('renders empty history screen', (tester) async {
    await _pumpHistoryScreen(tester);
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.byType(ResultScreen), findsNothing);
  });

  testWidgets('tapping a saved scan opens ResultScreen', (tester) async {
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-1',
        imageBytesBase64: _samplePngBase64,
      ),
    );

    await _pumpHistoryScreen(tester);
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.byType(ScanImageView), findsOneWidget);
    expect(find.textContaining('Tomato ·'), findsOneWidget);

    await _openScanCard(tester, find.byType(ScanImageView).first);

    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.textContaining('Tomato'), findsWidgets);
    expect(find.textContaining('0.91'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opening a historical scan preserves its timestamp and creates no duplicates',
    (tester) async {
      final original = _makeScan(
        clientScanId: 'test-scan-historical',
        imageBytesBase64: _samplePngBase64,
      );
      await _insertScan(tester, original);

      await _pumpHistoryScreen(tester);
      expect(find.textContaining('Mar 5, 2024 · 14:25'), findsOneWidget);

      await _openScanCard(tester, find.byType(ScanImageView).first);

      expect(find.byType(ResultScreen), findsOneWidget);
      expect(find.textContaining('Mar 5, 2024'), findsOneWidget);
      expect(find.textContaining('14:25'), findsOneWidget);
      expect(find.textContaining('Today'), findsNothing);

      final afterOpen = await _storedScans(tester);
      expect(
        afterOpen.length,
        1,
        reason: 'opening a historical scan must not duplicate it',
      );
      final stored = afterOpen.single;
      expect(stored.timestamp, original.timestamp);
      expect(stored.diseaseName, original.diseaseName);
      expect(stored.confidence, original.confidence);
      expect(stored.imageBytesBase64, original.imageBytesBase64);

      await _closeResultScreen(tester);

      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(find.byType(ResultScreen), findsNothing);
      expect(find.textContaining('Mar 5, 2024 · 14:25'), findsOneWidget);
      expect((await _storedScans(tester)).length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('delete remains independent of navigation', (tester) async {
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-delete-1',
        diseaseName: 'Tomato___Late_blight',
        imageBytesBase64: _samplePngBase64,
      ),
    );
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-delete-2',
        diseaseName: 'Potato___Early_blight',
        imageBytesBase64: _samplePngBase64,
      ),
    );

    await _pumpHistoryScreen(tester);
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect((await _storedScans(tester)).length, 2);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pump();
    await _settleRealAsync(tester);

    expect(
      find.byType(ResultScreen),
      findsNothing,
      reason: 'tapping delete must not open the result screen',
    );
    final remaining = await _storedScans(tester);
    expect(
      remaining.length,
      1,
      reason: 'only the tapped scan should be deleted',
    );
    expect(remaining.single.clientScanId, 'test-scan-delete-1');

    expect(find.textContaining('Tomato ·'), findsOneWidget);
    expect(find.textContaining('Potato'), findsNothing);

    await _openScanCard(tester, find.byType(ScanImageView).first);

    expect(find.byType(ResultScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Let the deletion snack bar finish so no timer remains pending.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('missing or corrupt image data is handled safely', (
    tester,
  ) async {
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-missing-image',
        imageBytesBase64: null,
        imagePath: '',
      ),
    );
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-corrupt-image',
        imageBytesBase64: 'not-valid-base64!!',
        imagePath: '',
      ),
    );

    await _pumpHistoryScreen(tester);
    expect(find.byType(ScanImageView), findsNWidgets(2));

    await _openScanCard(tester, find.byType(ScanImageView).first);
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _closeResultScreen(tester);
    expect(find.byType(HistoryScreen), findsOneWidget);

    await _openScanCard(tester, find.byType(ScanImageView).first);
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('historical scan opens with Arabic labels', (tester) async {
    await _insertScan(
      tester,
      _makeScan(
        clientScanId: 'test-scan-arabic',
        imageBytesBase64: _samplePngBase64,
      ),
    );

    await _pumpHistoryScreen(tester, preferences: {'selected_language': 'ar'});
    expect(find.text('سجل الفحوصات'), findsOneWidget);

    await _openScanCard(tester, find.byType(ScanImageView).first);

    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.text('نتيجة الفحص'), findsOneWidget);
    expect(find.textContaining('14:25'), findsOneWidget);
    expect(find.textContaining('2024'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
