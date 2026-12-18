import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:multi_crop_disease_detector/models/disease_info.dart';
import 'package:multi_crop_disease_detector/models/prediction.dart';
import 'package:multi_crop_disease_detector/screens/ai_assistant_screen.dart';
import 'package:multi_crop_disease_detector/services/api_client.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _baseUrl = 'https://api.example.test';
const _futureExpiry = '2099-01-01T00:00:00Z';

http.Response _successResponse(Map<String, dynamic> data, {int statusCode = 200}) =>
    http.Response(
      jsonEncode({'success': true, 'data': data}),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<SharedPreferences> _makePrefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

Map<String, dynamic> _userJson({int id = 1}) => {
      'id': id,
      'principal_type': 'user',
      'full_name': 'Amina Farmer',
      'email': 'amina@example.com',
      'farming_type': 'mixed_crops',
      'is_active': true,
    };

Map<String, dynamic> _authData({int userId = 1}) => {
      'access_token': 'user-token-$userId',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': _futureExpiry,
      'user': _userJson(id: userId),
    };

DiseaseInfo _testDiseaseInfo() => DiseaseInfo(
      id: 'tomato_late_blight',
      crop: 'Tomato',
      diseaseName: 'Tomato Late Blight',
      displayName: 'Tomato - Late Blight',
      severity: 'severe',
      description: 'A severe fungal disease.',
      symptoms: const ['Dark spots on leaves'],
      culturalControl: const ['Remove infected leaves'],
      chemicalControl: const [],
      biologicalControl: const [],
      preventionTips: const ['Rotate crops'],
      favorableConditions: const ['Humid weather'],
      spread: 'Via spores',
    );

/// Creates an [AuthService] whose [ApiClient] uses [handler] for all HTTP calls.
AuthService _makeAuth(
  SharedPreferences prefs,
  Future<http.Response> Function(http.Request request) handler,
) {
  return AuthService(
    prefs,
    apiClient: ApiClient(baseUrl: _baseUrl, httpClient: MockClient(handler)),
  );
}

/// Logs in as a registered user using the given auth service and handler.
/// Returns the [AuthService] after login completes.
Future<AuthService> _loginAsRegistered(
  SharedPreferences prefs,
  Future<http.Response> Function(http.Request request) loginHandler,
) async {
  final auth = _makeAuth(prefs, loginHandler);
  final error = await auth.login(
    email: 'amina@example.com',
    password: 'password',
    isAr: false,
  );
  expect(error, isNull);
  expect(auth.isLoggedIn, isTrue);
  expect(auth.isGuest, isFalse);
  return auth;
}

/// Pumps [AiAssistantScreen] with the given providers and settles.
Future<void> _pumpAssistant(
  WidgetTester tester, {
  required SharedPreferences prefs,
  required AuthService auth,
  required ApiClient api,
  AppLanguage language = AppLanguage.english,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
        ChangeNotifierProvider(create: (_) => ThemeService(prefs)),
        ChangeNotifierProvider.value(value: auth),
        Provider<ApiClient>(create: (_) => api),
      ],
      child: MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('ar')],
        locale: Locale(language.code),
        home: AiAssistantScreen(
          cropName: 'Tomato',
          diseaseName: 'Tomato Late Blight',
          diseaseInfo: _testDiseaseInfo(),
          confidence: 0.84,
          topPredictions: [
            Prediction(label: 'Tomato Late Blight', confidence: 0.84),
            Prediction(label: 'Tomato Early Blight', confidence: 0.10),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('AiAssistantScreen guest mode', () {
    testWidgets('shows local guidance without backend requests', (tester) async {
      final prefs = await _makePrefs({'auth_guest_mode': true});
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _makeAuth(prefs, (_) => throw StateError('no backend calls expected'));
      await auth.ready;

      bool postCalled = false;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          postCalled = true;
          return _successResponse({'reply': 'x', 'language': 'en', 'provider': 'mock'});
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      // Local guidance label should appear.
      expect(find.text('Local'), findsWidgets);
      // No backend POST should have happened for the initial message.
      expect(postCalled, isFalse);
      expect(find.textContaining('Tomato Late Blight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen registered user', () {
    testWidgets('sends chat request with JWT and diagnosis context', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      late http.Request captured;
      bool postCalled = false;
      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          postCalled = true;
          captured = request;
          return _successResponse({
            'reply': 'Early blight is a fungal disease.',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      expect(postCalled, isTrue);
      expect(captured.headers['Authorization'], 'Bearer user-token-1');
      // Verify the request body contains diagnosis context.
      expect(captured.body, contains('tomato_late_blight'));
      expect(captured.body, contains('Tomato'));
      expect(captured.body, contains('0.84'));
      // Provider label shown for mock response.
      expect(find.text('Mock AI'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('continues session with session_id on second message', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      int callCount = 0;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          callCount++;
          return _successResponse({
            'reply': 'Reply $callCount',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);
      await tester.pumpAndSettle();

      // Initial chat already created session. Now send a second message.
      await tester.enterText(find.byType(TextField).first, 'How do I treat it?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(callCount, 2);
      // Provider label shown for mock response.
      expect(find.text('Mock AI'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Arabic UI and RTL', (tester) async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _makeAuth(prefs, (_) => throw StateError('unexpected call'));
      await auth.ready;
      final api = ApiClient(baseUrl: _baseUrl);

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: api, language: AppLanguage.arabic);

      expect(find.text('المساعد الزراعي الذكي'), findsOneWidget);
      expect(find.text('Local'), findsNothing);
      expect(find.text('محلي'), findsWidgets);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.locale, const Locale('ar'));
      expect(
        Directionality.of(tester.element(find.text('المساعد الزراعي الذكي'))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen duplicate-send prevention', () {
    testWidgets('ignores concurrent sends while one is in flight', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final release = Completer<void>();
      int postCount = 0;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          postCount++;
          await release.future;
          return _successResponse({
            'reply': 'Reply',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      // Initial conversation already made one POST. Reset counter to measure
      // only the user's send attempt.
      postCount = 0;

      // Start a send that will block.
      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      // While sending, the send button shows a progress indicator (disabled).
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.byIcon(Icons.send_rounded), findsNothing);

      // Only one POST was made for the user's send attempt.
      expect(postCount, 1);

      release.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen error handling', () {
    testWidgets('shows localized error on provider failure with local fallback', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {'code': 'AI_PROVIDER_UNAVAILABLE', 'message': 'down'},
            }),
            502,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      // Send a message that triggers the provider error.
      await tester.enterText(find.byType(TextField).first, 'How do I treat it?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      // Local fallback should appear (marked "Local", not "Mock AI").
      expect(find.text('Local'), findsWidgets);
      expect(find.text('Mock AI'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('network error does not auto-retry', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      // Mock client that throws immediately, simulating a network failure.
      final slowApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((_) async {
          throw http.ClientException('Simulated network error');
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: slowApi);

      // Local fallback should appear (initial conversation failed).
      expect(find.text('Local'), findsWidgets);

      // Send another message — should also fall back locally (no retry).
      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Local'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen disposal during in-flight request', () {
    testWidgets('ignores response after screen disposed', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final release = Completer<void>();
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          await release.future;
          return _successResponse({
            'reply': 'Delayed reply',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      // Start a blocking send.
      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      // Dispose the screen by popping.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Complete the request after disposal - should not crash.
      release.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen account switching', () {
    testWidgets('clears previous-account messages and rejects stale responses during in-flight request', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      var currentUserId = 1;
      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData(userId: currentUserId));
      }

      final auth = _makeAuth(prefs, loginHandler);
      await auth.login(email: 'amina@example.com', password: 'password', isAr: false);

      final release = Completer<void>();
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          // Only block the specific send from user 1; let other requests (e.g.
          // user 2's initial conversation) return immediately.
          if (body['message'] == 'Hello from user 1') {
            await release.future;
          }
          return _successResponse({
            'reply': body['message'] == 'Hello from user 1'
                ? 'Stale reply from user 1'
                : 'User 2 conversation started',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);
      await tester.pumpAndSettle();

      // Start a blocking send from user 1.
      await tester.enterText(find.byType(TextField).first, 'Hello from user 1');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Switch to user 2 while the request is in flight.
      currentUserId = 2;
      await auth.login(email: 'user2@example.com', password: 'password', isAr: false);
      await tester.pumpAndSettle();

      // Verify user 1's state was cleared by the auth listener.
      expect(find.text('Stale reply from user 1'), findsNothing);

      // Complete user 1's blocked request.
      release.complete();
      await tester.pumpAndSettle();

      // Verify the stale response was not applied.
      expect(find.text('Stale reply from user 1'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
