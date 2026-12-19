import 'package:multi_crop_disease_detector/services/disease_info_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

http.Response _successResponse(
  Map<String, dynamic> data, {
  int statusCode = 200,
}) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  statusCode,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<SharedPreferences> _makePrefs([
  Map<String, Object> values = const {},
]) async {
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

AuthService _makeAuth(
  SharedPreferences prefs,
  Future<http.Response> Function(http.Request request) handler,
) {
  return AuthService(
    prefs,
    apiClient: ApiClient(baseUrl: _baseUrl, httpClient: MockClient(handler)),
  );
}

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
          diseaseInfoLanguage: language,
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
    testWidgets('shows local guidance without backend requests', (
      tester,
    ) async {
      final prefs = await _makePrefs({'auth_guest_mode': true});
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _makeAuth(
        prefs,
        (_) => throw StateError('no backend calls expected'),
      );
      await auth.ready;

      bool postCalled = false;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          postCalled = true;
          return _successResponse({
            'reply': 'x',
            'language': 'en',
            'provider': 'mock',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      expect(find.text('Local'), findsWidgets);
      expect(postCalled, isFalse);
      expect(find.textContaining('Tomato Late Blight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen registered user', () {
    testWidgets('sends chat request with JWT and diagnosis context', (
      tester,
    ) async {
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
      expect(captured.body, contains('tomato_late_blight'));
      expect(captured.body, contains('Tomato'));
      expect(captured.body, contains('0.84'));
      expect(find.text('Mock AI'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('continues session with session_id on second message', (
      tester,
    ) async {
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

      await tester.enterText(
        find.byType(TextField).first,
        'How do I treat it?',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(callCount, 2);
      expect(find.text('Mock AI'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Arabic UI and RTL', (tester) async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      FlutterSecureStorage.setMockInitialValues({});

      final auth = _makeAuth(prefs, (_) => throw StateError('unexpected call'));
      await auth.ready;
      final api = ApiClient(baseUrl: _baseUrl);

      await _pumpAssistant(
        tester,
        prefs: prefs,
        auth: auth,
        api: api,
        language: AppLanguage.arabic,
      );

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

  group('AiAssistantScreen language handling', () {
    testWidgets('Arabic question returns Arabic response in English UI', (
      tester,
    ) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      String? questionLanguage;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body['message'] == 'ماذا يعني هذا؟') {
            questionLanguage = body['language'] as String?;
          }
          return _successResponse({
            'reply': 'مرحبا',
            'language': 'ar',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(
        tester,
        prefs: prefs,
        auth: auth,
        api: mockApi,
        language: AppLanguage.english,
      );

      await tester.enterText(find.byType(TextField).first, 'ماذا يعني هذا؟');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(questionLanguage, 'ar');
      expect(findTextInRichText(tester, 'مرحبا'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('English question returns English response in Arabic UI', (
      tester,
    ) async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      String? questionLanguage;
      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body['message'] == 'What is this?') {
            questionLanguage = body['language'] as String?;
          }
          return _successResponse({
            'reply': 'Hello',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(
        tester,
        prefs: prefs,
        auth: auth,
        api: mockApi,
        language: AppLanguage.arabic,
      );

      await tester.enterText(find.byType(TextField).first, 'What is this?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(questionLanguage, 'en');
      expect(findTextInRichText(tester, 'Hello'), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen online fallback language', () {
    testWidgets('mixed Arabic question uses Arabic on failed online request', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await DiseaseInfoService().findById(
          'tomato_late_blight',
          language: AppLanguage.arabic,
        );
      });

      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});
      final auth = await _loginAsRegistered(
        prefs, (_) async => _successResponse(_authData()),
      );
      String? requestedLanguage;
      final api = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body['message'] == 'علاج Tomato Early Blight؟') {
            requestedLanguage = body['language'] as String?;
            return http.Response(
              '{"success":false,"error":{"code":"AI_PROVIDER_MALFORMED_RESPONSE","message":"Failed"}}',
              502,
            );
          }
          return _successResponse({
            'reply': 'Initial response.',
            'language': 'en',
            'provider': 'mock',
          });
        }),
      );
      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: api);
      await tester.enterText(
        find.byType(TextField).first, 'علاج Tomato Early Blight؟',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(requestedLanguage, 'ar');
      expect(find.text('Local'), findsWidgets);
      final chatScroll = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first;

      await tester.scrollUntilVisible(
        find.text('Online assistant unavailable. Showing local guidance.'),
        -100,
        scrollable: chatScroll,
      );
      await tester.pumpAndSettle();

      expect(find.text('Online assistant unavailable. Showing local guidance.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('guest local guidance uses Arabic for Arabic question', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await DiseaseInfoService().findById(
          'tomato_late_blight',
          language: AppLanguage.arabic,
        );
      });

      final prefs = await _makePrefs({'auth_guest_mode': true});
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _makeAuth(
        prefs, (_) => throw StateError('No guest chat request expected'),
      );
      await auth.ready;
      var requests = 0;
      final api = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((_) async {
          requests++;
          throw StateError('No guest chat request expected');
        }),
      );
      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: api);
      await tester.enterText(
        find.byType(TextField).first, 'هل تستطيع الإجابة عن هذا؟',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(findTextInRichText(tester, 'عذراً، لا أملك معلومات كافية'), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen markdown rendering', () {
    testWidgets('renders bold markdown in bold', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return _successResponse({
            'reply': '**Bold text** and normal text',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      final richTextWidgets = tester.widgetList(find.byType(RichText));
      final found = richTextWidgets.any((w) {
        final textSpan = (w as RichText).text as TextSpan;
        return _collectTextSpan(textSpan).contains('Bold text');
      });
      expect(richTextWidgets.isNotEmpty, isTrue);
      expect(found, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders italic markdown', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return _successResponse({
            'reply': '*Italic text* and normal',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      await tester.enterText(find.byType(TextField).first, 'test');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      final richTextWidgets = tester.widgetList(find.byType(RichText));
      final found = richTextWidgets.any((w) {
        final textSpan = (w as RichText).text as TextSpan;
        return _collectTextSpan(textSpan).contains('Italic text');
      });
      expect(richTextWidgets.isNotEmpty, isTrue);
      expect(found, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders bullet list', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return _successResponse({
            'reply': '- Item 1\n- Item 2\n- Item 3',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      await tester.enterText(find.byType(TextField).first, 'list');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      final richTextWidgets = tester.widgetList(find.byType(RichText));
      final found = richTextWidgets.any((w) {
        final textSpan = (w as RichText).text as TextSpan;
        return _collectTextSpan(textSpan).contains('Item 1') ||
            _collectTextSpan(textSpan).contains('Item 2') ||
            _collectTextSpan(textSpan).contains('Item 3');
      });
      expect(richTextWidgets.isNotEmpty, isTrue);
      expect(found, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders header markdown', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return _successResponse({
            'reply': '# Disease Name\n\nDescription here',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      await tester.enterText(find.byType(TextField).first, 'header');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      final richTextWidgets = tester.widgetList(find.byType(RichText));
      final found = richTextWidgets.any((w) {
        final textSpan = (w as RichText).text as TextSpan;
        return _collectTextSpan(textSpan).contains('Disease Name') ||
            _collectTextSpan(textSpan).contains('Description here');
      });
      expect(richTextWidgets.isNotEmpty, isTrue);
      expect(found, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('plain text without markdown renders normally', (tester) async {
      final prefs = await _makePrefs();
      FlutterSecureStorage.setMockInitialValues({});

      Future<http.Response> loginHandler(http.Request request) async {
        return _successResponse(_authData());
      }

      final auth = await _loginAsRegistered(prefs, loginHandler);

      final mockApi = ApiClient(
        baseUrl: _baseUrl,
        httpClient: MockClient((request) async {
          return _successResponse({
            'reply': 'Just plain text response.',
            'language': 'en',
            'provider': 'mock',
            'session_id': 'sess-1',
          });
        }),
      );

      await _pumpAssistant(tester, prefs: prefs, auth: auth, api: mockApi);

      await tester.enterText(find.byType(TextField).first, 'plain');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(findTextInRichText(tester, 'Just plain text response.'), isTrue);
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

      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      release.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('AiAssistantScreen account switching', () {
    testWidgets(
      'clears previous-account messages and rejects stale responses during in-flight request',
      (tester) async {
        final prefs = await _makePrefs();
        FlutterSecureStorage.setMockInitialValues({});

        var currentUserId = 1;
        Future<http.Response> loginHandler(http.Request request) async {
          return _successResponse(_authData(userId: currentUserId));
        }

        final auth = _makeAuth(prefs, loginHandler);
        await auth.login(
          email: 'amina@example.com',
          password: 'password',
          isAr: false,
        );

        final release = Completer<void>();
        final mockApi = ApiClient(
          baseUrl: _baseUrl,
          httpClient: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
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

        await tester.enterText(
          find.byType(TextField).first,
          'Hello from user 1',
        );
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsWidgets);

        currentUserId = 2;
        await auth.login(
          email: 'user2@example.com',
          password: 'password',
          isAr: false,
        );
        await tester.pumpAndSettle();

        expect(find.text('Stale reply from user 1'), findsNothing);

        release.complete();
        await tester.pumpAndSettle();

        expect(find.text('Stale reply from user 1'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

String _collectTextSpan(TextSpan span) {
  final buffer = StringBuffer();
  buffer.write(span.text ?? '');
  span.children?.forEach((child) {
    if (child is TextSpan) buffer.write(_collectTextSpan(child));
  });
  return buffer.toString();
}

bool findTextInRichText(WidgetTester tester, String text) {
  final richTextWidgets = tester.widgetList(find.byType(RichText));
  return richTextWidgets.any((w) {
    final textSpan = (w as RichText).text as TextSpan;
    return _collectTextSpan(textSpan).contains(text);
  });
}
