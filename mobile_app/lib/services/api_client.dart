import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Resolves the backend base URL without baking secrets into the app.
class ApiConfig {
  static const _definedBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// Returns a normalized base URL, or `null` when the configuration is invalid.
  ///
  /// Debug builds fall back to the local development server. Release/profile
  /// builds require an explicit HTTPS `API_BASE_URL`.
  static String? resolveBaseUrl({
    bool? isDebug,
    bool? isWeb,
    TargetPlatform? platform,
    String? definedBaseUrl,
  }) {
    final debug = isDebug ?? kDebugMode;
    final web = isWeb ?? kIsWeb;
    final targetPlatform = platform ?? defaultTargetPlatform;
    final configured = (definedBaseUrl ?? _definedBaseUrl).trim();

    if (configured.isNotEmpty) {
      final normalized = configured.replaceFirst(RegExp(r'/+$'), '');
      final uri = Uri.tryParse(normalized);
      if (uri == null ||
          !uri.hasScheme ||
          uri.host.isEmpty ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        return null;
      }
      if (!debug && uri.scheme != 'https') return null;
      return normalized;
    }

    if (!debug) return null;
    if (web || targetPlatform != TargetPlatform.android) {
      return 'http://127.0.0.1:8000';
    }
    return 'http://10.0.2.2:8000';
  }
}

class ApiException implements Exception {
  const ApiException(
    this.code,
    this.message, {
    this.statusCode,
    this.details = const [],
  });

  final String code;
  final String message;
  final int? statusCode;
  final List<Map<String, dynamic>> details;

  @override
  String toString() => 'ApiException($code, status: $statusCode)';
}

/// Minimal HTTP client for the verified authentication contract.
class ApiClient {
  ApiClient({
    http.Client? httpClient,
    String? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) : _httpClient = httpClient ?? http.Client(),
       _baseUrl = baseUrl == null
           ? ApiConfig.resolveBaseUrl()
           : ApiConfig.resolveBaseUrl(definedBaseUrl: baseUrl),
       _timeout = timeout;

  final http.Client _httpClient;
  final String? _baseUrl;
  final Duration _timeout;

  static const _guestTimeout = Duration(seconds: 4);

  Future<Map<String, dynamic>> register({
    required String fullName,
    required String email,
    required String farmingType,
    required String password,
  }) {
    return _post(
      '/auth/register',
      body: {
        'full_name': fullName,
        'email': email,
        'farming_type': farmingType,
        'password': password,
        'confirm_password': password,
      },
    );
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) {
    return _post('/auth/login', body: {'email': email, 'password': password});
  }

  Future<Map<String, dynamic>> createGuest() {
    return _post('/auth/guest', timeout: _guestTimeout);
  }

  Future<Map<String, dynamic>> currentPrincipal(String accessToken) {
    return _send(method: 'GET', path: '/auth/me', accessToken: accessToken);
  }

  Future<Map<String, dynamic>> getProfile(String accessToken) {
    return _send(method: 'GET', path: '/users/me', accessToken: accessToken);
  }

  Future<Map<String, dynamic>> updateProfile(
    String accessToken, {
    String? fullName,
    String? email,
    String? farmingType,
  }) {
    final body = <String, dynamic>{};
    if (fullName != null) body['full_name'] = fullName;
    if (email != null) body['email'] = email;
    if (farmingType != null) body['farming_type'] = farmingType;
    return _send(
      method: 'PUT',
      path: '/users/me',
      accessToken: accessToken,
      body: body,
    );
  }

  Future<Map<String, dynamic>> createScan(
    String accessToken, {
    required String cropName,
    required String diseaseName,
    required double confidence,
    String? clientScanId,
    Map<String, dynamic>? diagnosisResult,
  }) {
    return _send(
      method: 'POST',
      path: '/scans',
      accessToken: accessToken,
      body: {
        'crop_name': cropName,
        'disease_name': diseaseName,
        'confidence': confidence,
        'client_scan_id': ?clientScanId,
        'diagnosis_result': diagnosisResult ?? <String, dynamic>{},
      },
    );
  }

  Future<Map<String, dynamic>> listScans(
    String accessToken, {
    int limit = 100,
    int offset = 0,
  }) {
    final query = Uri(
      queryParameters: {'limit': '$limit', 'offset': '$offset'},
    ).query;
    return _send(
      method: 'GET',
      path: '/scans?$query',
      accessToken: accessToken,
    );
  }

  Future<Map<String, dynamic>> deleteScan(String accessToken, int scanId) {
    return _send(
      method: 'DELETE',
      path: '/scans/$scanId',
      accessToken: accessToken,
    );
  }

  /// Sends a chat message to the AI assistant backend.
  ///
  /// [sessionId] is optional: when omitted the backend creates a new session.
  /// [context] carries the optional on-device diagnosis context (crop, disease,
  /// confidence, top predictions). Local image paths and bytes are never sent.
  Future<Map<String, dynamic>> assistantChat({
    required String accessToken,
    required String message,
    String? language,
    Map<String, dynamic>? context,
    String? sessionId,
    Duration? timeout,
  }) {
    final body = <String, dynamic>{'message': message};
    if (language != null && language.isNotEmpty) body['language'] = language;
    if (context != null) body['context'] = context;
    if (sessionId != null && sessionId.isNotEmpty) {
      body['session_id'] = sessionId;
    }
    return _send(
      method: 'POST',
      path: '/assistant/chat',
      accessToken: accessToken,
      body: body,
      timeout: timeout,
    );
  }

  Future<Map<String, dynamic>> _post(
    String path, {
    Map<String, dynamic>? body,
    Duration? timeout,
  }) {
    return _send(method: 'POST', path: path, body: body, timeout: timeout);
  }

  Future<Map<String, dynamic>> _send({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    String? accessToken,
    Duration? timeout,
  }) async {
    final baseUrl = _baseUrl;
    if (baseUrl == null) {
      throw const ApiException(
        'API_NOT_CONFIGURED',
        'The backend API base URL is not configured.',
      );
    }

    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (accessToken != null) {
      headers['Authorization'] = 'Bearer $accessToken';
    }

    final uri = Uri.parse('$baseUrl/api/v1$path');
    final encodedBody = body == null ? null : jsonEncode(body);
    late http.Response response;
    try {
      final request = switch (method) {
        'GET' => _httpClient.get(uri, headers: headers),
        'PUT' => _httpClient.put(uri, headers: headers, body: encodedBody),
        'DELETE' => _httpClient.delete(uri, headers: headers),
        _ => _httpClient.post(uri, headers: headers, body: encodedBody),
      };
      response = await request.timeout(timeout ?? _timeout);
    } on TimeoutException {
      throw const ApiException('NETWORK_TIMEOUT', 'The request timed out.');
    } on http.ClientException {
      throw const ApiException(
        'NETWORK_ERROR',
        'Could not connect to the server.',
      );
    } catch (_) {
      throw const ApiException(
        'NETWORK_ERROR',
        'Could not connect to the server.',
      );
    }

    Map<String, dynamic>? decoded;
    if (response.bodyBytes.isNotEmpty) {
      try {
        final value = jsonDecode(utf8.decode(response.bodyBytes));
        if (value is Map<String, dynamic>) decoded = value;
      } on FormatException {
        decoded = null;
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded?['error'];
      var code = response.statusCode >= 500
          ? 'SERVICE_UNAVAILABLE'
          : 'HTTP_ERROR';
      var message = 'The request could not be completed.';
      final details = <Map<String, dynamic>>[];
      if (error is Map) {
        if (error['code'] is String) code = error['code'] as String;
        if (error['message'] is String) message = error['message'] as String;
        final rawDetails = error['details'];
        if (rawDetails is List) {
          for (final entry in rawDetails) {
            if (entry is Map) {
              details.add(Map<String, dynamic>.from(entry));
            }
          }
        }
      }
      throw ApiException(
        code,
        message,
        statusCode: response.statusCode,
        details: details,
      );
    }

    final data = decoded?['data'];
    if (decoded?['success'] != true || data is! Map) {
      throw ApiException(
        'INVALID_RESPONSE',
        'The server returned an unexpected response.',
        statusCode: response.statusCode,
      );
    }
    return Map<String, dynamic>.from(data);
  }

  void close() => _httpClient.close();
}
