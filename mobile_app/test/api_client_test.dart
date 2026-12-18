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

    test('createScan posts only approved scan fields with bearer auth', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 42,
                'user_id': 1,
                'crop_name': 'Tomato',
                'disease_name': 'Tomato___Late_blight',
                'confidence': 0.91,
                'diagnosis_result': {
                  'client_scan_id': 'client-123',
                  'disease_id': 'tomato_late_blight',
                },
                'created_at': '2026-12-18T10:00:00Z',
              },
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.createScan(
        'user-jwt',
        cropName: 'Tomato',
        diseaseName: 'Tomato___Late_blight',
        confidence: 0.91,
        diagnosisResult: {
          'client_scan_id': 'client-123',
          'disease_id': 'tomato_late_blight',
        },
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://api.example.test/api/v1/scans');
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(captured.headers['Content-Type'], 'application/json');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body.keys.toSet(), {
        'crop_name',
        'disease_name',
        'confidence',
        'diagnosis_result',
      });
      expect(body['crop_name'], 'Tomato');
      expect(body['disease_name'], 'Tomato___Late_blight');
      expect(body['confidence'], 0.91);
      expect(body['diagnosis_result'], {
        'client_scan_id': 'client-123',
        'disease_id': 'tomato_late_blight',
      });
      expect(body.containsKey('image_path'), isFalse);
      expect(body.containsKey('image_bytes'), isFalse);
      expect(body.containsKey('user_id'), isFalse);
      expect(data['id'], 42);
    });

    test('listScans requests paginated history with bearer auth', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'items': [
                  {
                    'id': 42,
                    'user_id': 1,
                    'crop_name': 'Tomato',
                    'disease_name': 'Tomato___Late_blight',
                    'confidence': 0.91,
                    'diagnosis_result': {'client_scan_id': 'client-123'},
                    'created_at': '2026-12-18T10:00:00Z',
                  },
                ],
                'total': 150,
                'limit': 100,
                'offset': 100,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.listScans(
        'user-jwt',
        limit: 100,
        offset: 100,
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/api/v1/scans');
      expect(captured.url.queryParameters, {
        'limit': '100',
        'offset': '100',
      });
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(captured.body, isEmpty);
      expect(data['total'], 150);
      expect(data['items'], hasLength(1));
    });

    test('deleteScan sends DELETE without a body and parses the result', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'deleted': true, 'id': 42},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.deleteScan('user-jwt', 42);

      expect(captured.method, 'DELETE');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/scans/42',
      );
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(captured.headers.containsKey('Content-Type'), isFalse);
      expect(captured.body, isEmpty);
      expect(data['deleted'], isTrue);
      expect(data['id'], 42);
    });

    test('maps scan error envelopes such as SCAN_NOT_FOUND and 422', () async {
      final notFoundClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {'code': 'SCAN_NOT_FOUND', 'message': 'Not found'},
            }),
            404,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(notFoundClient.close);

      await expectLater(
        notFoundClient.deleteScan('user-jwt', 999),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'SCAN_NOT_FOUND')
              .having((error) => error.statusCode, 'status', 404),
        ),
      );

      final validationClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'VALIDATION_ERROR',
                'message': 'Request validation failed.',
                'details': [
                  {'loc': 'body.crop_name', 'msg': 'Field required'},
                ],
              },
            }),
            422,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(validationClient.close);

      await expectLater(
        validationClient.createScan(
          'user-jwt',
          cropName: '',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
        ),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'VALIDATION_ERROR')
              .having((error) => error.statusCode, 'status', 422)
              .having((error) => error.details, 'details', hasLength(1)),
        ),
      );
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

    test('assistantChat posts message with bearer auth and diagnosis context', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'reply': 'Early blight is a fungal disease of tomato.',
                'language': 'en',
                'provider': 'mock',
                'session_id': 'aaaa-1111',
                'suggested_questions': ['What causes it?'],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      final data = await client.assistantChat(
        accessToken: 'user-jwt',
        message: 'How do I treat early blight?',
        language: 'en',
        context: {
          'crop': 'Tomato',
          'disease': 'Early Blight',
          'disease_id': 'tomato_early_blight',
          'confidence': 0.84,
          'top_predictions': [
            {'disease': 'Early Blight', 'confidence': 0.84},
          ],
        },
        sessionId: 'aaaa-1111',
      );

      expect(captured.method, 'POST');
      expect(
        captured.url.toString(),
        'https://api.example.test/api/v1/assistant/chat',
      );
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(captured.headers['Content-Type'], 'application/json');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['message'], 'How do I treat early blight?');
      expect(body['language'], 'en');
      expect(body['session_id'], 'aaaa-1111');
      expect(body['context'], {
        'crop': 'Tomato',
        'disease': 'Early Blight',
        'disease_id': 'tomato_early_blight',
        'confidence': 0.84,
        'top_predictions': [
          {'disease': 'Early Blight', 'confidence': 0.84},
        ],
      });
      expect(body.containsKey('conversation_history'), isFalse);
      expect(data['reply'], 'Early blight is a fungal disease of tomato.');
      expect(data['session_id'], 'aaaa-1111');
    });

    test('assistantChat omits session_id and language when not provided', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'reply': 'Local guidance available.',
                'language': 'en',
                'provider': 'mock',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await client.assistantChat(
        accessToken: 'user-jwt',
        message: 'What causes it?',
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body.containsKey('session_id'), isFalse);
      expect(body.containsKey('language'), isFalse);
      expect(body.containsKey('context'), isFalse);
    });

    test('assistantChat sends no image paths or bytes', () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'reply': 'Reply', 'language': 'en', 'provider': 'mock'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await client.assistantChat(
        accessToken: 'user-jwt',
        message: 'Tell me about this.',
        context: {
          'crop': 'Tomato',
          'disease': 'Early Blight',
          'disease_id': 'tomato_early_blight',
        },
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      final context = body['context'] as Map<String, dynamic>;
      expect(context.containsKey('image_path'), isFalse);
      expect(context.containsKey('image_bytes'), isFalse);
      expect(context.containsKey('imageBytesBase64'), isFalse);
    });

    test('assistantChat maps CHAT_SESSION_NOT_FOUND error', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'CHAT_SESSION_NOT_FOUND',
                'message': 'Session not found',
              },
            }),
            404,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.assistantChat(
          accessToken: 'user-jwt',
          message: 'Hello',
          sessionId: 'dead-session',
        ),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'CHAT_SESSION_NOT_FOUND')
              .having((error) => error.statusCode, 'status', 404),
        ),
      );
    });

    test('assistantChat maps REGISTERED_ACCOUNT_REQUIRED for guests', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'REGISTERED_ACCOUNT_REQUIRED',
                'message': 'A registered account is required.',
              },
            }),
            403,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.assistantChat(
          accessToken: 'guest-token',
          message: 'Hello',
        ),
        throwsA(
          isA<ApiException>()
              .having(
                (error) => error.code,
                'code',
                'REGISTERED_ACCOUNT_REQUIRED',
              )
              .having((error) => error.statusCode, 'status', 403),
        ),
      );
    });

    test('assistantChat maps network timeout without retry', () async {
      final pending = Completer<http.Response>();
      final slowClient = ApiClient(
        baseUrl: 'https://api.example.test',
        timeout: const Duration(milliseconds: 10),
        httpClient: MockClient((request) => pending.future),
      );
      addTearDown(slowClient.close);

      await expectLater(
        slowClient.assistantChat(
          accessToken: 'user-jwt',
          message: 'Hello',
        ),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'NETWORK_TIMEOUT',
          ),
        ),
      );
    });

    test('assistantChat maps provider unavailable', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'AI_PROVIDER_UNAVAILABLE',
                'message': 'Provider temporarily unavailable',
              },
            }),
            502,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.assistantChat(accessToken: 'user-jwt', message: 'Hello'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'AI_PROVIDER_UNAVAILABLE')
              .having((error) => error.statusCode, 'status', 502),
        ),
      );
    });

    test('assistantChat maps history limit reached', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'CHAT_HISTORY_LIMIT_REACHED',
                'message': 'Session message limit reached',
              },
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.close);

      await expectLater(
        client.assistantChat(accessToken: 'user-jwt', message: 'Hello'),
        throwsA(
          isA<ApiException>()
              .having(
                (error) => error.code,
                'code',
                'CHAT_HISTORY_LIMIT_REACHED',
              )
              .having((error) => error.statusCode, 'status', 409),
        ),
      );
    });
  });
}
