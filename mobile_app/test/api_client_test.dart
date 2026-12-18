import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:multi_crop_disease_detector/services/api_client.dart';

void main() {
  group('ApiConfig.resolveBaseUrl', () {
    test('uses the Android emulator loopback in debug builds', () {
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: true,
          isWeb: false,
          platform: TargetPlatform.android,
          definedBaseUrl: '',
        ),
        'http://10.0.2.2:8000',
      );
    });

    test('uses localhost for other debug targets', () {
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: true,
          isWeb: false,
          platform: TargetPlatform.windows,
          definedBaseUrl: '',
        ),
        'http://127.0.0.1:8000',
      );
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: true,
          isWeb: true,
          platform: TargetPlatform.android,
          definedBaseUrl: '',
        ),
        'http://127.0.0.1:8000',
      );
    });

    test('accepts an explicit override and trims trailing slashes', () {
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: true,
          isWeb: false,
          platform: TargetPlatform.android,
          definedBaseUrl: ' http://192.168.1.20:8000/// ',
        ),
        'http://192.168.1.20:8000',
      );
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: false,
          definedBaseUrl: 'https://api.example.test/',
        ),
        'https://api.example.test',
      );
    });

    test('rejects insecure or missing configuration in release builds', () {
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: false,
          platform: TargetPlatform.android,
          definedBaseUrl: '',
        ),
        isNull,
      );
      expect(
        ApiConfig.resolveBaseUrl(
          isDebug: false,
          isWeb: false,
          platform: TargetPlatform.android,
          definedBaseUrl: 'http://10.0.2.2:8000',
        ),
        isNull,
      );
    });

    test('rejects invalid override values', () {
      for (final value in [
        'not a url',
        'ftp://example.test',
        'https://',
        'http:///path',
      ]) {
        expect(
          ApiConfig.resolveBaseUrl(
            isDebug: true,
            platform: TargetPlatform.android,
            definedBaseUrl: value,
          ),
          isNull,
          reason: 'expected "$value" to be rejected',
        );
      }
    });
  });

  group('ApiClient', () {
    test('register posts the contract body and parses the envelope', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'access_token': 'jwt-token'},
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.register(
        fullName: 'Amina Farmer',
        email: 'amina@example.com',
        farmingType: 'fruits',
        password: 'StrongPass123!',
      );

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/auth/register',
      );
      expect(captured.headers['Accept'], 'application/json');
      expect(captured.headers['Content-Type'], 'application/json');
      expect(jsonDecode(captured.body), {
        'full_name': 'Amina Farmer',
        'email': 'amina@example.com',
        'farming_type': 'fruits',
        'password': 'StrongPass123!',
        'confirm_password': 'StrongPass123!',
      });
      expect(data['access_token'], 'jwt-token');
    });

    test('login sends email and password only', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'access_token': 'jwt-token'},
            }),
            200,
          );
        }),
      );
      addTearDown(client.close);

      await client.login(
        email: 'amina@example.com',
        password: 'StrongPass123!',
      );

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/auth/login',
      );
      expect(jsonDecode(captured.body), {
        'email': 'amina@example.com',
        'password': 'StrongPass123!',
      });
    });

    test('guest posts without a body or content type', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'principal_type': 'guest',
                'access_token': 'guest-token',
                'expires_at': '2026-12-19T00:00:00Z',
              },
            }),
            201,
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.createGuest();

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/auth/guest',
      );
      expect(captured.body, isEmpty);
      expect(captured.headers.containsKey('Content-Type'), isFalse);
      expect(data['access_token'], 'guest-token');
    });

    test('currentPrincipal sends the bearer token to /auth/me', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'principal_type': 'user', 'id': 1},
            }),
            200,
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.currentPrincipal('user-jwt');

      expect(captured.method, 'GET');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/auth/me',
      );
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(data['id'], 1);
    });

    test('getProfile sends the bearer token to /users/me', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 1,
                'full_name': 'Amina Farmer',
                'email': 'amina@example.com',
                'farming_type': 'mixed_crops',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.getProfile('user-jwt');

      expect(captured.method, 'GET');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/users/me',
      );
      expect(captured.headers['Accept'], 'application/json');
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(captured.body, isEmpty);
      expect(data['full_name'], 'Amina Farmer');
    });

    test('updateProfile sends only approved fields to PUT /users/me', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 1,
                'full_name': 'Updated Farmer',
                'email': 'updated@example.com',
                'farming_type': 'vegetables',
              },
            }),
            200,
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.updateProfile(
        'user-jwt',
        fullName: 'Updated Farmer',
        email: 'updated@example.com',
        farmingType: 'vegetables',
      );

      expect(captured.method, 'PUT');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/users/me',
      );
      expect(captured.headers['Accept'], 'application/json');
      expect(captured.headers['Content-Type'], 'application/json');
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(jsonDecode(captured.body), {
        'full_name': 'Updated Farmer',
        'email': 'updated@example.com',
        'farming_type': 'vegetables',
      });
      expect(data['full_name'], 'Updated Farmer');
      expect(data['farming_type'], 'vegetables');
    });

    test('maps error envelopes with status and details', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'VALIDATION_ERROR',
                'message': 'Request validation failed.',
                'details': [
                  {
                    'loc': 'body',
                    'msg': 'Value error, Passwords do not match.',
                    'type': 'value_error',
                  },
                ],
              },
            }),
            422,
          );
        }),
      );
      addTearDown(client.close);

      try {
        await client.register(
          fullName: 'Amina Farmer',
          email: 'amina@example.com',
          farmingType: 'mixed_crops',
          password: 'StrongPass123!',
        );
        fail('Expected ApiException');
      } on ApiException catch (error) {
        expect(error.code, 'VALIDATION_ERROR');
        expect(error.statusCode, 422);
        expect(error.message, 'Request validation failed.');
        expect(error.details, hasLength(1));
        expect(error.details.single['loc'], 'body');
      }
    });

    test('decodes UTF-8 error messages', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'INVALID_CREDENTIALS',
                  'message': 'بيانات الدخول غير صحيحة',
                },
              }),
            ),
            401,
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.login(email: 'amina@example.com', password: 'wrong'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'INVALID_CREDENTIALS')
              .having(
                (error) => error.message,
                'message',
                'بيانات الدخول غير صحيحة',
              ),
        ),
      );
    });

    test('maps transport errors and timeouts to offline-safe codes', () async {
      final offlineClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          throw http.ClientException('offline');
        }),
      );
      addTearDown(offlineClient.close);

      await expectLater(
        offlineClient.login(email: 'amina@example.com', password: 'password1'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'NETWORK_ERROR',
          ),
        ),
      );

      final pending = Completer<http.Response>();
      final slowClient = ApiClient(
        baseUrl: 'https://api.example.test',
        timeout: const Duration(milliseconds: 10),
        httpClient: MockClient((request) => pending.future),
      );
      addTearDown(slowClient.close);

      await expectLater(
        slowClient.login(email: 'amina@example.com', password: 'password1'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'NETWORK_TIMEOUT',
          ),
        ),
      );
    });

    test('rejects success envelopes without a data map', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'success': true, 'data': 'unexpected'}),
            200,
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.login(email: 'amina@example.com', password: 'password1'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'INVALID_RESPONSE',
          ),
        ),
      );
    });

    test('requires a configured base URL before sending requests', () async {
      final invalid = ApiClient(
        baseUrl: 'not a url',
        httpClient: MockClient((request) async {
          fail('No request should be sent without a valid base URL');
        }),
      );
      addTearDown(invalid.close);

      await expectLater(
        invalid.login(email: 'amina@example.com', password: 'password1'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'API_NOT_CONFIGURED',
          ),
        ),
      );
    });
  });
}
