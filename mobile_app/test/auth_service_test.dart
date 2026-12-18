import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:multi_crop_disease_detector/services/api_client.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _baseUrl = 'https://api.example.test';
const _futureExpiry = '2099-01-01T00:00:00Z';

Map<String, dynamic> _userJson({
  int id = 1,
  String fullName = 'Amina Farmer',
  String email = 'amina@example.com',
  String farmingType = 'mixed_crops',
}) => {
  'id': id,
  'principal_type': 'user',
  'full_name': fullName,
  'email': email,
  'farming_type': farmingType,
  'farming_type_label': 'label',
  'is_active': true,
  'created_at': '2026-12-18T00:00:00Z',
  'updated_at': '2026-12-18T00:00:00Z',
};

Map<String, dynamic> _authData({
  String token = 'user-token',
  String expiresAt = _futureExpiry,
  Map<String, dynamic>? user,
}) => {
  'access_token': token,
  'token_type': 'bearer',
  'expires_in': 3600,
  'expires_at': expiresAt,
  'user': user ?? _userJson(),
};

Map<String, dynamic> _guestData({
  String token = 'guest-token',
  String expiresAt = _futureExpiry,
}) => {
  'principal_type': 'guest',
  'access_token': token,
  'token_type': 'bearer',
  'expires_in': 86400,
  'expires_at': expiresAt,
  'session_id': 'guest-session-1',
  'limits': <String>[],
};

http.Response _successResponse(
  Map<String, dynamic> data, {
  int statusCode = 200,
}) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  statusCode,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _errorResponse(
  String code, {
  required int statusCode,
  String? message,
  List<Map<String, dynamic>>? details,
}) => http.Response(
  jsonEncode({
    'success': false,
    'error': {'code': code, 'message': message ?? code, 'details': ?details},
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

class _GatedSecureStorage extends FlutterSecureStorage {
  _GatedSecureStorage({Map<String, String> initial = const {}})
    : values = Map<String, String>.from(initial);

  final Map<String, String> values;
  final Map<String, Completer<void>> _writeGates = {};
  final Map<String, Completer<void>> writeStarted = {};

  void holdWrite(String key) {
    _writeGates[key] = Completer<void>();
    writeStarted[key] = Completer<void>();
  }

  void releaseWrite(String key) {
    final gate = _writeGates.remove(key);
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final started = writeStarted[key];
    if (started != null && !started.isCompleted) started.complete();
    final gate = _writeGates[key];
    if (gate != null && !gate.isCompleted) await gate.future;
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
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

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  test(
    'removes legacy plaintext accounts and keeps unrelated preferences',
    () async {
      final prefs = await _makePrefs({
        'auth_registered_users': jsonEncode({
          'old@example.com': {'password': 'plaintext-password'},
        }),
        'auth_current_user': jsonEncode({
          'name': 'Old Local User',
          'email': 'old@example.com',
        }),
        'auth_guest_mode': true,
        'selected_language': 'ar',
        'theme_mode': 'dark',
      });
      _mockSecure();
      final auth = _makeService(prefs, (request) async {
        fail('No request expected without a stored token');
      });
      addTearDown(auth.dispose);

      await auth.ready;

      expect(prefs.containsKey('auth_registered_users'), isFalse);
      expect(prefs.containsKey('auth_current_user'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');
      expect(prefs.getString('theme_mode'), 'dark');
      expect(auth.isGuest, isTrue);
      expect(auth.canAccessApp, isTrue);
    },
  );

  test(
    'register stores the JWT securely and maps canonical farming codes',
    () async {
      final prefs = await _makePrefs({
        'auth_registered_users': jsonEncode({
          'old@example.com': {'password': 'old-password'},
        }),
        'auth_current_user': jsonEncode({
          'name': 'Old',
          'email': 'old@example.com',
        }),
        'selected_language': 'ar',
      });
      final secure = _mockSecure({
        'auth_guest_access_token': 'stale-guest-token',
        'auth_guest_expires_at': _futureExpiry,
      });
      late http.Request captured;
      final auth = _makeService(prefs, (request) async {
        captured = request;
        return _successResponse(
          _authData(user: _userJson(farmingType: 'fruits')),
          statusCode: 201,
        );
      });
      addTearDown(auth.dispose);
      await auth.ready;

      final error = await auth.register(
        name: ' Amina Farmer ',
        email: ' Amina@Example.com ',
        password: 'StrongPass123!',
        farmType: 'fruits',
        isAr: false,
      );

      expect(error, isNull);
      expect(captured.method, 'POST');
      expect(captured.url.toString(), '$_baseUrl/api/v1/auth/register');
      expect(jsonDecode(captured.body), {
        'full_name': 'Amina Farmer',
        'email': 'Amina@Example.com',
        'farming_type': 'fruits',
        'password': 'StrongPass123!',
        'confirm_password': 'StrongPass123!',
      });
      expect(auth.isLoggedIn, isTrue);
      expect(auth.isGuest, isFalse);
      expect(auth.currentUser?.name, 'Amina Farmer');
      expect(auth.currentUser?.email, 'amina@example.com');
      expect(auth.currentUser?.farmType, 'Fruits');
      expect(secure['auth_user_access_token'], 'user-token');
      expect(secure['auth_user_expires_at'], _futureExpiry);
      expect(secure['auth_user_profile'], contains('Amina Farmer'));
      expect(secure.containsKey('auth_guest_access_token'), isFalse);
      expect(secure.containsKey('auth_guest_expires_at'), isFalse);
      expect(prefs.containsKey('auth_registered_users'), isFalse);
      expect(prefs.containsKey('auth_current_user'), isFalse);
      expect(prefs.getBool('auth_guest_mode'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');

      for (final value in secure.values) {
        expect(value.contains('StrongPass123!'), isFalse);
      }
      for (final key in prefs.getKeys()) {
        expect(prefs.get(key).toString().contains('StrongPass123!'), isFalse);
      }
    },
  );

  test('register returns localized duplicate-email errors', () async {
    final prefs = await _makePrefs();
    _mockSecure();
    final auth = _makeService(prefs, (request) async {
      return _errorResponse('EMAIL_ALREADY_REGISTERED', statusCode: 409);
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final error = await auth.register(
      name: 'Amina Farmer',
      email: 'amina@example.com',
      password: 'StrongPass123!',
      farmType: 'mixed_crops',
      isAr: false,
    );

    expect(error, 'This email is already registered.');
    expect(auth.isLoggedIn, isFalse);
    expect(auth.canAccessApp, isFalse);
  });

  test('login uses generic localized invalid-credentials message', () async {
    final prefs = await _makePrefs();
    final secure = _mockSecure();
    final auth = _makeService(prefs, (request) async {
      return _errorResponse('INVALID_CREDENTIALS', statusCode: 401);
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final error = await auth.login(
      email: 'amina@example.com',
      password: 'wrong-password',
      isAr: true,
    );

    expect(error, 'البريد الإلكتروني أو كلمة المرور غير صحيحة');
    expect(auth.isLoggedIn, isFalse);
    expect(secure, isEmpty);
  });

  test('login maps transport failures to an offline-safe message', () async {
    final prefs = await _makePrefs();
    _mockSecure();
    final auth = _makeService(prefs, (request) async {
      throw http.ClientException('offline');
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final error = await auth.login(
      email: 'amina@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );

    expect(error, contains('No internet connection'));
    expect(auth.isLoggedIn, isFalse);
  });

  test('guest mode works offline without a token', () async {
    final prefs = await _makePrefs();
    final secure = _mockSecure();
    var requests = 0;
    final auth = _makeService(prefs, (request) async {
      requests++;
      throw http.ClientException('offline');
    });
    addTearDown(auth.dispose);
    await auth.ready;

    await auth.continueAsGuest();

    expect(auth.isGuest, isTrue);
    expect(auth.canAccessApp, isTrue);
    expect(prefs.getBool('auth_guest_mode'), isTrue);
    await _waitFor(() => requests == 1);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(auth.isGuest, isTrue);
    expect(secure.containsKey('auth_guest_access_token'), isFalse);
  });

  test(
    'guest token stays separate from user token and logout clears tokens',
    () async {
      final prefs = await _makePrefs({
        'selected_language': 'ar',
        'theme_mode': 'dark',
      });
      final secure = _mockSecure();
      final auth = _makeService(prefs, (request) async {
        if (request.url.path == '/api/v1/auth/guest') {
          expect(request.method, 'POST');
          expect(request.body, isEmpty);
          return _successResponse(_guestData(), statusCode: 201);
        }
        if (request.url.path == '/api/v1/auth/login') {
          return _successResponse(_authData());
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;

      await auth.continueAsGuest();
      expect(auth.isGuest, isTrue);
      await _waitFor(() => secure['auth_guest_access_token'] == 'guest-token');
      expect(secure['auth_guest_expires_at'], _futureExpiry);
      expect(secure.containsKey('auth_user_access_token'), isFalse);

      final error = await auth.login(
        email: 'amina@example.com',
        password: 'StrongPass123!',
        isAr: false,
      );

      expect(error, isNull);
      expect(auth.isLoggedIn, isTrue);
      expect(auth.isGuest, isFalse);
      expect(auth.currentUser?.farmType, 'Mixed Crops');
      expect(secure['auth_user_access_token'], 'user-token');
      expect(secure.containsKey('auth_guest_access_token'), isFalse);
      expect(secure.containsKey('auth_guest_expires_at'), isFalse);
      expect(prefs.getBool('auth_guest_mode'), isFalse);

      await auth.logout();

      expect(auth.currentUser, isNull);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isFalse);
      expect(auth.canAccessApp, isFalse);
      expect(secure, isEmpty);
      expect(prefs.getBool('auth_guest_mode'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');
      expect(prefs.getString('theme_mode'), 'dark');
    },
  );

  test(
    'session restore validates /auth/me and refreshes cached profile',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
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
        return _successResponse(
          _userJson(
            fullName: 'Updated Name',
            email: 'updated@example.com',
            farmingType: 'vegetables',
          ),
        );
      });
      addTearDown(auth.dispose);

      await auth.ready;
      await auth.validateSession();

      expect(requests, isNotEmpty);
      expect(requests.first.method, 'GET');
      expect(requests.first.url.toString(), '$_baseUrl/api/v1/auth/me');
      expect(requests.first.headers['Authorization'], 'Bearer stored-token');
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUser?.name, 'Updated Name');
      expect(auth.currentUser?.email, 'updated@example.com');
      expect(auth.currentUser?.farmType, 'Vegetables');
      expect(secure['auth_user_access_token'], 'stored-token');
      expect(secure['auth_user_profile'], contains('Updated Name'));
      expect(prefs.getString('selected_language'), 'ar');
      expect(auth.sessionNotice, isNull);
    },
  );

  test(
    'session restore keeps cached user when /auth/me is unreachable',
    () async {
      final prefs = await _makePrefs();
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
        throw http.ClientException('offline');
      });
      addTearDown(auth.dispose);

      await auth.ready;
      await auth.validateSession();

      expect(auth.isLoggedIn, isTrue);
      expect(auth.canAccessApp, isTrue);
      expect(auth.currentUser?.name, 'Amina Farmer');
      expect(auth.sessionNotice, isNull);
      expect(secure['auth_user_access_token'], 'stored-token');
    },
  );

  test(
    'expired local token is cleared on startup without network access',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final secure = _mockSecure({
        'auth_user_access_token': 'stored-token',
        'auth_user_expires_at': '2020-01-01T00:00:00Z',
        'auth_user_profile': jsonEncode({
          'name': 'Amina Farmer',
          'email': 'amina@example.com',
          'farmType': 'Mixed Crops',
        }),
      });
      var requests = 0;
      final auth = _makeService(prefs, (request) async {
        requests++;
        fail('Expired local token must not trigger /auth/me');
      });
      addTearDown(auth.dispose);

      await auth.ready;
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(requests, 0);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.canAccessApp, isFalse);
      expect(auth.sessionNotice, isNull);
      expect(secure, isEmpty);
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  for (final failure in const [
    ('TOKEN_EXPIRED', 401),
    ('INVALID_TOKEN', 401),
    ('NOT_AUTHENTICATED', 401),
    ('ACCOUNT_DISABLED', 403),
  ]) {
    test(
      '${failure.$1} clears token, sets notice, keeps local preferences',
      () async {
        final prefs = await _makePrefs({
          'selected_language': 'ar',
          'theme_mode': 'dark',
        });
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
          return _errorResponse(failure.$1, statusCode: failure.$2);
        });
        addTearDown(auth.dispose);

        await auth.ready;
        await auth.validateSession();

        expect(auth.isLoggedIn, isFalse);
        expect(auth.canAccessApp, isFalse);
        expect(auth.currentUser, isNull);
        expect(auth.sessionNotice, failure.$1);
        expect(secure, isEmpty);
        expect(prefs.getString('selected_language'), 'ar');
        expect(prefs.getString('theme_mode'), 'dark');

        expect(auth.takeSessionNotice(), failure.$1);
        expect(auth.sessionNotice, isNull);
        expect(auth.takeSessionNotice(), isNull);
      },
    );
  }

  test(
    'guest session restore keeps local guest mode when token is rejected',
    () async {
      final prefs = await _makePrefs({
        'auth_guest_mode': true,
        'selected_language': 'en',
      });
      final secure = _mockSecure({
        'auth_guest_access_token': 'stored-guest-token',
        'auth_guest_expires_at': _futureExpiry,
      });
      final requests = <http.Request>[];
      final auth = _makeService(prefs, (request) async {
        requests.add(request);
        return _errorResponse('TOKEN_EXPIRED', statusCode: 401);
      });
      addTearDown(auth.dispose);

      await auth.ready;
      await auth.validateSession();

      expect(requests, isNotEmpty);
      expect(
        requests.first.headers['Authorization'],
        'Bearer stored-guest-token',
      );
      expect(auth.isGuest, isTrue);
      expect(auth.canAccessApp, isTrue);
      expect(auth.currentUser, isNull);
      expect(auth.sessionNotice, isNull);
      expect(prefs.getBool('auth_guest_mode'), isTrue);
      expect(prefs.getString('selected_language'), 'en');
      expect(secure, isEmpty);
    },
  );

  test('in-flight login is discarded after switching to guest', () async {
    final prefs = await _makePrefs({'selected_language': 'ar'});
    final secure = _mockSecure();
    final loginPending = Completer<http.Response>();
    final auth = _makeService(prefs, (request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return loginPending.future;
      }
      if (request.url.path == '/api/v1/auth/guest') {
        return _successResponse(_guestData(), statusCode: 201);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final loginFuture = auth.login(
      email: 'amina@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );
    await auth.continueAsGuest();
    expect(auth.isGuest, isTrue);

    loginPending.complete(_successResponse(_authData()));
    final error = await loginFuture;

    expect(error, isNotNull);
    expect(auth.isLoggedIn, isFalse);
    expect(auth.isGuest, isTrue);
    expect(auth.canAccessApp, isTrue);
    expect(auth.currentUser, isNull);
    expect(prefs.getBool('auth_guest_mode'), isTrue);
    expect(secure.containsKey('auth_user_access_token'), isFalse);
    expect(secure.containsKey('auth_user_expires_at'), isFalse);
    expect(secure.containsKey('auth_user_profile'), isFalse);
    await _waitFor(() => secure['auth_guest_access_token'] == 'guest-token');
    expect(secure['auth_guest_access_token'], 'guest-token');
    expect(prefs.getString('selected_language'), 'ar');
  });

  test('in-flight register response is discarded after logout', () async {
    final prefs = await _makePrefs({'selected_language': 'ar'});
    final secure = _mockSecure();
    final started = Completer<void>();
    final registerPending = Completer<http.Response>();
    final auth = _makeService(prefs, (request) async {
      expect(request.url.path, '/api/v1/auth/register');
      if (!started.isCompleted) started.complete();
      return registerPending.future;
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final registerFuture = auth.register(
      name: 'Amina Farmer',
      email: 'amina@example.com',
      password: 'StrongPass123!',
      farmType: 'fruits',
      isAr: false,
    );
    await started.future;
    await auth.logout();

    registerPending.complete(_successResponse(_authData(), statusCode: 201));
    final error = await registerFuture;

    expect(error, isNotNull);
    expect(auth.isLoggedIn, isFalse);
    expect(auth.canAccessApp, isFalse);
    expect(auth.currentUser, isNull);
    expect(secure, isEmpty);
    expect(prefs.getBool('auth_guest_mode'), isFalse);
    expect(prefs.getString('selected_language'), 'ar');
  });

  test('older login response cannot replace a newer login session', () async {
    final prefs = await _makePrefs();
    final secure = _mockSecure();
    final firstStarted = Completer<void>();
    final secondStarted = Completer<void>();
    final firstPending = Completer<http.Response>();
    final secondPending = Completer<http.Response>();
    var loginCalls = 0;
    final auth = _makeService(prefs, (request) async {
      expect(request.url.path, '/api/v1/auth/login');
      loginCalls++;
      if (loginCalls == 1) {
        if (!firstStarted.isCompleted) firstStarted.complete();
        return firstPending.future;
      }
      if (!secondStarted.isCompleted) secondStarted.complete();
      return secondPending.future;
    });
    addTearDown(auth.dispose);
    await auth.ready;

    final firstFuture = auth.login(
      email: 'old@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );
    await firstStarted.future;
    final secondFuture = auth.login(
      email: 'amina@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );
    await secondStarted.future;

    secondPending.complete(
      _successResponse(
        _authData(
          token: 'new-token',
          user: _userJson(
            fullName: 'New Farmer',
            email: 'amina@example.com',
            farmingType: 'vegetables',
          ),
        ),
      ),
    );
    expect(await secondFuture, isNull);
    expect(auth.currentUser?.email, 'amina@example.com');
    expect(secure['auth_user_access_token'], 'new-token');

    firstPending.complete(
      _successResponse(
        _authData(
          token: 'old-token',
          user: _userJson(
            fullName: 'Old Farmer',
            email: 'old@example.com',
            farmingType: 'fruits',
          ),
        ),
      ),
    );
    expect(await firstFuture, isNotNull);

    expect(auth.isLoggedIn, isTrue);
    expect(auth.isGuest, isFalse);
    expect(auth.currentUser?.name, 'New Farmer');
    expect(auth.currentUser?.email, 'amina@example.com');
    expect(auth.currentUser?.farmType, 'Vegetables');
    expect(secure['auth_user_access_token'], 'new-token');
    expect(secure['auth_user_profile'], contains('New Farmer'));
    expect(secure['auth_user_profile'], isNot(contains('Old Farmer')));
  });

  test(
    'logout clears tokens when it preempts an in-flight login write',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final storage = _GatedSecureStorage();
      final auth = AuthService(
        prefs,
        secureStorage: storage,
        apiClient: ApiClient(
          baseUrl: _baseUrl,
          httpClient: MockClient(
            (request) async => _successResponse(_authData()),
          ),
        ),
      );
      addTearDown(auth.dispose);
      await auth.ready;

      storage.holdWrite('auth_user_access_token');
      final loginFuture = auth.login(
        email: 'amina@example.com',
        password: 'StrongPass123!',
        isAr: false,
      );
      await storage.writeStarted['auth_user_access_token']!.future;

      final logoutFuture = auth.logout();
      storage.releaseWrite('auth_user_access_token');
      final error = await loginFuture;
      await logoutFuture;

      expect(error, isNotNull);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isFalse);
      expect(auth.canAccessApp, isFalse);
      expect(storage.values, isEmpty);
      expect(prefs.getBool('auth_guest_mode'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test(
    'logout clears cached profile when it preempts validation write',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final storage = _GatedSecureStorage(
        initial: {
          'auth_user_access_token': 'stored-token',
          'auth_user_expires_at': _futureExpiry,
          'auth_user_profile': jsonEncode({
            'name': 'Old Name',
            'email': 'old@example.com',
            'farmType': 'Mixed Crops',
          }),
        },
      );
      storage.holdWrite('auth_user_profile');
      final auth = AuthService(
        prefs,
        secureStorage: storage,
        apiClient: ApiClient(
          baseUrl: _baseUrl,
          httpClient: MockClient((request) async {
            return _successResponse(
              _userJson(
                fullName: 'Updated Name',
                email: 'updated@example.com',
                farmingType: 'fruits',
              ),
            );
          }),
        ),
      );
      addTearDown(auth.dispose);
      await auth.ready;
      await storage.writeStarted['auth_user_profile']!.future;

      final logoutFuture = auth.logout();
      storage.releaseWrite('auth_user_profile');
      await logoutFuture;
      await auth.validateSession();

      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isFalse);
      expect(auth.currentUser, isNull);
      expect(auth.canAccessApp, isFalse);
      expect(auth.sessionNotice, isNull);
      expect(storage.values, isEmpty);
      expect(prefs.getBool('auth_guest_mode'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test(
    'refreshProfile loads the registered profile with the stored JWT',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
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
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      await auth.validateSession();
      requests.clear();

      final error = await auth.refreshProfile(isAr: false);

      expect(error, isNull);
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), '$_baseUrl/api/v1/users/me');
      expect(request.headers['Authorization'], 'Bearer stored-token');
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUser?.name, 'Server Farmer');
      expect(auth.currentUser?.email, 'server@example.com');
      expect(auth.currentUser?.farmType, 'Vegetables');
      expect(secure['auth_user_access_token'], 'stored-token');
      expect(secure['auth_user_expires_at'], _futureExpiry);
      expect(secure['auth_user_profile'], contains('Server Farmer'));
      expect(secure['auth_user_profile'], isNot(contains('Old Name')));
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test(
    'updateProfile sends editable fields and persists the refreshed profile',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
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
        if (request.url.path == '/api/v1/users/me' && request.method == 'PUT') {
          return _successResponse(
            _userJson(
              fullName: 'Updated Farmer',
              email: 'updated@example.com',
              farmingType: 'fruits',
            ),
          );
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      await auth.validateSession();
      requests.clear();

      final error = await auth.updateProfile(
        fullName: ' Updated Farmer ',
        email: ' Updated@Example.com ',
        farmingType: 'fruits',
        isAr: false,
      );

      expect(error, isNull);
      expect(requests, hasLength(1));
      final request = requests.single;
      expect(request.method, 'PUT');
      expect(request.url.toString(), '$_baseUrl/api/v1/users/me');
      expect(request.headers['Authorization'], 'Bearer stored-token');
      expect(request.headers['Content-Type'], 'application/json');
      expect(jsonDecode(request.body), {
        'full_name': 'Updated Farmer',
        'email': 'Updated@Example.com',
        'farming_type': 'fruits',
      });
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUser?.name, 'Updated Farmer');
      expect(auth.currentUser?.email, 'updated@example.com');
      expect(auth.currentUser?.farmType, 'Fruits');
      expect(secure['auth_user_access_token'], 'stored-token');
      expect(secure['auth_user_expires_at'], _futureExpiry);
      expect(secure['auth_user_profile'], contains('Updated Farmer'));
      expect(secure['auth_user_profile'], isNot(contains('Old Name')));
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test(
    'updateProfile reports duplicate-email errors and keeps cached profile',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final secure = _mockSecure({
        'auth_user_access_token': 'stored-token',
        'auth_user_expires_at': _futureExpiry,
        'auth_user_profile': jsonEncode({
          'name': 'Old Name',
          'email': 'old@example.com',
          'farmType': 'Mixed Crops',
        }),
      });
      final auth = _makeService(prefs, (request) async {
        if (request.url.path == '/api/v1/auth/me') {
          return _successResponse(
            _userJson(
              fullName: 'Old Name',
              email: 'old@example.com',
              farmingType: 'mixed_crops',
            ),
          );
        }
        if (request.url.path == '/api/v1/users/me' && request.method == 'PUT') {
          return _errorResponse('EMAIL_ALREADY_REGISTERED', statusCode: 409);
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      await auth.validateSession();

      final error = await auth.updateProfile(
        fullName: 'Updated Farmer',
        email: 'taken@example.com',
        farmingType: 'fruits',
        isAr: false,
      );

      expect(error, 'This email is already registered.');
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUser?.name, 'Old Name');
      expect(auth.currentUser?.email, 'old@example.com');
      expect(auth.currentUser?.farmType, 'Mixed Crops');
      expect(secure['auth_user_access_token'], 'stored-token');
      expect(secure['auth_user_profile'], contains('Old Name'));
      expect(secure['auth_user_profile'], isNot(contains('Updated Farmer')));
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test('refreshProfile keeps the cached profile usable offline', () async {
    final prefs = await _makePrefs({'selected_language': 'ar'});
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
      if (request.url.path == '/api/v1/auth/me') {
        return _successResponse(
          _userJson(
            fullName: 'Amina Farmer',
            email: 'amina@example.com',
            farmingType: 'mixed_crops',
          ),
        );
      }
      if (request.url.path == '/api/v1/users/me') {
        throw http.ClientException('offline');
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    addTearDown(auth.dispose);
    await auth.ready;
    await auth.validateSession();

    final error = await auth.refreshProfile(isAr: false);

    expect(error, contains('No internet connection'));
    expect(auth.isLoggedIn, isTrue);
    expect(auth.canAccessApp, isTrue);
    expect(auth.currentUser?.name, 'Amina Farmer');
    expect(auth.currentUser?.email, 'amina@example.com');
    expect(auth.currentUser?.farmType, 'Mixed Crops');
    expect(secure['auth_user_access_token'], 'stored-token');
    expect(secure['auth_user_profile'], contains('Amina Farmer'));
    expect(prefs.getString('selected_language'), 'ar');
  });

  test(
    'profile refresh and update reject guest sessions without requests',
    () async {
      final prefs = await _makePrefs({'auth_guest_mode': true});
      _mockSecure();
      var requests = 0;
      final auth = _makeService(prefs, (request) async {
        requests++;
        fail('Guest profile calls must not reach the backend');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      expect(auth.isGuest, isTrue);

      final refreshError = await auth.refreshProfile(isAr: false);
      final updateError = await auth.updateProfile(
        fullName: 'Guest User',
        email: 'guest@example.com',
        farmingType: 'fruits',
        isAr: false,
      );

      expect(refreshError, 'This feature requires a registered account.');
      expect(updateError, 'This feature requires a registered account.');
      expect(requests, 0);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isTrue);
      expect(auth.canAccessApp, isTrue);
      expect(prefs.getBool('auth_guest_mode'), isTrue);
    },
  );

  test('late profile update cannot alter a newer account session', () async {
    final prefs = await _makePrefs({'selected_language': 'ar'});
    final secure = _mockSecure({
      'auth_user_access_token': 'token-a',
      'auth_user_expires_at': _futureExpiry,
      'auth_user_profile': jsonEncode({
        'name': 'Account A',
        'email': 'a@example.com',
        'farmType': 'Mixed Crops',
      }),
    });
    final updateStarted = Completer<void>();
    final updatePending = Completer<http.Response>();
    final auth = _makeService(prefs, (request) async {
      if (request.url.path == '/api/v1/auth/me') {
        return _successResponse(
          _userJson(
            fullName: 'Account A',
            email: 'a@example.com',
            farmingType: 'mixed_crops',
          ),
        );
      }
      if (request.url.path == '/api/v1/users/me' && request.method == 'PUT') {
        if (!updateStarted.isCompleted) updateStarted.complete();
        return updatePending.future;
      }
      if (request.url.path == '/api/v1/auth/login') {
        return _successResponse(
          _authData(
            token: 'token-b',
            user: _userJson(
              fullName: 'Account B',
              email: 'b@example.com',
              farmingType: 'fruits',
            ),
          ),
        );
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    addTearDown(auth.dispose);
    await auth.ready;
    await auth.validateSession();

    final updateFuture = auth.updateProfile(
      fullName: 'A Updated',
      email: 'a-updated@example.com',
      farmingType: 'vegetables',
      isAr: false,
    );
    await updateStarted.future;

    await auth.logout();
    expect(
      await auth.login(
        email: 'b@example.com',
        password: 'StrongPass123!',
        isAr: false,
      ),
      isNull,
    );
    expect(auth.currentUser?.email, 'b@example.com');

    updatePending.complete(
      _successResponse(
        _userJson(
          fullName: 'A Updated',
          email: 'a-updated@example.com',
          farmingType: 'vegetables',
        ),
      ),
    );
    final error = await updateFuture;

    expect(error, isNotNull);
    expect(auth.isLoggedIn, isTrue);
    expect(auth.isGuest, isFalse);
    expect(auth.currentUser?.name, 'Account B');
    expect(auth.currentUser?.email, 'b@example.com');
    expect(auth.currentUser?.farmType, 'Fruits');
    expect(secure['auth_user_access_token'], 'token-b');
    expect(secure['auth_user_profile'], contains('Account B'));
    expect(secure['auth_user_profile'], isNot(contains('A Updated')));
    expect(prefs.getBool('auth_guest_mode'), isFalse);
    expect(prefs.getString('selected_language'), 'ar');
  });

  test(
    'stale profile refresh cannot overwrite a completed profile update',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final secure = _mockSecure({
        'auth_user_access_token': 'stored-token',
        'auth_user_expires_at': _futureExpiry,
        'auth_user_profile': jsonEncode({
          'name': 'Old Name',
          'email': 'old@example.com',
          'farmType': 'Mixed Crops',
        }),
      });
      final refreshStarted = Completer<void>();
      final refreshPending = Completer<http.Response>();
      final auth = _makeService(prefs, (request) async {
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
          if (!refreshStarted.isCompleted) refreshStarted.complete();
          return refreshPending.future;
        }
        if (request.url.path == '/api/v1/users/me' && request.method == 'PUT') {
          return _successResponse(
            _userJson(
              fullName: 'Updated Farmer',
              email: 'updated@example.com',
              farmingType: 'vegetables',
            ),
          );
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      await auth.validateSession();

      final refreshFuture = auth.refreshProfile(isAr: false);
      await refreshStarted.future;
      final updateError = await auth.updateProfile(
        fullName: 'Updated Farmer',
        email: 'updated@example.com',
        farmingType: 'vegetables',
        isAr: false,
      );
      expect(updateError, isNull);
      expect(auth.currentUser?.name, 'Updated Farmer');

      refreshPending.complete(
        _successResponse(
          _userJson(
            fullName: 'Stale Farmer',
            email: 'stale@example.com',
            farmingType: 'fruits',
          ),
        ),
      );
      final refreshError = await refreshFuture;

      expect(refreshError, isNotNull);
      expect(auth.currentUser?.name, 'Updated Farmer');
      expect(auth.currentUser?.email, 'updated@example.com');
      expect(auth.currentUser?.farmType, 'Vegetables');
      expect(secure['auth_user_access_token'], 'stored-token');
      expect(secure['auth_user_profile'], contains('Updated Farmer'));
      expect(secure['auth_user_profile'], isNot(contains('Stale Farmer')));
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test(
    'logout clears updated profile when it preempts an in-flight profile write',
    () async {
      final prefs = await _makePrefs({'selected_language': 'ar'});
      final storage = _GatedSecureStorage(
        initial: {
          'auth_user_access_token': 'stored-token',
          'auth_user_expires_at': _futureExpiry,
          'auth_user_profile': jsonEncode({
            'name': 'Old Name',
            'email': 'old@example.com',
            'farmType': 'Mixed Crops',
          }),
        },
      );
      final auth = AuthService(
        prefs,
        secureStorage: storage,
        apiClient: ApiClient(
          baseUrl: _baseUrl,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/me') {
              return _successResponse(
                _userJson(
                  fullName: 'Old Name',
                  email: 'old@example.com',
                  farmingType: 'mixed_crops',
                ),
              );
            }
            if (request.url.path == '/api/v1/users/me' &&
                request.method == 'PUT') {
              return _successResponse(
                _userJson(
                  fullName: 'Updated Farmer',
                  email: 'updated@example.com',
                  farmingType: 'vegetables',
                ),
              );
            }
            fail('Unexpected request: ${request.method} ${request.url}');
          }),
        ),
      );
      addTearDown(auth.dispose);
      await auth.ready;
      await auth.validateSession();
      storage.holdWrite('auth_user_profile');

      final updateFuture = auth.updateProfile(
        fullName: 'Updated Farmer',
        email: 'updated@example.com',
        farmingType: 'vegetables',
        isAr: false,
      );
      await storage.writeStarted['auth_user_profile']!.future;
      final logoutFuture = auth.logout();
      storage.releaseWrite('auth_user_profile');
      final error = await updateFuture;
      await logoutFuture;

      expect(error, isNotNull);
      expect(auth.isLoggedIn, isFalse);
      expect(auth.isGuest, isFalse);
      expect(auth.canAccessApp, isFalse);
      expect(auth.currentUser, isNull);
      expect(auth.sessionNotice, isNull);
      expect(storage.values, isEmpty);
      expect(prefs.getBool('auth_guest_mode'), isFalse);
      expect(prefs.getString('selected_language'), 'ar');
    },
  );

  test('login binds verified server user id to registered session tokens', () async {
    final prefs = await _makePrefs();
    final secure = _mockSecure();
    final auth = _makeService(prefs, (request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _successResponse(
          _authData(
            token: 'user-17-token',
            user: _userJson(id: 17, email: 'user17@example.com'),
          ),
        );
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    addTearDown(auth.dispose);
    await auth.ready;

    expect(auth.currentUserId, isNull);
    expect(await auth.beginRegisteredUserSession(), isNull);

    final error = await auth.login(
      email: 'user17@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );

    expect(error, isNull);
    expect(auth.isLoggedIn, isTrue);
    expect(auth.currentUserId, 17);
    expect(auth.currentUser?.id, 17);
    final storedProfile =
        jsonDecode(secure['auth_user_profile']!) as Map<String, dynamic>;
    expect(storedProfile['id'], 17);

    final session = await auth.beginRegisteredUserSession();
    expect(session, isNotNull);
    expect(session!.token, 'user-17-token');
    expect(session.userId, 17);
    expect(session.epoch, auth.sessionEpoch);
    expect(
      auth.isUserSessionCurrent(epoch: session.epoch, userId: 17),
      isTrue,
    );
    expect(
      auth.isUserSessionCurrent(epoch: session.epoch, userId: 18),
      isFalse,
    );

    await auth.logout();
    expect(auth.currentUserId, isNull);
    expect(await auth.beginRegisteredUserSession(), isNull);
    expect(
      auth.isUserSessionCurrent(epoch: session.epoch, userId: 17),
      isFalse,
    );
    expect(secure, isEmpty);
  });

  test(
    'cached account without server user id stays blocked until /auth/me verifies it',
    () async {
      final prefs = await _makePrefs();
      final secure = _mockSecure({
        'auth_user_access_token': 'stored-token',
        'auth_user_expires_at': _futureExpiry,
        'auth_user_profile': jsonEncode({
          'id': 0,
          'name': 'Cached Farmer',
          'email': 'cached@example.com',
          'farmType': 'Mixed Crops',
        }),
      });
      final validationPending = Completer<http.Response>();
      var requests = 0;
      final auth = _makeService(prefs, (request) async {
        requests++;
        if (request.url.path == '/api/v1/auth/me') {
          return validationPending.future;
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      await _waitFor(() => requests == 1);
      expect(requests, 1);
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUserId, isNull);
      expect(await auth.beginRegisteredUserSession(), isNull);
      expect(
        auth.isUserSessionCurrent(epoch: auth.sessionEpoch, userId: 1),
        isFalse,
      );

      validationPending.complete(
        _successResponse(
          _userJson(
            id: 9,
            fullName: 'Verified Farmer',
            email: 'cached@example.com',
          ),
        ),
      );
      await auth.validateSession();

      expect(auth.currentUserId, 9);
      expect(auth.currentUser?.id, 9);
      final storedProfile =
          jsonDecode(secure['auth_user_profile']!) as Map<String, dynamic>;
      expect(storedProfile['id'], 9);
      final session = await auth.beginRegisteredUserSession();
      expect(session, isNotNull);
      expect(session!.userId, 9);
      expect(session.token, 'stored-token');
    },
  );

  test('guest sessions cannot obtain a registered session snapshot', () async {
    final prefs = await _makePrefs();
    final secure = _mockSecure();
    final auth = _makeService(prefs, (request) async {
      if (request.url.path == '/api/v1/auth/guest') {
        return _successResponse(_guestData(), statusCode: 201);
      }
      fail('Unexpected request: ${request.method} ${request.url}');
    });
    addTearDown(auth.dispose);
    await auth.ready;

    await auth.continueAsGuest();
    expect(auth.isGuest, isTrue);
    expect(auth.currentUserId, isNull);
    expect(await auth.beginRegisteredUserSession(), isNull);
    expect(
      auth.isUserSessionCurrent(epoch: auth.sessionEpoch, userId: 1),
      isFalse,
    );
    await _waitFor(
      () => secure['auth_guest_access_token'] == 'guest-token',
    );
  });

  test(
    'handleUserSessionApiFailure expires only the current session for auth errors',
    () async {
      final prefs = await _makePrefs();
      final secure = _mockSecure();
      final auth = _makeService(prefs, (request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return _successResponse(
            _authData(user: _userJson(id: 5, email: 'user5@example.com')),
          );
        }
        fail('Unexpected request: ${request.method} ${request.url}');
      });
      addTearDown(auth.dispose);
      await auth.ready;
      expect(
        await auth.login(
          email: 'user5@example.com',
          password: 'StrongPass123!',
          isAr: false,
        ),
        isNull,
      );
      final session = await auth.beginRegisteredUserSession();
      expect(session, isNotNull);

      await auth.handleUserSessionApiFailure(
        session!.epoch,
        const ApiException('SERVICE_UNAVAILABLE', 'offline', statusCode: 503),
      );
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUserId, 5);
      expect(auth.sessionNotice, isNull);
      expect(secure['auth_user_access_token'], 'user-token');

      await auth.handleUserSessionApiFailure(
        session.epoch - 1,
        const ApiException('TOKEN_EXPIRED', 'expired', statusCode: 401),
      );
      expect(auth.isLoggedIn, isTrue);
      expect(auth.currentUserId, 5);

      await auth.handleUserSessionApiFailure(
        session.epoch,
        const ApiException('TOKEN_EXPIRED', 'expired', statusCode: 401),
      );
      expect(auth.isLoggedIn, isFalse);
      expect(auth.currentUserId, isNull);
      expect(auth.sessionNotice, 'TOKEN_EXPIRED');
      expect(secure, isEmpty);
      expect(await auth.beginRegisteredUserSession(), isNull);
      expect(
        auth.isUserSessionCurrent(epoch: session.epoch, userId: 5),
        isFalse,
      );
    },
  );
}
