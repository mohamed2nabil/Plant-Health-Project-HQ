import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:multi_crop_disease_detector/models/scan_record.dart';
import 'package:multi_crop_disease_detector/services/api_client.dart';
import 'package:multi_crop_disease_detector/services/auth_service.dart';
import 'package:multi_crop_disease_detector/services/database_service.dart';
import 'package:multi_crop_disease_detector/services/scan_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

const _baseUrl = 'https://api.example.test';
const _futureExpiry = '2099-01-01T00:00:00Z';

Map<String, dynamic> _userJson({
  required int id,
  String? fullName,
  String? email,
}) => {
  'id': id,
  'principal_type': 'user',
  'full_name': fullName ?? 'User $id',
  'email': email ?? 'user$id@example.com',
  'farming_type': 'mixed_crops',
  'farming_type_label': 'Mixed Crops',
  'is_active': true,
  'created_at': '2026-12-18T00:00:00Z',
  'updated_at': '2026-12-18T00:00:00Z',
};

http.Response _success(Map<String, dynamic> data, {int statusCode = 200}) =>
    http.Response(
      jsonEncode({'success': true, 'data': data}),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _error(String code, {required int statusCode}) => http.Response(
  jsonEncode({
    'success': false,
    'error': {'code': code, 'message': code},
  }),
  statusCode,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _listResponse(
  List<Map<String, dynamic>> items,
  http.Request request,
) {
  final limit = int.parse(request.url.queryParameters['limit'] ?? '100');
  final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
  final page = items.skip(offset).take(limit).toList();
  return _success({
    'items': page,
    'total': items.length,
    'limit': limit,
    'offset': offset,
  });
}

Map<String, dynamic> _scanJson({
  required int id,
  required int userId,
  String? clientScanId,
  String cropName = 'Tomato',
  String diseaseName = 'Tomato___Late_blight',
  double confidence = 0.91,
  String createdAt = '2026-12-18T10:00:00Z',
}) => {
  'id': id,
  'user_id': userId,
  'crop_name': cropName,
  'disease_name': diseaseName,
  'confidence': confidence,
  'image_path': null,
  'diagnosis_result': {
    'client_scan_id': ?clientScanId,
    'disease_id': 'tomato_late_blight',
    'top_predictions': [
      {'disease': diseaseName, 'confidence': confidence},
    ],
  },
  'created_at': createdAt,
};

class _AuthEnv {
  _AuthEnv(this.auth, this._apis);

  final AuthService auth;
  final List<ApiClient> _apis;

  Future<String?> loginAs(int userId) {
    return auth.login(
      email: 'user$userId@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );
  }

  void dispose() {
    auth.dispose();
    for (final api in _apis) {
      api.close();
    }
  }
}

Future<_AuthEnv> _makeAuthEnv({
  int? loggedInUserId,
  Map<String, String> secureValues = const {},
}) async {
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues(
    Map<String, String>.from(secureValues),
  );
  final prefs = await SharedPreferences.getInstance();
  final authApi = ApiClient(
    baseUrl: _baseUrl,
    httpClient: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final email = body['email'] as String;
        final userId = email.startsWith('user2') ? 2 : 1;
        return _success({
          'access_token': 'user-token-$userId',
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': _futureExpiry,
          'user': _userJson(id: userId, email: email),
        });
      }
      if (request.url.path == '/api/v1/auth/guest') {
        throw http.ClientException('offline');
      }
      if (request.url.path == '/api/v1/auth/me') {
        throw http.ClientException('offline');
      }
      fail('Unexpected auth request: ${request.method} ${request.url}');
    }),
  );
  final auth = AuthService(prefs, apiClient: authApi);
  await auth.ready;
  if (loggedInUserId != null) {
    final error = await auth.login(
      email: 'user$loggedInUserId@example.com',
      password: 'StrongPass123!',
      isAr: false,
    );
    expect(error, isNull);
  }
  return _AuthEnv(auth, [authApi]);
}

class _FakeDatabase implements DatabaseService {
  final List<ScanRecord> _rows = [];
  int _nextId = 1;

  List<ScanRecord> get rows => List<ScanRecord>.unmodifiable(_rows);

  @override
  Future<Database> get database => throw UnimplementedError();

  int _newestFirst(ScanRecord a, ScanRecord b) {
    final byTimestamp = b.timestamp.compareTo(a.timestamp);
    if (byTimestamp != 0) return byTimestamp;
    return (b.id ?? 0).compareTo(a.id ?? 0);
  }

  @override
  Future<int> insertScan(ScanRecord scan) async {
    final id = _nextId++;
    _rows.add(scan.copyWith(id: id));
    return id;
  }

  @override
  Future<List<ScanRecord>> getAllScans() async {
    final result = List<ScanRecord>.from(_rows)..sort(_newestFirst);
    return result;
  }

  @override
  Future<List<ScanRecord>> getScansForScope({int? syncUserId}) async {
    final result =
        _rows
            .where(
              (scan) => syncUserId == null
                  ? scan.syncUserId == null
                  : scan.syncUserId == syncUserId,
            )
            .toList(growable: false)
          ..sort(_newestFirst);
    return result;
  }

  @override
  Future<ScanRecord?> getScanById(int id) async {
    for (final scan in _rows) {
      if (scan.id == id) return scan;
    }
    return null;
  }

  @override
  Future<ScanRecord?> findScanByClientId({
    required int syncUserId,
    required String clientScanId,
  }) async {
    for (final scan in _rows) {
      if (scan.syncUserId == syncUserId && scan.clientScanId == clientScanId) {
        return scan;
      }
    }
    return null;
  }

  @override
  Future<ScanRecord?> findScanByCloudId({
    required int syncUserId,
    required int cloudId,
  }) async {
    for (final scan in _rows) {
      if (scan.syncUserId == syncUserId && scan.cloudId == cloudId) {
        return scan;
      }
    }
    return null;
  }

  @override
  Future<List<ScanRecord>> getPendingScansForUser(int syncUserId) async {
    final pending =
        _rows
            .where(
              (scan) =>
                  scan.syncUserId == syncUserId &&
                  scan.syncStatus == ScanSyncStatus.pending,
            )
            .toList(growable: false)
          ..sort((a, b) {
            final byTimestamp = a.timestamp.compareTo(b.timestamp);
            if (byTimestamp != 0) return byTimestamp;
            return (a.id ?? 0).compareTo(b.id ?? 0);
          });
    return pending;
  }

  @override
  Future<int> updateScanSyncState({
    required int id,
    required int syncUserId,
    ScanSyncStatus? syncStatus,
    int? cloudId,
    int? syncAttempts,
    String? lastSyncError,
    bool clearLastSyncError = false,
  }) async {
    final index = _rows.indexWhere(
      (scan) => scan.id == id && scan.syncUserId == syncUserId,
    );
    if (index < 0) return 0;
    _rows[index] = _rows[index].copyWith(
      syncStatus: syncStatus,
      cloudId: cloudId,
      syncAttempts: syncAttempts,
      lastSyncError: lastSyncError,
      clearLastSyncError: clearLastSyncError,
    );
    return 1;
  }

  @override
  Future<int> deleteScan(int id) async {
    final before = _rows.length;
    _rows.removeWhere((scan) => scan.id == id);
    return before - _rows.length;
  }

  @override
  Future<int> deleteScanForUser({
    required int id,
    required int syncUserId,
  }) async {
    final before = _rows.length;
    _rows.removeWhere((scan) => scan.id == id && scan.syncUserId == syncUserId);
    return before - _rows.length;
  }

  @override
  Future<void> close() async {}
}

ScanRecord _pendingScan({
  int? syncUserId = 1,
  String clientScanId = 'scan-1',
  String imagePath = '/local/leaf.jpg',
  String? imageBytesBase64,
  DateTime? timestamp,
}) => ScanRecord(
  imagePath: imagePath,
  imageBytesBase64: imageBytesBase64,
  diseaseName: 'Tomato___Late_blight',
  diseaseId: 'tomato_late_blight',
  confidence: 0.92,
  timestamp: timestamp ?? DateTime.utc(2026, 3, 4, 5, 6, 7),
  cropName: 'Tomato',
  clientScanId: clientScanId,
  syncStatus: syncUserId == null
      ? ScanSyncStatus.localOnly
      : ScanSyncStatus.pending,
  syncUserId: syncUserId,
  diagnosisResult: {
    'client_scan_id': clientScanId,
    'disease_id': 'tomato_late_blight',
    'top_predictions': [
      {'disease': 'Tomato___Late_blight', 'confidence': 0.92},
    ],
  },
);

ScanSyncService _service(
  _AuthEnv env,
  _FakeDatabase db,
  Future<http.Response> Function(http.Request) handler,
) => ScanSyncService(
  auth: env.auth,
  apiClient: ApiClient(baseUrl: _baseUrl, httpClient: MockClient(handler)),
  database: db,
);

void main() {
  test(
    'idempotent upload retries the same scan once and stops after deletion',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      const clientId = 'retry-stable-id';
      await db.insertScan(_pendingScan(clientScanId: clientId));
      final bodies = <Map<String, dynamic>>[];
      var cloudDeleted = false;
      final service = ScanSyncService(
        auth: env.auth,
        database: db,
        retryInterruptedUploads: true,
        apiClient: ApiClient(
          baseUrl: _baseUrl,
          httpClient: MockClient((request) async {
            if (request.method == 'POST') {
              bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
              if (bodies.length == 1) {
                throw http.ClientException('lost response');
              }
              return _success(
                _scanJson(id: 81, userId: 1, clientScanId: clientId),
              );
            }
            if (request.method == 'DELETE') {
              cloudDeleted = true;
              return _success({'id': 81, 'deleted': true});
            }
            return _listResponse(const [], request);
          }),
        ),
      );
      addTearDown(service.dispose);

      expect((await service.syncCurrentUser()).unresolvedUploads, 1);
      expect((await service.syncCurrentUser()).syncedUploads, 1);
      expect(bodies, hasLength(2));
      expect(bodies.first, bodies.last);
      expect(bodies.last['client_scan_id'], clientId);
      expect((await service.deleteScan(db.rows.single)).deleted, isTrue);
      await service.syncCurrentUser();
      expect(db.rows, isEmpty);
      expect(cloudDeleted, isTrue);
      expect(bodies, hasLength(2));
    },
  );

  test(
    'scopes history by verified owner and keeps legacy rows local-only',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        _pendingScan(
          syncUserId: null,
          clientScanId: 'legacy-scan',
          timestamp: DateTime.utc(2026, 1, 1),
        ),
      );
      await db.insertScan(
        _pendingScan(
          syncUserId: 1,
          clientScanId: 'user-1-scan',
          timestamp: DateTime.utc(2026, 1, 2),
        ),
      );
      await db.insertScan(
        _pendingScan(
          syncUserId: 2,
          clientScanId: 'user-2-scan',
          timestamp: DateTime.utc(2026, 1, 3),
        ),
      );
      final service = _service(env, db, (request) async {
        fail('Scoped loading must not call the network');
      });

      final user1 = await service.loadScopedHistory();
      expect(user1.scans.map((scan) => scan.clientScanId), ['user-1-scan']);

      expect(await env.loginAs(2), isNull);
      final user2 = await service.loadScopedHistory();
      expect(user2.scans.map((scan) => scan.clientScanId), ['user-2-scan']);

      await env.auth.logout();
      await env.auth.continueAsGuest();
      final guest = await service.loadScopedHistory();
      expect(guest.scans.map((scan) => scan.clientScanId), ['legacy-scan']);
      final guestSync = await service.syncCurrentUser();
      expect(guestSync.errorCode, 'REGISTERED_ACCOUNT_REQUIRED');
      expect(guestSync.skipped, isFalse);
    },
  );

  test(
    'cached registered account without server id exposes no rows or syncs',
    () async {
      final env = await _makeAuthEnv(
        secureValues: {
          'auth_user_access_token': 'stored-token',
          'auth_user_expires_at': _futureExpiry,
          'auth_user_profile': jsonEncode({
            'name': 'Cached Farmer',
            'email': 'cached@example.com',
            'farmType': 'Mixed Crops',
          }),
        },
      );
      addTearDown(env.dispose);
      await env.auth.validateSession();
      expect(env.auth.isLoggedIn, isTrue);
      expect(env.auth.currentUserId, isNull);

      final db = _FakeDatabase();
      await db.insertScan(_pendingScan(syncUserId: null));
      await db.insertScan(
        _pendingScan(syncUserId: 1, clientScanId: 'owner-scan'),
      );
      var requests = 0;
      final service = _service(env, db, (request) async {
        requests++;
        fail('Unverified cached account must not call scan endpoints');
      });

      expect(
        ScanHistoryScopeSnapshot.capture(env.auth).kind,
        ScanHistoryScopeKind.blocked,
      );
      final loaded = await service.loadScopedHistory();
      expect(loaded.scans, isEmpty);
      expect(loaded.blocked, isTrue);

      final sync = await service.syncCurrentUser();
      expect(sync.skipped, isTrue);
      expect(requests, 0);

      final firstRow = db.rows.first;
      final deleteResult = await service.deleteScan(firstRow);
      expect(deleteResult.deleted, isFalse);
      expect(deleteResult.sessionChanged, isTrue);
      expect(db.rows, hasLength(2));
      expect(requests, 0);
    },
  );

  test(
    'offline local scan is preserved and ambiguous upload is not blindly retried',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      final createdAt = DateTime.utc(2026, 4, 5, 6, 7, 8);
      final imageBytes = base64Encode([1, 2, 3, 4, 5]);
      await db.insertScan(
        _pendingScan(
          clientScanId: 'offline-scan',
          imagePath: '/local/offline.jpg',
          imageBytesBase64: imageBytes,
          timestamp: createdAt,
        ),
      );
      var online = false;
      var postCount = 0;
      var getCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          throw http.ClientException('offline');
        }
        if (request.method == 'GET') {
          getCount++;
          if (!online) throw http.ClientException('offline');
          return _listResponse(const [], request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final first = await service.syncCurrentUser();
      expect(first.errorCode, 'NETWORK_ERROR');
      expect(first.unresolvedUploads, 1);
      expect(postCount, 1);
      expect(getCount, 1);

      final failedRow = db.rows.single;
      expect(failedRow.id, isNotNull);
      expect(failedRow.syncUserId, 1);
      expect(failedRow.syncStatus, ScanSyncStatus.failed);
      expect(failedRow.cloudId, isNull);
      expect(failedRow.syncAttempts, 1);
      expect(failedRow.lastSyncError, 'NETWORK_ERROR');
      expect(failedRow.imagePath, '/local/offline.jpg');
      expect(failedRow.imageBytesBase64, imageBytes);
      expect(failedRow.timestamp, createdAt);

      online = true;
      final second = await service.syncCurrentUser();
      expect(second.syncedUploads, 0);
      expect(second.unresolvedUploads, 1);
      expect(postCount, 1);
      expect(getCount, 2);

      final stillFailed = db.rows.single;
      expect(stillFailed.syncStatus, ScanSyncStatus.failed);
      expect(stillFailed.cloudId, isNull);
      expect(stillFailed.imagePath, '/local/offline.jpg');
      expect(stillFailed.imageBytesBase64, imageBytes);
    },
  );

  test(
    'ambiguous upload reconciles from cloud history without duplicating the scan',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      final imageBytes = base64Encode([9, 8, 7, 6]);
      final createdAt = DateTime.utc(2026, 5, 1, 2, 3, 4);
      await db.insertScan(
        _pendingScan(
          clientScanId: 'scan-reconcile',
          imagePath: '/local/reconcile.jpg',
          imageBytesBase64: imageBytes,
          timestamp: createdAt,
        ),
      );
      final serverItems = <Map<String, dynamic>>[];
      var postCount = 0;
      var getCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final diagnosis = body['diagnosis_result'] as Map<String, dynamic>;
          serverItems.add(
            _scanJson(
              id: 77,
              userId: 1,
              clientScanId: diagnosis['client_scan_id'] as String,
              createdAt: '2026-05-01T02:03:04Z',
            ),
          );
          throw http.ClientException('connection dropped after commit');
        }
        if (request.method == 'GET') {
          getCount++;
          expect(request.headers['Authorization'], 'Bearer user-token-1');
          return _listResponse(serverItems, request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final result = await service.syncCurrentUser();
      expect(result.syncedUploads, 0);
      expect(result.mergedCloudRecords, 1);
      expect(result.unresolvedUploads, 0);
      expect(postCount, 1);
      expect(getCount, 1);

      final reconciled = db.rows.single;
      expect(reconciled.syncStatus, ScanSyncStatus.synced);
      expect(reconciled.cloudId, 77);
      expect(reconciled.lastSyncError, isNull);
      expect(reconciled.imagePath, '/local/reconcile.jpg');
      expect(reconciled.imageBytesBase64, imageBytes);
      expect(reconciled.timestamp, createdAt);

      final repeat = await service.syncCurrentUser();
      expect(repeat.syncedUploads, 0);
      expect(repeat.mergedCloudRecords, 0);
      expect(postCount, 1);
      expect(getCount, 2);
      expect(db.rows, hasLength(1));
      expect(db.rows.single.cloudId, 77);
    },
  );

  test(
    'paginated cloud merge inserts cloud-only placeholders and skips foreign owners',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      final localCreatedAt = DateTime.utc(2026, 6, 1, 12);
      final localImageBytes = base64Encode([4, 3, 2, 1]);
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/keep.jpg',
          imageBytesBase64: localImageBytes,
          diseaseName: 'Tomato___Late_blight',
          diseaseId: 'tomato_late_blight',
          confidence: 0.88,
          timestamp: localCreatedAt,
          cropName: 'Tomato',
          clientScanId: 'existing-local',
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: 1,
          lastSyncError: 'NETWORK_ERROR',
          syncUserId: 1,
          diagnosisResult: const {'client_scan_id': 'existing-local'},
        ),
      );
      await db.insertScan(
        _pendingScan(
          syncUserId: null,
          clientScanId: 'legacy-untouched',
          timestamp: DateTime.utc(2025, 1, 1),
        ),
      );

      final serverItems = <Map<String, dynamic>>[
        _scanJson(
          id: 500,
          userId: 1,
          clientScanId: 'existing-local',
          createdAt: '2026-06-01T12:00:00Z',
        ),
        for (var index = 0; index < 149; index++)
          _scanJson(
            id: 1000 + index,
            userId: 1,
            clientScanId: 'cloud-$index',
            createdAt: '2026-07-01T00:00:00Z',
          ),
        _scanJson(
          id: 9000,
          userId: 2,
          clientScanId: 'foreign-scan',
          createdAt: '2026-07-02T00:00:00Z',
        ),
      ];
      final offsets = <int>[];
      final limits = <int>[];
      var postCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          fail('Failed local rows must be reconciled, not re-uploaded');
        }
        if (request.method == 'GET') {
          offsets.add(int.parse(request.url.queryParameters['offset']!));
          limits.add(int.parse(request.url.queryParameters['limit']!));
          return _listResponse(serverItems, request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final result = await service.syncCurrentUser();
      expect(postCount, 0);
      expect(offsets, [0, 100]);
      expect(limits, [100, 100]);
      expect(result.mergedCloudRecords, 150);
      expect(result.unresolvedUploads, 0);

      final ownerRows = await db.getScansForScope(syncUserId: 1);
      expect(ownerRows, hasLength(150));
      expect(
        ownerRows.where((scan) => scan.clientScanId == 'foreign-scan'),
        isEmpty,
      );
      final reconciledLocal = ownerRows.singleWhere(
        (scan) => scan.clientScanId == 'existing-local',
      );
      expect(reconciledLocal.cloudId, 500);
      expect(reconciledLocal.syncStatus, ScanSyncStatus.synced);
      expect(reconciledLocal.imagePath, '/local/keep.jpg');
      expect(reconciledLocal.imageBytesBase64, localImageBytes);
      expect(reconciledLocal.timestamp, localCreatedAt);

      final cloudOnly = ownerRows
          .where((scan) => scan.clientScanId == 'cloud-0')
          .single;
      expect(cloudOnly.imagePath, '');
      expect(cloudOnly.imageBytesBase64, isNull);
      expect(cloudOnly.imageBytes, isNull);
      expect(cloudOnly.syncStatus, ScanSyncStatus.synced);
      expect(cloudOnly.syncUserId, 1);
      expect(cloudOnly.cloudId, 1000);
      expect(
        cloudOnly.timestamp,
        DateTime.parse('2026-07-01T00:00:00Z').toLocal(),
      );

      final legacyRows = await db.getScansForScope();
      expect(legacyRows, hasLength(1));
      expect(legacyRows.single.clientScanId, 'legacy-untouched');
      expect(legacyRows.single.syncStatus, ScanSyncStatus.localOnly);
    },
  );

  test(
    'session switch during POST keeps row under original owner and reconciles later',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      final imageBytes = base64Encode([7, 7, 7]);
      await db.insertScan(
        _pendingScan(
          clientScanId: 'race-scan',
          imagePath: '/local/race.jpg',
          imageBytesBase64: imageBytes,
        ),
      );
      final postStarted = Completer<void>();
      final releasePost = Completer<void>();
      var postCount = 0;
      var getCount = 0;
      var committed = false;
      var committedClientId = '';
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          committedClientId =
              (body['diagnosis_result']
                      as Map<String, dynamic>)['client_scan_id']
                  as String;
          if (!postStarted.isCompleted) postStarted.complete();
          await releasePost.future;
          committed = true;
          return _success(
            _scanJson(id: 99, userId: 1, clientScanId: committedClientId),
            statusCode: 201,
          );
        }
        if (request.method == 'GET') {
          getCount++;
          final items = committed
              ? [_scanJson(id: 99, userId: 1, clientScanId: committedClientId)]
              : const <Map<String, dynamic>>[];
          return _listResponse(items, request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final syncFuture = service.syncCurrentUser();
      await postStarted.future;
      expect(await env.loginAs(2), isNull);
      releasePost.complete();
      final result = await syncFuture;

      expect(result.sessionChanged, isTrue);
      expect(postCount, 1);
      expect(getCount, 0);

      final racedRow = db.rows.single;
      expect(racedRow.syncUserId, 1);
      expect(racedRow.syncStatus, ScanSyncStatus.failed);
      expect(racedRow.cloudId, isNull);
      expect(racedRow.lastSyncError, 'UPLOAD_IN_PROGRESS');

      final user2Loaded = await service.loadScopedHistory();
      expect(user2Loaded.scans, isEmpty);

      expect(await env.loginAs(1), isNull);
      final reconcile = await service.syncCurrentUser();
      expect(reconcile.sessionChanged, isFalse);
      expect(reconcile.syncedUploads, 0);
      expect(reconcile.mergedCloudRecords, 1);
      expect(reconcile.unresolvedUploads, 0);
      expect(postCount, 1);
      expect(getCount, 1);

      final reconciledRow = db.rows.single;
      expect(reconciledRow.syncStatus, ScanSyncStatus.synced);
      expect(reconciledRow.cloudId, 99);
      expect(reconciledRow.imagePath, '/local/race.jpg');
      expect(reconciledRow.imageBytesBase64, imageBytes);
    },
  );

  test(
    'successful upload binds cloud id and excludes local image path and bytes',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      final imageBytes = base64Encode([11, 22, 33, 44, 55]);
      const imagePath = '/device/private/leaf-image-path.jpg';
      await db.insertScan(
        _pendingScan(
          clientScanId: 'upload-scan',
          imagePath: imagePath,
          imageBytesBase64: imageBytes,
        ),
      );
      Map<String, dynamic>? capturedBody;
      String? capturedRawBody;
      var getCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          expect(request.url.path, '/api/v1/scans');
          expect(request.headers['Authorization'], 'Bearer user-token-1');
          capturedRawBody = request.body;
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _success(
            _scanJson(id: 55, userId: 1, clientScanId: 'upload-scan'),
            statusCode: 201,
          );
        }
        if (request.method == 'GET') {
          getCount++;
          return _listResponse(const [], request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final result = await service.syncCurrentUser();
      expect(result.syncedUploads, 1);
      expect(result.errorCode, isNull);
      expect(getCount, 1);
      expect(capturedBody, isNotNull);
      expect(capturedBody!.keys.toSet(), {
        'crop_name',
        'disease_name',
        'confidence',
        'diagnosis_result',
      });
      expect(capturedBody!.containsKey('image_path'), isFalse);
      expect(capturedBody!.containsKey('image_bytes'), isFalse);
      expect(capturedRawBody, isNot(contains(imagePath)));
      expect(capturedRawBody, isNot(contains(imageBytes)));

      final diagnosis =
          capturedBody!['diagnosis_result'] as Map<String, dynamic>;
      expect(diagnosis['client_scan_id'], 'upload-scan');
      expect(diagnosis['disease_id'], 'tomato_late_blight');
      expect(diagnosis['local_created_at'], isNotEmpty);
      expect(diagnosis['top_predictions'], hasLength(1));

      final uploaded = db.rows.single;
      expect(uploaded.syncStatus, ScanSyncStatus.synced);
      expect(uploaded.cloudId, 55);
      expect(uploaded.syncAttempts, 1);
      expect(uploaded.lastSyncError, isNull);
      expect(uploaded.syncUserId, 1);
      expect(uploaded.imagePath, imagePath);
      expect(uploaded.imageBytesBase64, imageBytes);
    },
  );

  test('concurrent sync calls share one serialized upload per scan', () async {
    final env = await _makeAuthEnv(loggedInUserId: 1);
    addTearDown(env.dispose);
    final db = _FakeDatabase();
    await db.insertScan(_pendingScan(clientScanId: 'serialized-scan'));
    final postStarted = Completer<void>();
    final releasePost = Completer<void>();
    var postCount = 0;
    final service = _service(env, db, (request) async {
      if (request.method == 'POST') {
        postCount++;
        if (!postStarted.isCompleted) postStarted.complete();
        await releasePost.future;
        return _success(
          _scanJson(id: 88, userId: 1, clientScanId: 'serialized-scan'),
          statusCode: 201,
        );
      }
      if (request.method == 'GET') {
        return _listResponse(const [], request);
      }
      fail('Unexpected scan request: ${request.method} ${request.url}');
    });

    final firstFuture = service.syncCurrentUser();
    await postStarted.future;
    final secondFuture = service.syncCurrentUser();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    releasePost.complete();
    final results = await Future.wait([firstFuture, secondFuture]);

    expect(postCount, 1);
    expect(results[0].syncedUploads, 1);
    expect(results[1].syncedUploads, 1);
    expect(db.rows, hasLength(1));
    expect(db.rows.single.syncStatus, ScanSyncStatus.synced);
    expect(db.rows.single.cloudId, 88);
  });

  test('422 rejection is preserved locally without automatic retry', () async {
    final env = await _makeAuthEnv(loggedInUserId: 1);
    addTearDown(env.dispose);
    final db = _FakeDatabase();
    await db.insertScan(_pendingScan(clientScanId: 'invalid-scan'));
    var postCount = 0;
    var getCount = 0;
    final service = _service(env, db, (request) async {
      if (request.method == 'POST') {
        postCount++;
        return _error('VALIDATION_ERROR', statusCode: 422);
      }
      if (request.method == 'GET') {
        getCount++;
        return _listResponse(const [], request);
      }
      fail('Unexpected scan request: ${request.method} ${request.url}');
    });

    final first = await service.syncCurrentUser();
    expect(first.errorCode, 'VALIDATION_ERROR');
    expect(first.unresolvedUploads, 0);
    expect(postCount, 1);
    expect(getCount, 1);

    final failed = db.rows.single;
    expect(failed.syncStatus, ScanSyncStatus.failed);
    expect(failed.lastSyncError, 'VALIDATION_ERROR');
    expect(failed.cloudId, isNull);
    expect(failed.imagePath, '/local/leaf.jpg');

    final second = await service.syncCurrentUser();
    expect(second.syncedUploads, 0);
    expect(second.unresolvedUploads, 0);
    expect(postCount, 1);
    expect(getCount, 2);
    expect(db.rows.single.syncStatus, ScanSyncStatus.failed);
  });

  test(
    'guest and legacy rows delete locally without network, registered users cannot delete them',
    () async {
      final guestEnv = await _makeAuthEnv();
      addTearDown(guestEnv.dispose);
      await guestEnv.auth.continueAsGuest();
      final guestDb = _FakeDatabase();
      await guestDb.insertScan(
        _pendingScan(syncUserId: null, clientScanId: 'guest-local'),
      );
      var guestRequests = 0;
      final guestService = _service(guestEnv, guestDb, (request) async {
        guestRequests++;
        fail('Guest local deletion must not use the network');
      });
      final guestDelete = await guestService.deleteScan(guestDb.rows.single);
      expect(guestDelete.deleted, isTrue);
      expect(guestDb.rows, isEmpty);
      expect(guestRequests, 0);

      final userEnv = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(userEnv.dispose);
      final userDb = _FakeDatabase();
      await userDb.insertScan(
        _pendingScan(syncUserId: null, clientScanId: 'legacy-local'),
      );
      var userRequests = 0;
      final userService = _service(userEnv, userDb, (request) async {
        userRequests++;
        fail('Registered deletion of legacy rows must be rejected');
      });
      final denied = await userService.deleteScan(userDb.rows.single);
      expect(denied.deleted, isFalse);
      expect(denied.sessionChanged, isTrue);
      expect(userDb.rows, hasLength(1));
      expect(userRequests, 0);
    },
  );

  test(
    'synced deletion calls DELETE and treats 404 SCAN_NOT_FOUND as already deleted',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/first.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 7, 1),
          cropName: 'Tomato',
          clientScanId: 'cloud-first',
          cloudId: 10,
          syncStatus: ScanSyncStatus.synced,
          syncUserId: 1,
        ),
      );
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/second.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.8,
          timestamp: DateTime.utc(2026, 7, 2),
          cropName: 'Tomato',
          clientScanId: 'cloud-second',
          cloudId: 11,
          syncStatus: ScanSyncStatus.synced,
          syncUserId: 1,
        ),
      );
      final deletePaths = <String>[];
      final service = _service(env, db, (request) async {
        expect(request.method, 'DELETE');
        expect(request.headers['Authorization'], 'Bearer user-token-1');
        expect(request.body, isEmpty);
        deletePaths.add(request.url.path);
        if (request.url.path.endsWith('/10')) {
          return _success({'deleted': true, 'id': 10});
        }
        if (request.url.path.endsWith('/11')) {
          return _error('SCAN_NOT_FOUND', statusCode: 404);
        }
        fail('Unexpected delete path: ${request.url.path}');
      });

      final firstRow = db.rows.firstWhere((scan) => scan.cloudId == 10);
      final firstDelete = await service.deleteScan(firstRow);
      expect(firstDelete.deleted, isTrue);
      expect(db.rows.map((scan) => scan.cloudId), [11]);

      final secondRow = db.rows.single;
      final secondDelete = await service.deleteScan(secondRow);
      expect(secondDelete.deleted, isTrue);
      expect(db.rows, isEmpty);
      expect(deletePaths, ['/api/v1/scans/10', '/api/v1/scans/11']);
    },
  );

  test('cloud deletion failures keep the local row', () async {
    final env = await _makeAuthEnv(loggedInUserId: 1);
    addTearDown(env.dispose);
    final db = _FakeDatabase();
    await db.insertScan(
      ScanRecord(
        imagePath: '/local/network.jpg',
        diseaseName: 'Tomato___Late_blight',
        confidence: 0.9,
        timestamp: DateTime.utc(2026, 8, 1),
        cropName: 'Tomato',
        clientScanId: 'delete-network',
        cloudId: 20,
        syncStatus: ScanSyncStatus.synced,
        syncUserId: 1,
      ),
    );
    await db.insertScan(
      ScanRecord(
        imagePath: '/local/server.jpg',
        diseaseName: 'Tomato___Late_blight',
        confidence: 0.9,
        timestamp: DateTime.utc(2026, 8, 2),
        cropName: 'Tomato',
        clientScanId: 'delete-server',
        cloudId: 21,
        syncStatus: ScanSyncStatus.synced,
        syncUserId: 1,
      ),
    );
    final service = _service(env, db, (request) async {
      expect(request.method, 'DELETE');
      if (request.url.path.endsWith('/20')) {
        throw http.ClientException('offline');
      }
      if (request.url.path.endsWith('/21')) {
        return _error('SERVICE_UNAVAILABLE', statusCode: 503);
      }
      fail('Unexpected delete path: ${request.url.path}');
    });

    final networkResult = await service.deleteScan(
      db.rows.firstWhere((scan) => scan.cloudId == 20),
    );
    expect(networkResult.deleted, isFalse);
    expect(networkResult.errorCode, 'NETWORK_ERROR');
    expect(db.rows, hasLength(2));

    final serverResult = await service.deleteScan(
      db.rows.firstWhere((scan) => scan.cloudId == 21),
    );
    expect(serverResult.deleted, isFalse);
    expect(serverResult.errorCode, 'SERVICE_UNAVAILABLE');
    expect(db.rows, hasLength(2));
  });

  test(
    'expired session during DELETE keeps the row and expires the session',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/expired.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 8, 3),
          cropName: 'Tomato',
          clientScanId: 'delete-expired',
          cloudId: 22,
          syncStatus: ScanSyncStatus.synced,
          syncUserId: 1,
        ),
      );
      final service = _service(env, db, (request) async {
        return _error('TOKEN_EXPIRED', statusCode: 401);
      });

      final result = await service.deleteScan(db.rows.single);
      expect(result.deleted, isFalse);
      expect(result.sessionChanged, isTrue);
      expect(env.auth.isLoggedIn, isFalse);
      expect(env.auth.currentUserId, isNull);
      expect(db.rows, hasLength(1));
    },
  );

  test(
    'account switch during DELETE keeps the row under the original owner',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/race-delete.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 8, 4),
          cropName: 'Tomato',
          clientScanId: 'delete-race',
          cloudId: 23,
          syncStatus: ScanSyncStatus.synced,
          syncUserId: 1,
        ),
      );
      final deleteStarted = Completer<void>();
      final releaseDelete = Completer<void>();
      final service = _service(env, db, (request) async {
        expect(request.method, 'DELETE');
        if (!deleteStarted.isCompleted) deleteStarted.complete();
        await releaseDelete.future;
        return _success({'deleted': true, 'id': 23});
      });

      final deleteFuture = service.deleteScan(db.rows.single);
      await deleteStarted.future;
      expect(await env.loginAs(2), isNull);
      releaseDelete.complete();
      final result = await deleteFuture;

      expect(result.deleted, isFalse);
      expect(result.sessionChanged, isTrue);
      expect(db.rows, hasLength(1));
      expect(db.rows.single.syncUserId, 1);
      expect(db.rows.single.cloudId, 23);
      expect(await env.loginAs(1), isNull);
      final loaded = await service.loadScopedHistory();
      expect(loaded.scans, hasLength(1));
    },
  );

  test(
    'deleting an unresolved failed row reconciles cloud id before remote delete',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/unresolved.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 8, 5),
          cropName: 'Tomato',
          clientScanId: 'delete-unresolved',
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: 1,
          lastSyncError: 'NETWORK_ERROR',
          syncUserId: 1,
        ),
      );
      var getCount = 0;
      final deletePaths = <String>[];
      final service = _service(env, db, (request) async {
        if (request.method == 'GET') {
          getCount++;
          return _listResponse([
            _scanJson(id: 70, userId: 1, clientScanId: 'delete-unresolved'),
          ], request);
        }
        if (request.method == 'DELETE') {
          deletePaths.add(request.url.path);
          return _success({'deleted': true, 'id': 70});
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final result = await service.deleteScan(db.rows.single);
      expect(result.deleted, isTrue);
      expect(getCount, 1);
      expect(deletePaths, ['/api/v1/scans/70']);
      expect(db.rows, isEmpty);
    },
  );

  test(
    'registered sync uploads only rows owned by the verified current user',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        ScanRecord(
          imagePath: '/local/legacy.jpg',
          diseaseName: 'Tomato___Late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 9, 1),
          cropName: 'Tomato',
          clientScanId: 'unowned-row',
          syncStatus: ScanSyncStatus.pending,
          syncUserId: null,
        ),
      );
      await db.insertScan(
        _pendingScan(
          syncUserId: 2,
          clientScanId: 'other-user-row',
          timestamp: DateTime.utc(2026, 9, 2),
        ),
      );
      await db.insertScan(
        _pendingScan(
          syncUserId: 1,
          clientScanId: 'user-1-row',
          timestamp: DateTime.utc(2026, 9, 3),
        ),
      );
      final uploadedClientIds = <String>[];
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final diagnosis = body['diagnosis_result'] as Map<String, dynamic>;
          final clientId = diagnosis['client_scan_id'] as String;
          uploadedClientIds.add(clientId);
          return _success(
            _scanJson(id: 301, userId: 1, clientScanId: clientId),
            statusCode: 201,
          );
        }
        if (request.method == 'GET') {
          expect(request.headers['Authorization'], 'Bearer user-token-1');
          return _listResponse(const [], request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final result = await service.syncCurrentUser();

      expect(result.syncedUploads, 1);
      expect(uploadedClientIds, ['user-1-row']);
      final user1Row = db.rows.singleWhere(
        (scan) => scan.clientScanId == 'user-1-row',
      );
      expect(user1Row.syncStatus, ScanSyncStatus.synced);
      expect(user1Row.cloudId, 301);
      final otherRow = db.rows.singleWhere(
        (scan) => scan.clientScanId == 'other-user-row',
      );
      expect(otherRow.syncStatus, ScanSyncStatus.pending);
      expect(otherRow.cloudId, isNull);
      final unownedRow = db.rows.singleWhere(
        (scan) => scan.clientScanId == 'unowned-row',
      );
      expect(unownedRow.syncStatus, ScanSyncStatus.pending);
      expect(unownedRow.cloudId, isNull);
      expect(unownedRow.syncUserId, isNull);
      expect(unownedRow.imagePath, '/local/legacy.jpg');
    },
  );

  test(
    'ambiguous upload not found in cloud history stays unresolved without auto retry',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      const imagePath = '/local/unresolved.jpg';
      const imageBytes = 'ERITFBU=';
      await db.insertScan(
        _pendingScan(
          clientScanId: 'ambiguous-missing',
          imagePath: imagePath,
          imageBytesBase64: imageBytes,
        ),
      );
      var postCount = 0;
      var getCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          throw http.ClientException('connection dropped after send');
        }
        if (request.method == 'GET') {
          getCount++;
          return _listResponse(const [], request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final first = await service.syncCurrentUser();
      expect(postCount, 1);
      expect(getCount, 1);
      expect(first.syncedUploads, 0);
      expect(first.unresolvedUploads, 1);
      expect(first.errorCode, 'NETWORK_ERROR');
      final firstRow = db.rows.single;
      expect(firstRow.syncStatus, ScanSyncStatus.failed);
      expect(firstRow.cloudId, isNull);
      expect(firstRow.syncAttempts, 1);
      expect(firstRow.lastSyncError, 'NETWORK_ERROR');
      expect(firstRow.imagePath, imagePath);
      expect(firstRow.imageBytesBase64, imageBytes);

      final second = await service.syncCurrentUser();
      expect(postCount, 1);
      expect(getCount, 2);
      expect(second.syncedUploads, 0);
      expect(second.unresolvedUploads, 1);
      final secondRow = db.rows.single;
      expect(secondRow.syncStatus, ScanSyncStatus.failed);
      expect(secondRow.cloudId, isNull);
      expect(secondRow.lastSyncError, 'NETWORK_ERROR');
      expect(secondRow.imagePath, imagePath);
      expect(secondRow.imageBytesBase64, imageBytes);
    },
  );

  test(
    'ambiguous upload stays non-retried after restart, re-login, and manual refresh',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      const imagePath = '/local/restart.jpg';
      final imageBytes = base64Encode([6, 5, 4, 3]);
      await db.insertScan(
        _pendingScan(
          clientScanId: 'restart-scan',
          imagePath: imagePath,
          imageBytesBase64: imageBytes,
        ),
      );
      var postCount = 0;
      var getCount = 0;
      final serverItems = <Map<String, dynamic>>[];
      final firstService = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          throw http.ClientException('connection dropped after send');
        }
        if (request.method == 'GET') {
          getCount++;
          return _listResponse(const [], request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final first = await firstService.syncCurrentUser();
      expect(first.unresolvedUploads, 1);
      expect(postCount, 1);
      expect(db.rows.single.syncStatus, ScanSyncStatus.failed);
      expect(db.rows.single.lastSyncError, 'NETWORK_ERROR');

      await env.auth.logout();
      expect(await env.loginAs(1), isNull);
      final restartedService = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          fail('Ambiguous upload must not be retried after restart');
        }
        if (request.method == 'GET') {
          getCount++;
          return _listResponse(serverItems, request);
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final afterRestart = await restartedService.syncCurrentUser();
      expect(afterRestart.syncedUploads, 0);
      expect(afterRestart.unresolvedUploads, 1);
      expect(postCount, 1);
      expect(getCount, 2);
      final failedAfterRestart = db.rows.single;
      expect(failedAfterRestart.syncStatus, ScanSyncStatus.failed);
      expect(failedAfterRestart.cloudId, isNull);
      expect(failedAfterRestart.lastSyncError, 'NETWORK_ERROR');
      expect(failedAfterRestart.imagePath, imagePath);
      expect(failedAfterRestart.imageBytesBase64, imageBytes);

      final manualRefresh = await restartedService.syncCurrentUser();
      expect(manualRefresh.unresolvedUploads, 1);
      expect(postCount, 1);
      expect(getCount, 3);

      serverItems.add(
        _scanJson(id: 144, userId: 1, clientScanId: 'restart-scan'),
      );
      final reconciled = await restartedService.syncCurrentUser();
      expect(reconciled.mergedCloudRecords, 1);
      expect(reconciled.unresolvedUploads, 0);
      expect(postCount, 1);
      final reconciledRow = db.rows.single;
      expect(reconciledRow.syncStatus, ScanSyncStatus.synced);
      expect(reconciledRow.cloudId, 144);
      expect(reconciledRow.imagePath, imagePath);
      expect(reconciledRow.imageBytesBase64, imageBytes);
    },
  );

  test(
    'deleting an unresolved row without cloud confirmation keeps it locally',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      const imagePath = '/local/unconfirmed.jpg';
      final imageBytes = base64Encode([9, 9, 9]);
      await db.insertScan(
        ScanRecord(
          imagePath: imagePath,
          imageBytesBase64: imageBytes,
          diseaseName: 'Tomato___Late_blight',
          diseaseId: 'tomato_late_blight',
          confidence: 0.9,
          timestamp: DateTime.utc(2026, 10, 1),
          cropName: 'Tomato',
          clientScanId: 'unconfirmed-delete',
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: 1,
          lastSyncError: 'NETWORK_ERROR',
          syncUserId: 1,
        ),
      );
      var postCount = 0;
      var getCount = 0;
      final deletePaths = <String>[];
      final serverItems = <Map<String, dynamic>>[];
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          fail('Deletion must not retry the ambiguous upload');
        }
        if (request.method == 'GET') {
          getCount++;
          return _listResponse(serverItems, request);
        }
        if (request.method == 'DELETE') {
          deletePaths.add(request.url.path);
          serverItems.removeWhere(
            (item) => request.url.path.endsWith('/${item['id']}'),
          );
          return _success({'deleted': true, 'id': 95});
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final unresolved = await service.deleteScan(db.rows.single);
      expect(unresolved.deleted, isFalse);
      expect(unresolved.errorCode, 'SYNC_UNRESOLVED');
      expect(
        unresolved.localizedError(false),
        contains('could not be confirmed'),
      );
      expect(postCount, 0);
      expect(getCount, 1);
      expect(deletePaths, isEmpty);
      final kept = db.rows.single;
      expect(kept.id, isNotNull);
      expect(kept.syncStatus, ScanSyncStatus.failed);
      expect(kept.imagePath, imagePath);
      expect(kept.imageBytesBase64, imageBytes);

      serverItems.add(
        _scanJson(id: 95, userId: 1, clientScanId: 'unconfirmed-delete'),
      );
      final reconciled = await service.syncCurrentUser();
      expect(reconciled.mergedCloudRecords, 1);
      expect(reconciled.unresolvedUploads, 0);
      expect(db.rows, hasLength(1));
      expect(db.rows.single.syncStatus, ScanSyncStatus.synced);
      expect(db.rows.single.cloudId, 95);
      expect(db.rows.single.imagePath, imagePath);
      expect(db.rows.single.imageBytesBase64, imageBytes);

      final deleted = await service.deleteScan(db.rows.single);
      expect(deleted.deleted, isTrue);
      expect(deletePaths, ['/api/v1/scans/95']);
      expect(db.rows, isEmpty);
      final afterDelete = await service.syncCurrentUser();
      expect(afterDelete.mergedCloudRecords, 0);
      expect(db.rows, isEmpty);
      expect(postCount, 0);
    },
  );

  test(
    'delete waits for an in-flight upload and cloud sync does not recreate it',
    () async {
      final env = await _makeAuthEnv(loggedInUserId: 1);
      addTearDown(env.dispose);
      final db = _FakeDatabase();
      await db.insertScan(
        _pendingScan(
          clientScanId: 'race-delete-upload',
          imagePath: '/local/race-delete.jpg',
        ),
      );
      final postStarted = Completer<void>();
      final releasePost = Completer<void>();
      final serverItems = <Map<String, dynamic>>[];
      final deletePaths = <String>[];
      var postCount = 0;
      final service = _service(env, db, (request) async {
        if (request.method == 'POST') {
          postCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final diagnosis = body['diagnosis_result'] as Map<String, dynamic>;
          final clientId = diagnosis['client_scan_id'] as String;
          if (!postStarted.isCompleted) postStarted.complete();
          await releasePost.future;
          final item = _scanJson(id: 92, userId: 1, clientScanId: clientId);
          serverItems.add(item);
          return _success(item, statusCode: 201);
        }
        if (request.method == 'GET') {
          return _listResponse(
            List<Map<String, dynamic>>.of(serverItems),
            request,
          );
        }
        if (request.method == 'DELETE') {
          deletePaths.add(request.url.path);
          serverItems.removeWhere(
            (item) => request.url.path.endsWith('/${item['id']}'),
          );
          return _success({'deleted': true, 'id': 92});
        }
        fail('Unexpected scan request: ${request.method} ${request.url}');
      });

      final syncFuture = service.syncCurrentUser();
      await postStarted.future;
      final deleteFuture = service.deleteScan(db.rows.single);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(deletePaths, isEmpty);
      releasePost.complete();

      final syncResult = await syncFuture;
      final deleteResult = await deleteFuture;
      expect(syncResult.syncedUploads, 1);
      expect(deleteResult.deleted, isTrue);
      expect(postCount, 1);
      expect(deletePaths, ['/api/v1/scans/92']);
      expect(db.rows, isEmpty);

      final afterDelete = await service.syncCurrentUser();
      expect(afterDelete.mergedCloudRecords, 0);
      expect(postCount, 1);
      expect(db.rows, isEmpty);
    },
  );
}
