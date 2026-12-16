import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UserAccount {
  const UserAccount({
    required this.name,
    required this.email,
    this.farmType = 'Mixed Crops',
  });

  final String name;
  final String email;
  final String farmType;

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'farmType': farmType,
      };

  factory UserAccount.fromJson(Map<String, dynamic> json) => UserAccount(
        name: (json['name'] as String?) ?? 'Farmer',
        email: (json['email'] as String?) ?? '',
        farmType: (json['farmType'] as String?) ?? 'Mixed Crops',
      );
}

class AuthService extends ChangeNotifier {
  AuthService(this._prefs) {
    _loadSession();
  }

  final SharedPreferences _prefs;

  static const _currentUserKey = 'auth_current_user';
  static const _registeredUsersKey = 'auth_registered_users';
  static const _guestModeKey = 'auth_guest_mode';

  UserAccount? _currentUser;
  bool _isGuest = false;

  UserAccount? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get isGuest => _isGuest;
  bool get canAccessApp => isLoggedIn || _isGuest;

  void _loadSession() {
    final userRaw = _prefs.getString(_currentUserKey);
    if (userRaw != null && userRaw.isNotEmpty) {
      try {
        _currentUser = UserAccount.fromJson(
          jsonDecode(userRaw) as Map<String, dynamic>,
        );
      } catch (_) {
        _currentUser = null;
      }
    }
    _isGuest = _prefs.getBool(_guestModeKey) ?? false;
  }

  Map<String, dynamic> _getUsersMap() {
    final raw = _prefs.getString(_registeredUsersKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Registers a new user locally (ready to wire to POST /api/v1/auth/register later)
  Future<String?> register({
    required String name,
    required String email,
    required String password,
    required String farmType,
    required bool isAr,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final normalizedEmail = email.trim().toLowerCase();
    final users = _getUsersMap();

    if (users.containsKey(normalizedEmail)) {
      return isAr
          ? 'هذا البريد الإلكتروني مسجل بالفعل'
          : 'This email is already registered';
    }

    final account = UserAccount(
      name: name.trim(),
      email: normalizedEmail,
      farmType: farmType,
    );

    users[normalizedEmail] = {
      ...account.toJson(),
      'password': password,
    };

    await _prefs.setString(_registeredUsersKey, jsonEncode(users));
    await _prefs.setString(_currentUserKey, jsonEncode(account.toJson()));
    await _prefs.setBool(_guestModeKey, false);

    _currentUser = account;
    _isGuest = false;
    notifyListeners();
    return null;
  }

  /// Logs in an existing user (ready to wire to POST /api/v1/auth/login later)
  Future<String?> login({
    required String email,
    required String password,
    required bool isAr,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final normalizedEmail = email.trim().toLowerCase();
    final users = _getUsersMap();

    if (!users.containsKey(normalizedEmail)) {
      return isAr
          ? 'لا يوجد حساب مسجل بهذا البريد الإلكتروني'
          : 'No account found with this email';
    }

    final stored = users[normalizedEmail] as Map<String, dynamic>;
    if (stored['password'] != password) {
      return isAr ? 'كلمة المرور غير صحيحة' : 'Incorrect password';
    }

    final account = UserAccount.fromJson(stored);
    await _prefs.setString(_currentUserKey, jsonEncode(account.toJson()));
    await _prefs.setBool(_guestModeKey, false);

    _currentUser = account;
    _isGuest = false;
    notifyListeners();
    return null;
  }

  Future<void> continueAsGuest() async {
    await _prefs.setBool(_guestModeKey, true);
    _isGuest = true;
    notifyListeners();
  }

  Future<void> logout() async {
    await _prefs.remove(_currentUserKey);
    await _prefs.setBool(_guestModeKey, false);
    _currentUser = null;
    _isGuest = false;
    notifyListeners();
  }
}