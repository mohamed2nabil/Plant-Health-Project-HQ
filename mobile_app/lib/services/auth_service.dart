import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

class UserAccount {
  const UserAccount({
    this.id,
    required this.name,
    required this.email,
    this.farmType = 'Mixed Crops',
  });

  final int? id;
  final String name;
  final String email;
  final String farmType;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'farmType': farmType,
  };

  factory UserAccount.fromJson(Map<String, dynamic> json) => UserAccount(
    id: _parseUserId(json['id']),
    name: (json['name'] as String?) ?? 'Farmer',
    email: (json['email'] as String?) ?? '',
    farmType: (json['farmType'] as String?) ?? 'Mixed Crops',
  );

  factory UserAccount.fromApiUser(Map<String, dynamic> json) {
    final fullName = (json['full_name'] as String?)?.trim();
    final email = (json['email'] as String?)?.trim();
    return UserAccount(
      id: _parseUserId(json['id']),
      name: (fullName == null || fullName.isEmpty) ? 'Farmer' : fullName,
      email: email ?? '',
      farmType: _farmingTypeDisplayName(json['farming_type'] as String?),
    );
  }

  static int? _parseUserId(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    final value = raw.toInt();
    return value > 0 && value == raw ? value : null;
  }

  static String _farmingTypeDisplayName(String? code) {
    switch (code) {
      case 'fruits':
        return 'Fruits';
      case 'vegetables':
        return 'Vegetables';
      case 'field_crops':
        return 'Field Crops';
      case 'mixed_crops':
      default:
        return 'Mixed Crops';
    }
  }
}

class RegisteredUserSession {
  const RegisteredUserSession({
    required this.token,
    required this.userId,
    required this.epoch,
  });

  final String token;
  final int userId;
  final int epoch;
}

class AuthService extends ChangeNotifier {
  AuthService(
    this._prefs, {
    FlutterSecureStorage? secureStorage,
    ApiClient? apiClient,
  }) : _storage = secureStorage ?? const FlutterSecureStorage(),
       _api = apiClient ?? ApiClient(),
       _ownsApi = apiClient == null {
    _isGuest = _prefs.getBool(_guestModeKey) ?? false;
    ready = _restoreSession();
  }

  final SharedPreferences _prefs;
  final FlutterSecureStorage _storage;
  final ApiClient _api;
  final bool _ownsApi;

  /// Completes when the locally stored session has been loaded.
  ///
  /// Remote validation via `/auth/me` runs in the background so a missing
  /// network connection never blocks startup.
  late final Future<void> ready;

  // Legacy local-only auth keys. They stored plaintext passwords and cannot be
  // migrated to backend credentials; only these keys are removed.
  static const _legacyCurrentUserKey = 'auth_current_user';
  static const _legacyRegisteredUsersKey = 'auth_registered_users';

  // Local guest mode preference. This is not a credential.
  static const _guestModeKey = 'auth_guest_mode';

  // Secure storage keys. User and guest tokens are kept fully separate.
  static const _userTokenKey = 'auth_user_access_token';
  static const _userExpiryKey = 'auth_user_expires_at';
  static const _userProfileKey = 'auth_user_profile';
  static const _guestTokenKey = 'auth_guest_access_token';
  static const _guestExpiryKey = 'auth_guest_expires_at';

  UserAccount? _currentUser;
  bool _isGuest = false;
  String? _sessionNotice;
  int _sessionEpoch = 0;
  int _profileMutationEpoch = 0;
  Future<void>? _validationInFlight;
  bool _disposed = false;

  // Serializes every secure-storage/preference mutation so writes from an
  // older session cannot interleave with a newer session's clearing.
  Future<void> _storageQueue = Future<void>.value();

  UserAccount? get currentUser => _currentUser;
  int? get currentUserId => _currentUser?.id;
  int get sessionEpoch => _sessionEpoch;
  bool get isLoggedIn => _currentUser != null;
  bool get isGuest => _isGuest;
  bool get canAccessApp => isLoggedIn || _isGuest;

  /// Returns a token-bound snapshot only for a registered user whose server
  /// user ID is already cached. Guest and logged-out sessions return null.
  Future<RegisteredUserSession?> beginRegisteredUserSession() async {
    if (_disposed || _currentUser == null || _isGuest) return null;
    final userId = _currentUser?.id;
    if (userId == null) return null;
    final epoch = _sessionEpoch;
    final token = await _synchronized<String?>(() async {
      if (_disposed ||
          epoch != _sessionEpoch ||
          _isGuest ||
          _currentUser?.id != userId) {
        return null;
      }
      return _readSecure(_userTokenKey);
    });
    if (_disposed ||
        epoch != _sessionEpoch ||
        _isGuest ||
        _currentUser?.id != userId ||
        token == null ||
        token.isEmpty) {
      return null;
    }
    return RegisteredUserSession(token: token, userId: userId, epoch: epoch);
  }

  bool isUserSessionCurrent({required int epoch, required int userId}) {
    return !_disposed &&
        epoch == _sessionEpoch &&
        !_isGuest &&
        _currentUser?.id == userId;
  }

  Future<void> handleUserSessionApiFailure(
    int epoch,
    ApiException error,
  ) async {
    if (_disposed || epoch != _sessionEpoch) return;
    if (_isUserSessionAuthFailure(error)) {
      await _expireUserSession(epoch, error.code);
    }
  }

  /// Error code explaining why a stored session ended, if any.
  String? get sessionNotice => _sessionNotice;

  /// Returns and clears the pending session-ended notice.
  String? takeSessionNotice() {
    final notice = _sessionNotice;
    _sessionNotice = null;
    return notice;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _storageQueue = _storageQueue.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  bool _isExpired(String? expiresAtRaw) {
    if (expiresAtRaw == null || expiresAtRaw.isEmpty) return false;
    final expiry = DateTime.tryParse(expiresAtRaw);
    if (expiry == null) return true;
    return !expiry.toUtc().isAfter(DateTime.now().toUtc());
  }

  Future<String?> _readSecure(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteSecure(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      return;
    }
  }

  Future<void> _clearUserSecureData() async {
    await _deleteSecure(_userTokenKey);
    await _deleteSecure(_userExpiryKey);
    await _deleteSecure(_userProfileKey);
  }

  Future<void> _clearGuestSecureData() async {
    await _deleteSecure(_guestTokenKey);
    await _deleteSecure(_guestExpiryKey);
  }

  Future<void> _restoreSession() async {
    final epoch = _sessionEpoch;

    // Remove legacy local-only auth keys (which contained plaintext
    // passwords). Scan history and unrelated preferences are not touched.
    await _prefs.remove(_legacyRegisteredUsersKey);
    await _prefs.remove(_legacyCurrentUserKey);
    if (epoch != _sessionEpoch || _disposed) return;

    UserAccount? restoredAccount;
    var guestModeEnabled = _isGuest;
    var validateAfterRestore = false;

    final handled = await _synchronized<bool>(() async {
      if (_disposed || epoch != _sessionEpoch) return false;

      final token = await _readSecure(_userTokenKey);
      final expiry = await _readSecure(_userExpiryKey);
      final profileRaw = await _readSecure(_userProfileKey);
      if (_disposed || epoch != _sessionEpoch) return false;

      UserAccount? account;
      if (token != null &&
          token.isNotEmpty &&
          profileRaw != null &&
          profileRaw.isNotEmpty &&
          !_isExpired(expiry)) {
        try {
          final decoded = jsonDecode(profileRaw);
          if (decoded is Map<String, dynamic>) {
            account = UserAccount.fromJson(decoded);
          }
        } catch (_) {
          account = null;
        }
      }

      if (account != null) {
        await _clearGuestSecureData();
        await _prefs.setBool(_guestModeKey, false);
        if (_disposed || epoch != _sessionEpoch) return false;
        restoredAccount = account;
        guestModeEnabled = false;
        validateAfterRestore = true;
        return true;
      }

      if (token != null || profileRaw != null || expiry != null) {
        await _clearUserSecureData();
      }
      if (_disposed || epoch != _sessionEpoch) return false;

      restoredAccount = null;
      guestModeEnabled = _isGuest;
      if (guestModeEnabled) {
        final guestToken = await _readSecure(_guestTokenKey);
        final guestExpiry = await _readSecure(_guestExpiryKey);
        if (_disposed || epoch != _sessionEpoch) return false;
        if (guestToken != null &&
            guestToken.isNotEmpty &&
            !_isExpired(guestExpiry)) {
          validateAfterRestore = true;
          return true;
        }
        await _clearGuestSecureData();
      } else {
        await _clearGuestSecureData();
      }
      if (_disposed || epoch != _sessionEpoch) return false;
      return true;
    });

    if (_disposed || epoch != _sessionEpoch || !handled) return;

    _currentUser = restoredAccount;
    _isGuest = guestModeEnabled;
    _notify();
    if (validateAfterRestore) {
      unawaited(validateSession());
    }
  }

  /// Re-validates the stored user or guest session with `GET /auth/me`.
  ///
  /// Network/timeout/5xx errors keep the cached session usable offline. Auth
  /// failures clear only the stored token (never local scan history).
  Future<void> validateSession() {
    final existing = _validationInFlight;
    if (existing != null) return existing;
    final future = _validateSession().whenComplete(() {
      _validationInFlight = null;
    });
    _validationInFlight = future;
    return future;
  }

  Future<void> _validateSession() async {
    final epoch = _sessionEpoch;

    if (_currentUser != null) {
      final token = await _synchronized<String?>(() async {
        if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
          return null;
        }
        return _readSecure(_userTokenKey);
      });
      if (_disposed ||
          epoch != _sessionEpoch ||
          token == null ||
          token.isEmpty) {
        return;
      }
      final profileEpoch = _profileMutationEpoch;
      try {
        final data = await _api.currentPrincipal(token);
        if (_disposed || epoch != _sessionEpoch) return;
        if (data['principal_type'] != 'user') {
          await _expireUserSession(epoch, 'INVALID_TOKEN');
          return;
        }
        final account = UserAccount.fromApiUser(data);
        await _applyProfileRefresh(account, epoch, profileEpoch);
      } on ApiException catch (error) {
        if (_disposed || epoch != _sessionEpoch) return;
        if (_isUserSessionAuthFailure(error)) {
          await _expireUserSession(epoch, error.code);
        }
        // Offline/timeout/5xx/rate-limit errors keep the cached session usable.
      } catch (_) {
        // Unexpected transport or response shape: keep offline access intact.
      }
      return;
    }

    if (_isGuest) {
      final token = await _synchronized<String?>(() async {
        if (_disposed || epoch != _sessionEpoch || !_isGuest) return null;
        return _readSecure(_guestTokenKey);
      });
      if (_disposed ||
          epoch != _sessionEpoch ||
          !_isGuest ||
          token == null ||
          token.isEmpty) {
        return;
      }
      try {
        final data = await _api.currentPrincipal(token);
        if (_disposed || epoch != _sessionEpoch || !_isGuest) return;
        if (data['principal_type'] != 'guest') {
          await _synchronized<void>(() async {
            if (_disposed || epoch != _sessionEpoch || !_isGuest) return;
            await _clearGuestSecureData();
          });
          return;
        }
        final expiresAt = data['expires_at'];
        if (expiresAt is String && expiresAt.isNotEmpty) {
          await _synchronized<void>(() async {
            if (_disposed || epoch != _sessionEpoch || !_isGuest) return;
            try {
              await _storage.write(key: _guestExpiryKey, value: expiresAt);
            } catch (_) {
              // Keep the existing cached expiry if storage refresh fails.
            }
          });
        }
      } on ApiException catch (error) {
        if (_disposed || epoch != _sessionEpoch || !_isGuest) return;
        if (error.statusCode == 401 ||
            error.statusCode == 403 ||
            _isSessionAuthCode(error.code)) {
          // Keep local guest mode active; only the stale guest token is cleared.
          await _synchronized<void>(() async {
            if (_disposed || epoch != _sessionEpoch || !_isGuest) return;
            await _clearGuestSecureData();
          });
        }
      } catch (_) {
        // Offline-safe for guest local mode.
      }
    }
  }

  bool _isSessionAuthCode(String code) =>
      code == 'TOKEN_EXPIRED' ||
      code == 'INVALID_TOKEN' ||
      code == 'NOT_AUTHENTICATED';

  bool _isUserSessionAuthFailure(ApiException error) =>
      error.statusCode == 401 ||
      _isSessionAuthCode(error.code) ||
      error.code == 'ACCOUNT_DISABLED';

  Future<void> _expireUserSession(int epoch, String code) async {
    if (_disposed || epoch != _sessionEpoch) return;
    _sessionEpoch++;
    final expireEpoch = _sessionEpoch;
    _currentUser = null;
    await _synchronized<void>(() async {
      await _clearUserSecureData();
    });
    if (_disposed || expireEpoch != _sessionEpoch) return;
    _sessionNotice = code;
    _notify();
  }

  String _supersededError(bool isAr) =>
      authErrorMessage('AUTH_SUPERSEDED', isAr: isAr);

  Future<String?> _readUserTokenForProfile(int epoch) {
    return _synchronized<String?>(() async {
      if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
        return null;
      }
      return _readSecure(_userTokenKey);
    });
  }

  Future<bool> _applyProfileRefresh(
    UserAccount account,
    int epoch,
    int profileEpoch,
  ) async {
    final applied = await _synchronized<bool>(() async {
      if (_disposed ||
          epoch != _sessionEpoch ||
          _currentUser == null ||
          profileEpoch != _profileMutationEpoch) {
        return false;
      }
      try {
        await _storage.write(
          key: _userProfileKey,
          value: jsonEncode(account.toJson()),
        );
      } catch (_) {
        // Keep the refreshed in-memory profile if caching fails.
      }
      if (_disposed ||
          epoch != _sessionEpoch ||
          _currentUser == null ||
          profileEpoch != _profileMutationEpoch) {
        return false;
      }
      _currentUser = account;
      return true;
    });
    if (applied && !_disposed && epoch == _sessionEpoch) {
      _notify();
    }
    return applied;
  }

  Future<bool> _applyProfileUpdate(
    UserAccount account,
    int epoch,
    int attemptProfileEpoch,
  ) async {
    final applied = await _synchronized<bool>(() async {
      if (_disposed ||
          epoch != _sessionEpoch ||
          _currentUser == null ||
          attemptProfileEpoch != _profileMutationEpoch) {
        return false;
      }
      // Invalidate profile reads started before or during this update.
      _profileMutationEpoch++;
      try {
        await _storage.write(
          key: _userProfileKey,
          value: jsonEncode(account.toJson()),
        );
      } catch (_) {
        // Keep the updated in-memory profile if caching fails.
      }
      if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
        return false;
      }
      _currentUser = account;
      return true;
    });
    if (applied && !_disposed && epoch == _sessionEpoch) {
      _notify();
    }
    return applied;
  }

  /// Loads the registered user's profile via `GET /api/v1/users/me`.
  Future<String?> refreshProfile({required bool isAr}) async {
    if (_disposed || _currentUser == null || _isGuest) {
      return authErrorMessage('REGISTERED_ACCOUNT_REQUIRED', isAr: isAr);
    }
    final epoch = _sessionEpoch;
    final profileEpoch = _profileMutationEpoch;
    final token = await _readUserTokenForProfile(epoch);
    if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
      return _supersededError(isAr);
    }
    if (token == null || token.isEmpty) {
      return authErrorMessage('NOT_AUTHENTICATED', isAr: isAr);
    }
    try {
      final data = await _api.getProfile(token);
      if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
        return _supersededError(isAr);
      }
      final account = UserAccount.fromApiUser(data);
      final applied = await _applyProfileRefresh(account, epoch, profileEpoch);
      if (!applied) return _supersededError(isAr);
      return null;
    } on ApiException catch (error) {
      if (_disposed || epoch != _sessionEpoch) {
        return _supersededError(isAr);
      }
      if (_isUserSessionAuthFailure(error)) {
        await _expireUserSession(epoch, error.code);
      }
      return authErrorMessage(error.code, isAr: isAr);
    } catch (_) {
      if (_disposed || epoch != _sessionEpoch) {
        return _supersededError(isAr);
      }
      return authErrorMessage('UNKNOWN', isAr: isAr);
    }
  }

  /// Updates the registered user's profile via `PUT /api/v1/users/me`.
  Future<String?> updateProfile({
    String? fullName,
    String? email,
    String? farmingType,
    required bool isAr,
  }) async {
    if (_disposed || _currentUser == null || _isGuest) {
      return authErrorMessage('REGISTERED_ACCOUNT_REQUIRED', isAr: isAr);
    }
    final epoch = _sessionEpoch;
    final attemptProfileEpoch = ++_profileMutationEpoch;
    final token = await _readUserTokenForProfile(epoch);
    if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
      return _supersededError(isAr);
    }
    if (token == null || token.isEmpty) {
      return authErrorMessage('NOT_AUTHENTICATED', isAr: isAr);
    }
    try {
      final data = await _api.updateProfile(
        token,
        fullName: fullName?.trim(),
        email: email?.trim(),
        farmingType: farmingType?.trim(),
      );
      if (_disposed || epoch != _sessionEpoch || _currentUser == null) {
        return _supersededError(isAr);
      }
      final account = UserAccount.fromApiUser(data);
      final applied = await _applyProfileUpdate(
        account,
        epoch,
        attemptProfileEpoch,
      );
      if (!applied) return _supersededError(isAr);
      return null;
    } on ApiException catch (error) {
      if (_disposed || epoch != _sessionEpoch) {
        return _supersededError(isAr);
      }
      if (_isUserSessionAuthFailure(error)) {
        await _expireUserSession(epoch, error.code);
      }
      return authErrorMessage(error.code, isAr: isAr);
    } catch (_) {
      if (_disposed || epoch != _sessionEpoch) {
        return _supersededError(isAr);
      }
      return authErrorMessage('UNKNOWN', isAr: isAr);
    }
  }

  /// Stores a user session only if no session-changing action occurred while
  /// the authentication request was in flight.
  Future<bool> _commitUserSession(
    Map<String, dynamic> data,
    int attemptEpoch,
  ) async {
    final token = data['access_token'];
    final expiresAt = data['expires_at'];
    final userJson = data['user'];
    if (token is! String ||
        token.isEmpty ||
        expiresAt is! String ||
        expiresAt.isEmpty ||
        userJson is! Map) {
      throw const ApiException(
        'INVALID_RESPONSE',
        'The server returned an unexpected response.',
      );
    }

    final account = UserAccount.fromApiUser(
      Map<String, dynamic>.from(userJson),
    );
    final profileJson = jsonEncode(account.toJson());

    return _synchronized<bool>(() async {
      if (_disposed || attemptEpoch != _sessionEpoch) return false;
      _sessionEpoch++;
      final commitEpoch = _sessionEpoch;
      var superseded = false;
      try {
        await _storage.write(key: _userTokenKey, value: token);
        superseded = _disposed || commitEpoch != _sessionEpoch;
        if (!superseded) {
          await _storage.write(key: _userExpiryKey, value: expiresAt);
          superseded = _disposed || commitEpoch != _sessionEpoch;
        }
        if (!superseded) {
          await _storage.write(key: _userProfileKey, value: profileJson);
          superseded = _disposed || commitEpoch != _sessionEpoch;
        }
        if (!superseded) {
          await _clearGuestSecureData();
          superseded = _disposed || commitEpoch != _sessionEpoch;
        }
        if (!superseded) {
          await _prefs.setBool(_guestModeKey, false);
          superseded = _disposed || commitEpoch != _sessionEpoch;
        }
      } catch (_) {
        await _clearUserSecureData();
        rethrow;
      }
      if (superseded) {
        if (_disposed) {
          await _clearUserSecureData();
        }
        return false;
      }
      _sessionNotice = null;
      _currentUser = account;
      _isGuest = false;
      _notify();
      return true;
    });
  }

  /// Registers a new user via `POST /api/v1/auth/register`.
  Future<String?> register({
    required String name,
    required String email,
    required String password,
    required String farmType,
    required bool isAr,
  }) async {
    final attemptEpoch = _sessionEpoch;
    try {
      final data = await _api.register(
        fullName: name.trim(),
        email: email.trim(),
        farmingType: farmType,
        password: password,
      );
      final committed = await _commitUserSession(data, attemptEpoch);
      if (!committed) return authErrorMessage('AUTH_SUPERSEDED', isAr: isAr);
      return null;
    } on ApiException catch (error) {
      return authErrorMessage(error.code, isAr: isAr);
    } catch (_) {
      return authErrorMessage('UNKNOWN', isAr: isAr);
    }
  }

  /// Logs in via `POST /api/v1/auth/login`.
  Future<String?> login({
    required String email,
    required String password,
    required bool isAr,
  }) async {
    final attemptEpoch = _sessionEpoch;
    try {
      final data = await _api.login(email: email.trim(), password: password);
      final committed = await _commitUserSession(data, attemptEpoch);
      if (!committed) return authErrorMessage('AUTH_SUPERSEDED', isAr: isAr);
      return null;
    } on ApiException catch (error) {
      return authErrorMessage(error.code, isAr: isAr);
    } catch (_) {
      return authErrorMessage('UNKNOWN', isAr: isAr);
    }
  }

  /// Enables local guest mode immediately, then tries to obtain a temporary
  /// guest token in the background. Offline use stays fully functional.
  Future<void> continueAsGuest() async {
    _sessionEpoch++;
    final epoch = _sessionEpoch;
    await _synchronized<void>(() async {
      if (_disposed || epoch != _sessionEpoch) return;
      await _clearUserSecureData();
      if (_disposed || epoch != _sessionEpoch) return;
      await _prefs.setBool(_guestModeKey, true);
      if (_disposed || epoch != _sessionEpoch) return;
      _currentUser = null;
      _isGuest = true;
      _sessionNotice = null;
      _notify();
    });
    if (!_disposed && epoch == _sessionEpoch && _isGuest) {
      unawaited(_ensureGuestSession(epoch));
    }
  }

  Future<void> _ensureGuestSession(int epoch) async {
    try {
      final shouldFetch = await _synchronized<bool>(() async {
        if (_disposed ||
            epoch != _sessionEpoch ||
            !_isGuest ||
            _currentUser != null) {
          return false;
        }

        final existingToken = await _readSecure(_guestTokenKey);
        final existingExpiry = await _readSecure(_guestExpiryKey);
        if (_disposed || epoch != _sessionEpoch) return false;
        if (existingToken != null &&
            existingToken.isNotEmpty &&
            !_isExpired(existingExpiry)) {
          return false;
        }

        await _clearGuestSecureData();
        if (_disposed ||
            epoch != _sessionEpoch ||
            !_isGuest ||
            _currentUser != null) {
          return false;
        }
        return true;
      });
      if (!shouldFetch) return;

      final data = await _api.createGuest();
      if (_disposed ||
          epoch != _sessionEpoch ||
          !_isGuest ||
          _currentUser != null) {
        return;
      }

      final token = data['access_token'];
      final expiresAt = data['expires_at'];
      if (token is! String ||
          token.isEmpty ||
          expiresAt is! String ||
          expiresAt.isEmpty) {
        return;
      }
      await _synchronized<void>(() async {
        if (_disposed ||
            epoch != _sessionEpoch ||
            !_isGuest ||
            _currentUser != null) {
          return;
        }
        await _storage.write(key: _guestTokenKey, value: token);
        if (_disposed || epoch != _sessionEpoch || !_isGuest) {
          await _clearGuestSecureData();
          return;
        }
        await _storage.write(key: _guestExpiryKey, value: expiresAt);
        if (_disposed || epoch != _sessionEpoch || !_isGuest) {
          await _clearGuestSecureData();
        }
      });
    } catch (_) {
      // Offline/backend errors leave local guest mode fully usable.
    }
  }

  /// Clears local session tokens only. Local scan history and preferences stay.
  Future<void> logout() async {
    _sessionEpoch++;
    _sessionNotice = null;
    _currentUser = null;
    _isGuest = false;
    _notify();
    await _synchronized<void>(() async {
      await _clearUserSecureData();
      await _clearGuestSecureData();
      await _prefs.setBool(_guestModeKey, false);
    });
  }

  static String authErrorMessage(String code, {required bool isAr}) {
    switch (code) {
      case 'INVALID_CREDENTIALS':
        return isAr
            ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة'
            : 'Invalid email or password.';
      case 'EMAIL_ALREADY_REGISTERED':
        return isAr
            ? 'هذا البريد الإلكتروني مسجل بالفعل'
            : 'This email is already registered.';
      case 'INVALID_FARMING_TYPE':
        return isAr
            ? 'نوع الزراعة المختار غير مدعوم حاليًا'
            : 'The selected farming type is not available.';
      case 'VALIDATION_ERROR':
        return isAr
            ? 'يرجى التحقق من البيانات المدخلة'
            : 'Please check the entered data.';
      case 'TOKEN_EXPIRED':
      case 'INVALID_TOKEN':
      case 'NOT_AUTHENTICATED':
        return isAr
            ? 'انتهت صلاحية الجلسة، يرجى تسجيل الدخول مجددًا'
            : 'Your session has expired. Please sign in again.';
      case 'ACCOUNT_DISABLED':
        return isAr ? 'هذا الحساب معطل' : 'This account is disabled.';
      case 'REGISTERED_ACCOUNT_REQUIRED':
        return isAr
            ? 'هذه الميزة تتطلب حسابًا مسجلًا'
            : 'This feature requires a registered account.';
      case 'SCAN_NOT_FOUND':
        return isAr
            ? 'لم يتم العثور على سجل الفحص.'
            : 'The scan record was not found.';
      case 'SCAN_CONFLICT':
        return isAr
            ? 'يوجد سجل فحص مختلف على الخادم بالمعرّف نفسه.'
            : 'A different scan on the server already uses this identifier.';
      case 'SYNC_UNRESOLVED':
        return isAr
            ? 'تعذر تأكيد حالة هذا الفحص على الخادم بعد. يرجى المحاولة لاحقًا.'
            : 'This scan could not be confirmed on the server yet. Please try again later.';
      case 'RATE_LIMITED':
        return isAr
            ? 'محاولات كثيرة جدًا. يرجى الانتظار قليلًا ثم إعادة المحاولة.'
            : 'Too many attempts. Please wait and try again.';
      case 'REQUEST_TOO_LARGE':
        return isAr
            ? 'حجم البيانات المرسلة كبير جدًا.'
            : 'The request is too large.';
      case 'NETWORK_TIMEOUT':
      case 'NETWORK_ERROR':
        return isAr
            ? 'لا يوجد اتصال بالإنترنت. يرجى التحقق من الاتصال وإعادة المحاولة.'
            : 'No internet connection. Please check your connection and try again.';
      case 'DATABASE_NOT_CONFIGURED':
      case 'SERVICE_UNAVAILABLE':
      case 'HTTP_ERROR':
      case 'INVALID_RESPONSE':
        return isAr
            ? 'الخدمة غير متاحة مؤقتًا. يرجى المحاولة لاحقًا.'
            : 'The service is temporarily unavailable. Please try again later.';
      case 'API_NOT_CONFIGURED':
        return isAr
            ? 'عنوان الخادم غير مهيأ.'
            : 'The server address is not configured.';
      case 'AI_PROVIDER_UNAVAILABLE':
        return isAr
            ? 'المساعد الذكي غير متاح مؤقتًا. يرجى المحاولة لاحقًا.'
            : 'The AI assistant is temporarily unavailable. Please try again later.';
      case 'AI_PROVIDER_TIMEOUT':
        return isAr
            ? 'استغرق المساعد الذكي وقتًا طويلاً للاستجابة. يرجى المحاولة لاحقًا.'
            : 'The AI assistant took too long to respond. Please try again later.';
      case 'AI_PROVIDER_RATE_LIMITED':
        return isAr
            ? 'المساعد الذكي مشغول حاليًا. يرجى الانتظار قليلاً ثم إعادة المحاولة.'
            : 'The AI assistant is busy right now. Please try again in a moment.';
      case 'AI_PROVIDER_MALFORMED_RESPONSE':
        return isAr
            ? 'عاد المساعد الذكي بردود غير متوقعة. يرجى المحاولة لاحقًا.'
            : 'The AI assistant returned an unexpected response. Please try again later.';
      default:
        return isAr
            ? 'تعذر إكمال الطلب. يرجى المحاولة مرة أخرى.'
            : 'Could not complete the request. Please try again.';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_ownsApi) _api.close();
    super.dispose();
  }
}
