import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:multi_crop_disease_detector/models/scan_record.dart';
import 'package:multi_crop_disease_detector/services/database_service_web.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _storageKey = 'scan_history_records_v1';

Future<SharedPreferences> _resetPrefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

ScanRecord _scan({
  required String clientScanId,
  required String diseaseName,
  required DateTime timestamp,
  int? syncUserId,
  ScanSyncStatus syncStatus = ScanSyncStatus.localOnly,
  int? cloudId,
  String imagePath = '/local/leaf.jpg',
  String? imageBytesBase64 = 'AQIDBA==',
  int? id,
}) => ScanRecord(
  id: id,
  imagePath: imagePath,
  imageBytesBase64: imageBytesBase64,
  diseaseName: diseaseName,
  diseaseId: 'disease_id',
  confidence: 0.87,
  timestamp: timestamp,
  cropName: 'Tomato',
  clientScanId: clientScanId,
  cloudId: cloudId,
  syncStatus: syncStatus,
  syncAttempts: syncStatus == ScanSyncStatus.pending ? 0 : 1,
  lastSyncError: syncStatus == ScanSyncStatus.failed ? 'NETWORK_ERROR' : null,
  syncUserId: syncUserId,
  diagnosisResult: {
    'client_scan_id': clientScanId,
    'top_predictions': [
      {'disease': diseaseName, 'confidence': 0.87},
    ],
  },
);

void main() {
  test(
    'reads legacy persisted scans and fills safe local-only defaults',
    () async {
      final legacyTimestamp = DateTime.utc(2026, 2, 3, 4, 5, 6);
      final prefs = await _resetPrefs({
        _storageKey: jsonEncode([
          {
            'id': 7,
            'image_path': '/legacy/leaf.jpg',
            'image_bytes': 'AQID',
            'disease_name': 'Tomato___Late_blight',
            'disease_id': 'tomato_late_blight',
            'confidence': 0.93,
            'timestamp': legacyTimestamp.toIso8601String(),
            'crop_name': 'Tomato',
          },
        ]),
      });
      final db = DatabaseService();

      final rows = await db.getAllScans();

      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.id, 7);
      expect(row.imagePath, '/legacy/leaf.jpg');
      expect(row.imageBytesBase64, 'AQID');
      expect(row.imageBytes, [1, 2, 3]);
      expect(row.diseaseName, 'Tomato___Late_blight');
      expect(row.diseaseId, 'tomato_late_blight');
      expect(row.confidence, 0.93);
      expect(row.timestamp, legacyTimestamp);
      expect(row.cropName, 'Tomato');
      expect(row.clientScanId, isNull);
      expect(row.cloudId, isNull);
      expect(row.syncStatus, ScanSyncStatus.localOnly);
      expect(row.syncAttempts, 0);
      expect(row.lastSyncError, isNull);
      expect(row.syncUserId, isNull);
      expect(row.diagnosisResult, isNull);

      // Reading legacy storage must not rewrite or drop any existing fields.
      final raw = jsonDecode(prefs.getString(_storageKey)!) as List<dynamic>;
      expect(raw, hasLength(1));
      expect(
        (raw.single as Map<String, dynamic>)['image_path'],
        '/legacy/leaf.jpg',
      );
      expect((raw.single as Map<String, dynamic>)['image_bytes'], 'AQID');
    },
  );

  test(
    'strictly scopes rows by verified owner and keeps legacy rows untagged',
    () async {
      await _resetPrefs();
      final db = DatabaseService();
      await db.insertScan(
        _scan(
          clientScanId: 'legacy',
          diseaseName: 'Tomato___Late_blight',
          timestamp: DateTime.utc(2026, 1, 1),
        ),
      );
      await db.insertScan(
        _scan(
          clientScanId: 'user-1',
          diseaseName: 'Tomato___Early_blight',
          timestamp: DateTime.utc(2026, 1, 2),
          syncUserId: 1,
          syncStatus: ScanSyncStatus.pending,
        ),
      );
      await db.insertScan(
        _scan(
          clientScanId: 'user-2',
          diseaseName: 'Potato___Late_blight',
          timestamp: DateTime.utc(2026, 1, 3),
          syncUserId: 2,
          syncStatus: ScanSyncStatus.synced,
          cloudId: 44,
        ),
      );

      final localOnly = await db.getScansForScope();
      expect(localOnly.map((scan) => scan.clientScanId), ['legacy']);

      final user1 = await db.getScansForScope(syncUserId: 1);
      expect(user1.map((scan) => scan.clientScanId), ['user-1']);

      final user2 = await db.getScansForScope(syncUserId: 2);
      expect(user2.map((scan) => scan.clientScanId), ['user-2']);

      expect(await db.getScansForScope(syncUserId: 3), isEmpty);
      final all = await db.getAllScans();
      expect(all.map((scan) => scan.clientScanId), [
        'user-2',
        'user-1',
        'legacy',
      ]);
    },
  );

  test(
    'serializes concurrent inserts without losing scans or reusing ids',
    () async {
      await _resetPrefs();
      final db = DatabaseService();
      final results = await Future.wait([
        db.insertScan(
          _scan(
            clientScanId: 'a',
            diseaseName: 'Tomato___Late_blight',
            timestamp: DateTime.utc(2026, 3, 1),
          ),
        ),
        db.insertScan(
          _scan(
            clientScanId: 'b',
            diseaseName: 'Tomato___Early_blight',
            timestamp: DateTime.utc(2026, 3, 2),
          ),
        ),
        db.insertScan(
          _scan(
            clientScanId: 'c',
            diseaseName: 'Potato___Late_blight',
            timestamp: DateTime.utc(2026, 3, 3),
          ),
        ),
      ]);

      expect(results.toSet(), hasLength(3));
      final rows = await db.getScansForScope();
      expect(rows, hasLength(3));
      expect(rows.map((scan) => scan.clientScanId).toSet(), {'a', 'b', 'c'});
      expect(rows.map((scan) => scan.id).toSet(), results.toSet());
    },
  );

  test(
    'updates sync metadata only for the owner and preserves local images',
    () async {
      await _resetPrefs();
      final db = DatabaseService();
      const imagePath = '/device/local-image.jpg';
      const imageBytes = 'CgsMDQ4=';
      final localId = await db.insertScan(
        _scan(
          clientScanId: 'owned-scan',
          diseaseName: 'Tomato___Late_blight',
          timestamp: DateTime.utc(2026, 4, 1),
          syncUserId: 1,
          syncStatus: ScanSyncStatus.pending,
          imagePath: imagePath,
          imageBytesBase64: imageBytes,
        ),
      );
      final otherId = await db.insertScan(
        _scan(
          clientScanId: 'other-scan',
          diseaseName: 'Tomato___Early_blight',
          timestamp: DateTime.utc(2026, 4, 2),
          syncUserId: 2,
          syncStatus: ScanSyncStatus.pending,
          imagePath: '/device/other.jpg',
          imageBytesBase64: imageBytes,
        ),
      );

      expect(
        await db.updateScanSyncState(
          id: localId,
          syncUserId: 2,
          syncStatus: ScanSyncStatus.synced,
          cloudId: 99,
        ),
        0,
      );
      expect(
        await db.updateScanSyncState(
          id: otherId,
          syncUserId: 1,
          syncStatus: ScanSyncStatus.failed,
          lastSyncError: 'NETWORK_ERROR',
        ),
        0,
      );

      expect(
        await db.updateScanSyncState(
          id: localId,
          syncUserId: 1,
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: 1,
          lastSyncError: 'UPLOAD_IN_PROGRESS',
        ),
        1,
      );
      expect(
        await db.updateScanSyncState(
          id: localId,
          syncUserId: 1,
          syncStatus: ScanSyncStatus.synced,
          cloudId: 123,
          syncAttempts: 1,
          clearLastSyncError: true,
        ),
        1,
      );

      final owned = (await db.getScansForScope(syncUserId: 1)).single;
      expect(owned.syncStatus, ScanSyncStatus.synced);
      expect(owned.cloudId, 123);
      expect(owned.syncAttempts, 1);
      expect(owned.lastSyncError, isNull);
      expect(owned.imagePath, imagePath);
      expect(owned.imageBytesBase64, imageBytes);
      expect(owned.clientScanId, 'owned-scan');

      final other = (await db.getScansForScope(syncUserId: 2)).single;
      expect(other.syncStatus, ScanSyncStatus.pending);
      expect(other.cloudId, isNull);
      expect(other.imagePath, '/device/other.jpg');
      expect(other.imageBytesBase64, imageBytes);
    },
  );

  test('pending lookup is owner scoped and ordered oldest first', () async {
    await _resetPrefs();
    final db = DatabaseService();
    await db.insertScan(
      _scan(
        clientScanId: 'newer-pending',
        diseaseName: 'Tomato___Late_blight',
        timestamp: DateTime.utc(2026, 5, 2),
        syncUserId: 1,
        syncStatus: ScanSyncStatus.pending,
      ),
    );
    await db.insertScan(
      _scan(
        clientScanId: 'older-pending',
        diseaseName: 'Tomato___Late_blight',
        timestamp: DateTime.utc(2026, 5, 1),
        syncUserId: 1,
        syncStatus: ScanSyncStatus.pending,
      ),
    );
    await db.insertScan(
      _scan(
        clientScanId: 'failed-row',
        diseaseName: 'Tomato___Late_blight',
        timestamp: DateTime.utc(2026, 4, 30),
        syncUserId: 1,
        syncStatus: ScanSyncStatus.failed,
      ),
    );
    await db.insertScan(
      _scan(
        clientScanId: 'local-only-pending',
        diseaseName: 'Tomato___Late_blight',
        timestamp: DateTime.utc(2026, 4, 29),
        syncStatus: ScanSyncStatus.pending,
      ),
    );
    await db.insertScan(
      _scan(
        clientScanId: 'other-user-pending',
        diseaseName: 'Tomato___Late_blight',
        timestamp: DateTime.utc(2026, 4, 28),
        syncUserId: 2,
        syncStatus: ScanSyncStatus.pending,
      ),
    );

    final pending = await db.getPendingScansForUser(1);
    expect(pending.map((scan) => scan.clientScanId), [
      'older-pending',
      'newer-pending',
    ]);
  });

  test(
    'cloud-only records merge with empty image path and owner-guarded deletion',
    () async {
      await _resetPrefs();
      final db = DatabaseService();
      final localId = await db.insertScan(
        _scan(
          clientScanId: 'new-scan',
          diseaseName: 'Tomato___Late_blight',
          timestamp: DateTime.utc(2026, 6, 1),
          syncUserId: 1,
          syncStatus: ScanSyncStatus.pending,
        ),
      );
      final cloudOnlyId = await db.insertScan(
        ScanRecord(
          imagePath: '',
          diseaseName: 'Tomato___Early_blight',
          diseaseId: 'tomato_early_blight',
          confidence: 0.8,
          timestamp: DateTime.utc(2026, 6, 2),
          cropName: 'Tomato',
          clientScanId: 'cloud-only',
          cloudId: 500,
          syncStatus: ScanSyncStatus.synced,
          syncUserId: 1,
        ),
      );

      final owned = await db.getScansForScope(syncUserId: 1);
      expect(owned.map((scan) => scan.clientScanId), [
        'cloud-only',
        'new-scan',
      ]);
      final cloudOnly = owned.first;
      expect(cloudOnly.id, cloudOnlyId);
      expect(cloudOnly.imagePath, '');
      expect(cloudOnly.imageBytesBase64, isNull);
      expect(cloudOnly.imageBytes, isNull);
      expect(cloudOnly.cloudId, 500);
      expect(
        await db.findScanByClientId(syncUserId: 1, clientScanId: 'cloud-only'),
        isNotNull,
      );
      expect(
        await db.findScanByCloudId(syncUserId: 1, cloudId: 500),
        isNotNull,
      );
      expect(
        await db.findScanByClientId(syncUserId: 2, clientScanId: 'cloud-only'),
        isNull,
      );
      expect(await db.findScanByCloudId(syncUserId: 2, cloudId: 500), isNull);

      expect(await db.deleteScanForUser(id: cloudOnlyId, syncUserId: 2), 0);
      expect(await db.getScanById(cloudOnlyId), isNotNull);

      expect(await db.deleteScanForUser(id: cloudOnlyId, syncUserId: 1), 1);
      expect(await db.getScanById(cloudOnlyId), isNull);
      expect(await db.deleteScan(localId), 1);
      expect(await db.getAllScans(), isEmpty);
    },
  );
}
