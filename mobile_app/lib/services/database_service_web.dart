import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/scan_record.dart';

class DatabaseService {
  DatabaseService._internal();

  factory DatabaseService() => _instance;

  static final DatabaseService _instance = DatabaseService._internal();

  static const String _storageKey = 'scan_history_records_v1';

  Future<void> _writeQueue = Future<void>.value();

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  Future<int> insertScan(ScanRecord scan) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final nextId = scans.fold<int>(
            0,
            (largest, scan) => scan.id != null && scan.id! > largest
                ? scan.id!
                : largest,
          ) +
          1;

      final storedScan = scan.copyWith(id: nextId);
      scans.add(storedScan);
      await _saveScans(scans);
      return nextId;
    });
  }

  Future<List<ScanRecord>> getAllScans() {
    return _synchronized(() async {
      final scans = await _loadScans();
      scans.sort(_newestFirst);
      return scans;
    });
  }

  Future<List<ScanRecord>> getScansForScope({int? syncUserId}) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final scoped = scans
          .where(
            (scan) => syncUserId == null
                ? scan.syncUserId == null
                : scan.syncUserId == syncUserId,
          )
          .toList(growable: true);
      scoped.sort(_newestFirst);
      return scoped;
    });
  }

  int _newestFirst(ScanRecord a, ScanRecord b) {
    final byTimestamp = b.timestamp.compareTo(a.timestamp);
    if (byTimestamp != 0) return byTimestamp;
    return (b.id ?? 0).compareTo(a.id ?? 0);
  }

  Future<ScanRecord?> getScanById(int id) {
    return _synchronized(() async {
      final scans = await _loadScans();
      for (final scan in scans) {
        if (scan.id == id) return scan;
      }
      return null;
    });
  }

  Future<ScanRecord?> findScanByClientId({
    required int syncUserId,
    required String clientScanId,
  }) {
    return _synchronized(() async {
      final scans = await _loadScans();
      for (final scan in scans) {
        if (scan.syncUserId == syncUserId &&
            scan.clientScanId == clientScanId) {
          return scan;
        }
      }
      return null;
    });
  }

  Future<ScanRecord?> findScanByCloudId({
    required int syncUserId,
    required int cloudId,
  }) {
    return _synchronized(() async {
      final scans = await _loadScans();
      for (final scan in scans) {
        if (scan.syncUserId == syncUserId && scan.cloudId == cloudId) {
          return scan;
        }
      }
      return null;
    });
  }

  Future<List<ScanRecord>> getPendingScansForUser(int syncUserId) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final pending = scans
          .where(
            (scan) =>
                scan.syncUserId == syncUserId &&
                scan.syncStatus == ScanSyncStatus.pending,
          )
          .toList(growable: true);
      pending.sort((a, b) {
        final byTimestamp = a.timestamp.compareTo(b.timestamp);
        if (byTimestamp != 0) return byTimestamp;
        return (a.id ?? 0).compareTo(b.id ?? 0);
      });
      return pending;
    });
  }

  Future<int> updateScanSyncState({
    required int id,
    required int syncUserId,
    ScanSyncStatus? syncStatus,
    int? cloudId,
    int? syncAttempts,
    String? lastSyncError,
    bool clearLastSyncError = false,
  }) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final index = scans.indexWhere(
        (scan) => scan.id == id && scan.syncUserId == syncUserId,
      );
      if (index < 0) return 0;

      final current = scans[index];
      scans[index] = current.copyWith(
        cloudId: cloudId,
        syncStatus: syncStatus,
        syncAttempts: syncAttempts,
        lastSyncError: lastSyncError,
        clearLastSyncError: clearLastSyncError,
      );
      await _saveScans(scans);
      return 1;
    });
  }

  Future<int> deleteScan(int id) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final originalLength = scans.length;
      scans.removeWhere((scan) => scan.id == id);
      await _saveScans(scans);
      return originalLength - scans.length;
    });
  }

  Future<int> deleteScanForUser({
    required int id,
    required int syncUserId,
  }) {
    return _synchronized(() async {
      final scans = await _loadScans();
      final originalLength = scans.length;
      scans.removeWhere(
        (scan) => scan.id == id && scan.syncUserId == syncUserId,
      );
      await _saveScans(scans);
      return originalLength - scans.length;
    });
  }

  Future<void> close() async {}

  Future<List<ScanRecord>> _loadScans() async {
    final preferences = await SharedPreferences.getInstance();
    final storedValue = preferences.getString(_storageKey);
    if (storedValue == null || storedValue.isEmpty) {
      return [];
    }

    final decodedValue = jsonDecode(storedValue);
    if (decodedValue is! List) {
      return [];
    }

    return decodedValue
        .whereType<Map>()
        .map((item) => ScanRecord.fromMap(Map<String, Object?>.from(item)))
        .toList(growable: true);
  }

  Future<void> _saveScans(List<ScanRecord> scans) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _storageKey,
      jsonEncode([for (final scan in scans) scan.toMap()]),
    );
  }
}
