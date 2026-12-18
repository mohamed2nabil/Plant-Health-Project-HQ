import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:multi_crop_disease_detector/main.dart';
import 'package:multi_crop_disease_detector/screens/home_screen.dart';
import 'package:multi_crop_disease_detector/screens/login_screen.dart';
import 'package:multi_crop_disease_detector/screens/register_screen.dart';
import 'package:multi_crop_disease_detector/screens/settings_screen.dart';
import 'package:multi_crop_disease_detector/services/api_client.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/language_service.dart';
import 'package:multi_crop_disease_detector/services/theme_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _baseUrl = 'https://api.example.test';
const _futureExpiry = '2099-01-01T00:00:00Z';

Map<String, dynamic> _userJson({
  String fullName = 'Amina Farmer',
  String email = 'amina@example.com',
  String farmingType = 'fruits',
}) => {
  'id': 1,
  'principal_type': 'user',
  'full_name': fullName,
  'email': email,
  'farming_type': farmingType,
  'farming_type_label': 'Fruits (فواكه وبساتين)',
  'is_active': true,
  'created_at': '2026-12-18T00:00:00Z',
  'updated_at': '2026-12-18T00:00:00Z',
};

http.Response _successResponse(
  Map<String, dynamic> data, {
  int statusCode = 200,
}) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  statusCode,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _errorResponse(String code, int statusCode) => http.Response(
  jsonEncode({
    'success': false,
    'error': {'code': code, 'message': code},
  }),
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

Map<String, String> _mockSecure([Map<String, String> values = const {}]) {
  final data = Map<String, String>.from(values);
  FlutterSecureStorage.setMockInitialValues(data);
  return data;
}

AuthService _makeService(
  SharedPreferences prefs,
  Future<http.Response> Function(http.Request request) handler,
) {
  return AuthService(
    prefs,
    apiClient: ApiClient(baseUrl: _baseUrl, httpClient: MockClient(handler)),
  );
}

void _useTallScreen(WidgetTester tester) {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
}

void main() {
  testWidgets('register validates password, sends farming code, opens Home', (
    tester,
  ) async {
    _useTallScreen(tester);
    final prefs = await _makePrefs();
    _mockSecure();
    http.Request? captured;
    final auth = _makeService(prefs, (request) async {
      captured = request;
      return _successResponse({
        'access_token': 'user-token',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': _futureExpiry,
        'user': _userJson(),
      }, statusCode: 201);
    });
    await auth.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const MaterialApp(home: RegisterScreen()),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Amina Farmer');
    await tester.enterText(fields.at(1), 'amina@example.com');

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fruits & Orchards').last);
    await tester.pumpAndSettle();

    await tester.enterText(fields.at(2), 'short');
    await tester.enterText(fields.at(3), 'short');
    await tester.tap(find.widgetWithText(FilledButton, 'Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(captured, isNull);

    await tester.enterText(fields.at(2), 'StrongPass123!');
    await tester.enterText(fields.at(3), 'StrongPass123!');
    await tester.tap(find.widgetWithText(FilledButton, 'Create Account'));
    await tester.pumpAndSettle();

    final request = captured;
    expect(request, isNotNull);
    expect(request!.method, 'POST');
    expect(request.url.path, '/api/v1/auth/register');
    expect(jsonDecode(request.body), {
      'full_name': 'Amina Farmer',
      'email': 'amina@example.com',
      'farming_type': 'fruits',
      'password': 'StrongPass123!',
      'confirm_password': 'StrongPass123!',
    });
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(auth.isLoggedIn, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login shows backend invalid-credentials message and stays', (
    tester,
  ) async {
    _useTallScreen(tester);
    final prefs = await _makePrefs();
    _mockSecure();
    final auth = _makeService(prefs, (request) async {
      return _errorResponse('INVALID_CREDENTIALS', 401);
    });
    await auth.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'amina@example.com');
    await tester.enterText(fields.at(1), 'wrong-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid email or password.'), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(auth.isLoggedIn, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest continuation still opens Home when backend is offline', (
    tester,
  ) async {
    _useTallScreen(tester);
    final prefs = await _makePrefs();
    _mockSecure();
    final auth = _makeService(prefs, (request) async {
      throw http.ClientException('offline');
    });
    await auth.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    await tester.tap(find.text('Continue as Guest'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(auth.isGuest, isTrue);
    expect(prefs.getBool('auth_guest_mode'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired restored session routes to Login with notice', (
    tester,
  ) async {
    _useTallScreen(tester);
    final prefs = await _makePrefs({'selected_language': 'en'});
    final secure = _mockSecure({
      'auth_user_access_token': 'stored-token',
      'auth_user_expires_at': _futureExpiry,
      'auth_user_profile': jsonEncode({
        'name': 'Amina Farmer',
        'email': 'amina@example.com',
        'farmType': 'Mixed Crops',
      }),
    });
    final auth = _makeService(prefs, (request) async {
      return _errorResponse('TOKEN_EXPIRED', 401);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => ThemeService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const CropDiseaseApp(),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(
      find.text('Your session has expired. Please sign in again.'),
      findsOneWidget,
    );
    expect(auth.isLoggedIn, isFalse);
    expect(secure, isEmpty);
    expect(prefs.getString('selected_language'), 'en');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'superseded login response does not navigate or replace guest mode',
    (tester) async {
      _useTallScreen(tester);
      final prefs = await _makePrefs();
      final secure = _mockSecure();
      final loginPending = Completer<http.Response>();
      final auth = _makeService(prefs, (request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return loginPending.future;
        }
        if (request.url.path == '/api/v1/auth/guest') {
          throw http.ClientException('offline');
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      await auth.ready;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
            ChangeNotifierProvider(create: (_) => auth),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'amina@example.com');
      await tester.enterText(fields.at(1), 'StrongPass123!');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pump();

      await tester.tap(find.text('Continue as Guest'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(auth.isGuest, isTrue);

      loginPending.complete(
        _successResponse({
          'access_token': 'old-login-token',
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': _futureExpiry,
          'user': _userJson(),
        }),
      );
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isTrue);
      expect(auth.canAccessApp, isTrue);
      expect(secure.containsKey('auth_user_access_token'), isFalse);
      expect(secure.containsKey('auth_user_profile'), isFalse);
      expect(prefs.getBool('auth_guest_mode'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'profile edit dialog refreshes from GET /users/me and saves via PUT',
    (tester) async {
      _useTallScreen(tester);
      final prefs = await _makePrefs({'selected_language': 'en'});
      final secure = _mockSecure({
        'auth_user_access_token': 'stored-token',
        'auth_user_expires_at': _futureExpiry,
        'auth_user_profile': jsonEncode({
          'name': 'Old Name',
          'email': 'old@example.com',
          'farmType': 'Mixed Crops',
        }),
      });
      final requests = <http.Request>[];
      final auth = _makeService(prefs, (request) async {
        requests.add(request);
        if (request.url.path == '/api/v1/auth/me') {
          return _successResponse(
            _userJson(
              fullName: 'Old Name',
              email: 'old@example.com',
              farmingType: 'mixed_crops',
            ),
          );
        }
        if (request.url.path == '/api/v1/users/me' && request.method == 'GET') {
          return _successResponse(
            _userJson(
              fullName: 'Server Farmer',
              email: 'server@example.com',
              farmingType: 'vegetables',
            ),
          );
        }
        if (request.url.path == '/api/v1/users/me' && request.method == 'PUT') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return _successResponse(
            _userJson(
              fullName: body['full_name'] as String,
              email: (body['email'] as String).toLowerCase(),
              farmingType: body['farming_type'] as String,
            ),
          );
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      await auth.ready;
      await auth.validateSession();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
            ChangeNotifierProvider(create: (_) => auth),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit Profile'), findsOneWidget);

      requests.clear();
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('Edit Profile')),
        findsOneWidget,
      );
      final getRequest = requests.singleWhere(
        (request) => request.method == 'GET',
      );
      expect(getRequest.url.path, '/api/v1/users/me');
      expect(getRequest.headers['Authorization'], 'Bearer stored-token');

      final fields = find.descendant(
        of: dialog,
        matching: find.byType(TextFormField),
      );
      expect(fields, findsNWidgets(2));
      expect(
        tester.widget<TextFormField>(fields.at(0)).controller?.text,
        'Server Farmer',
      );
      expect(
        tester.widget<TextFormField>(fields.at(1)).controller?.text,
        'server@example.com',
      );

      await tester.enterText(fields.at(0), 'Amina Updated');
      await tester.enterText(fields.at(1), 'Amina.Updated@Example.com');
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.byType(DropdownButtonFormField<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Field Crops').last);
      await tester.pumpAndSettle();

      requests.clear();
      await tester.tap(find.widgetWithText(FilledButton, 'Save Changes'));
      await tester.pumpAndSettle();

      final putRequest = requests.single;
      expect(putRequest.method, 'PUT');
      expect(putRequest.url.toString(), '$_baseUrl/api/v1/users/me');
      expect(putRequest.headers['Authorization'], 'Bearer stored-token');
      expect(putRequest.headers['Content-Type'], 'application/json');
      expect(jsonDecode(putRequest.body), {
        'full_name': 'Amina Updated',
        'email': 'Amina.Updated@Example.com',
        'farming_type': 'field_crops',
      });
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Amina Updated'), findsOneWidget);
      expect(
        find.textContaining('amina.updated@example.com · Field Crops'),
        findsOneWidget,
      );
      expect(auth.isLoggedIn, isTrue);
      expect(auth.isGuest, isFalse);
      expect(auth.currentUser?.name, 'Amina Updated');
      expect(auth.currentUser?.email, 'amina.updated@example.com');
      expect(auth.currentUser?.farmType, 'Field Crops');
      expect(secure['auth_user_access_token'], 'stored-token');
      final storedProfile =
          jsonDecode(secure['auth_user_profile']!) as Map<String, dynamic>;
      expect(storedProfile['name'], 'Amina Updated');
      expect(storedProfile['email'], 'amina.updated@example.com');
      expect(storedProfile['farmType'], 'Field Crops');
      expect(prefs.getString('selected_language'), 'en');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('guest sees no profile edit action', (tester) async {
    _useTallScreen(tester);
    final prefs = await _makePrefs({'auth_guest_mode': true});
    _mockSecure();
    var requests = 0;
    final auth = _makeService(prefs, (request) async {
      requests++;
      fail('Guest mode must not call profile endpoints');
    });
    await auth.ready;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit Profile'), findsNothing);
    expect(find.text('Sign In or Create Account'), findsOneWidget);
    expect(find.text('Guest Mode'), findsOneWidget);
    expect(auth.isGuest, isTrue);
    expect(requests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile edit dialog follows Arabic localization and RTL', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    final prefs = await _makePrefs({'selected_language': 'ar'});
    _mockSecure({
      'auth_user_access_token': 'stored-token',
      'auth_user_expires_at': _futureExpiry,
      'auth_user_profile': jsonEncode({
        'name': 'Amina Farmer',
        'email': 'amina@example.com',
        'farmType': 'Mixed Crops',
      }),
    });
    final auth = _makeService(prefs, (request) async {
      if (request.url.path == '/api/v1/auth/me' ||
          request.url.path == '/api/v1/users/me') {
        return _successResponse(
          _userJson(
            fullName: 'Amina Farmer',
            email: 'amina@example.com',
            farmingType: 'mixed_crops',
          ),
        );
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    await auth.ready;
    await auth.validateSession();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LanguageService(prefs)),
          ChangeNotifierProvider(create: (_) => auth),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: [Locale('en'), Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('تعديل الملف الشخصي'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('تعديل الملف الشخصي')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('الاسم الكامل')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('البريد الإلكتروني')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('نوع الزراعة / المحاصيل'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('إلغاء')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('حفظ التغييرات')),
      findsOneWidget,
    );
    expect(Directionality.of(tester.element(dialog)), TextDirection.rtl);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
