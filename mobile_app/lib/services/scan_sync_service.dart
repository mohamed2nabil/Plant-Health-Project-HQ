import 'dart:async';

import '../models/scan_record.dart';
import 'api_client.dart';
import 'auth_service.dart';
import 'database_service.dart';

enum ScanHistoryScopeKind { localOnly, registered, blocked }

class ScanHistoryScopeSnapshot {
  const ScanHistoryScopeSnapshot._({
    required this.kind,
    required this.epoch,
    this.userId,
  });

  final ScanHistoryScopeKind kind;
  final int epoch;
  final int? userId;

  factory ScanHistoryScopeSnapshot.capture(AuthService auth) {
    final epoch = auth.sessionEpoch;
    if (auth.isLoggedIn && !auth.isGuest) {
      final userId = auth.currentUser?.id;
      if (userId == null) {
        return ScanHistoryScopeSnapshot._(
          kind: ScanHistoryScopeKind.blocked,
          epoch: epoch,
        );
      }
      return ScanHistoryScopeSnapshot._(
        kind: ScanHistoryScopeKind.registered,
        epoch: epoch,
        userId: userId,
      );
    }
    return ScanHistoryScopeSnapshot._(
      kind: ScanHistoryScopeKind.localOnly,
      epoch: epoch,
    );
  }

  bool isCurrent(AuthService auth) {
    if (epoch != auth.sessionEpoch) return false;
    switch (kind) {
      case ScanHistoryScopeKind.blocked:
        return auth.isLoggedIn && !auth.isGuest && auth.currentUser?.id == null;
      case ScanHistoryScopeKind.registered:
        return auth.isUserSessionCurrent(epoch: epoch, userId: userId!);
      case ScanHistoryScopeKind.localOnly:
        return !auth.isLoggedIn || auth.isGuest;
    }
  }

  String get key {
    switch (kind) {
      case ScanHistoryScopeKind.blocked:
        return 'blocked:$epoch';
      case ScanHistoryScopeKind.registered:
        return 'user:$userId:$epoch';
      case ScanHistoryScopeKind.localOnly:
        return 'local:$epoch';
    }
  }
}

class ScopedScansLoad {
  const ScopedScansLoad({
    this.scans = const [],
    this.sessionChanged = false,
    this.blocked = false,
  });

  final List<ScanRecord> scans;
  final bool sessionChanged;
  final bool blocked;
}

class ScanSyncResult {
  const ScanSyncResult({
    this.syncedUploads = 0,
    this.mergedCloudRecords = 0,
    this.unresolvedUploads = 0,
    this.errorCode,
    this.sessionChanged = false,
    this.skipped = false,
  });

  final int syncedUploads;
  final int mergedCloudRecords;
  final int unresolvedUploads;
  final String? errorCode;
  final bool sessionChanged;
  final bool skipped;

  String? localizedError(bool isAr) {
    final code = errorCode;
    if (code == null) return null;
    return AuthService.authErrorMessage(code, isAr: isAr);
  }
}

class ScanDeleteResult {
  const ScanDeleteResult({
    required this.deleted,
    this.errorCode,
    this.sessionChanged = false,
  });

  final bool deleted;
  final String? errorCode;
  final bool sessionChanged;

  String? localizedError(bool isAr) {
    final code = errorCode;
    if (code == null) return null;
    return AuthService.authErrorMessage(code, isAr: isAr);
  }
}

class _CloudFetchResult {
  const _CloudFetchResult({
    this.items = const [],
    this.errorCode,
    this.sessionChanged = false,
  });

  final List<Map<String, dynamic>> items;
  final String? errorCode;
  final bool sessionChanged;
}

class _ParsedCloudScan {
  const _ParsedCloudScan({
    required this.id,
    required this.cropName,
    required this.diseaseName,
    required this.confidence,
    required this.createdAt,
    required this.diseaseId,
    required this.clientScanId,
    required this.diagnosisResult,
  });

  final int id;
  final String cropName;
  final String diseaseName;
  final double confidence;
  final DateTime createdAt;
  final String? diseaseId;
  final String? clientScanId;
  final Map<String, dynamic>? diagnosisResult;
}

class _MergeResult {
  const _MergeResult({this.merged = 0, this.sessionChanged = false});

  final int merged;
  final bool sessionChanged;
}

class ScanSyncService {
  ScanSyncService({
    required AuthService auth,
    ApiClient? apiClient,
    DatabaseService? database,
    bool retryInterruptedUploads = const bool.fromEnvironment(
      'SCAN_IDEMPOTENT_RETRIES',
    ),
  }) : _auth = auth,
       _api = apiClient ?? ApiClient(),
       _ownsApi = apiClient == null,
       _db = database ?? DatabaseService(),
       _retryInterruptedUploads = retryInterruptedUploads;

  static final Expando<ScanSyncService> _sharedInstances =
      Expando<ScanSyncService>('ScanSyncService');

  factory ScanSyncService.forAuth(
    AuthService auth, {
    ApiClient? apiClient,
    DatabaseService? database,
  }) {
    final existing = _sharedInstances[auth];
    if (existing != null) return existing;
    final service = ScanSyncService(
      auth: auth,
      apiClient: apiClient,
      database: database,
    );
    _sharedInstances[auth] = service;
    return service;
  }

  final AuthService _auth;
  final ApiClient _api;
  final bool _ownsApi;
  final DatabaseService _db;
  final bool _retryInterruptedUploads;

  final Map<int, Future<void>> _userLocks = {};
  final Map<String, Future<ScanSyncResult>> _activeSyncs = {};

  static const _localImageKeys = {
    'image_path',
    'image_bytes',
    'imagePath',
    'imageBytes',
    'local_image_path',
    'localImagePath',
  };

  Future<ScopedScansLoad> loadScopedHistory() async {
    final scope = ScanHistoryScopeSnapshot.capture(_auth);
    if (scope.kind == ScanHistoryScopeKind.blocked) {
      return const ScopedScansLoad(blocked: true);
    }

    final scans = await _db.getScansForScope(
      syncUserId: scope.kind == ScanHistoryScopeKind.registered
          ? scope.userId
          : null,
    );
    if (!scope.isCurrent(_auth)) {
      return const ScopedScansLoad(sessionChanged: true);
    }
    return ScopedScansLoad(scans: scans);
  }

  Future<T> _withUserLock<T>(int userId, Future<T> Function() action) {
    final previous = _userLocks[userId] ?? Future<void>.value();
    final result = Completer<T>();
    final gate = Completer<void>();
    _userLocks[userId] = gate.future;
    previous.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      } finally {
        if (!gate.isCompleted) gate.complete();
        if (identical(_userLocks[userId], gate.future)) {
          _userLocks.remove(userId);
        }
      }
    });
    return result.future;
  }

  bool _isCurrent(RegisteredUserSession session) {
    return _auth.isUserSessionCurrent(
      epoch: session.epoch,
      userId: session.userId,
    );
  }

  Future<ScanSyncResult> syncCurrentUser() async {
    if (!_auth.isLoggedIn || _auth.isGuest) {
      return const ScanSyncResult(errorCode: 'REGISTERED_ACCOUNT_REQUIRED');
    }
    if (_auth.currentUserId == null) {
      return const ScanSyncResult(skipped: true);
    }

    final session = await _auth.beginRegisteredUserSession();
    if (session == null) {
      return const ScanSyncResult(sessionChanged: true);
    }

    final key = '${session.userId}:${session.epoch}';
    final active = _activeSyncs[key];
    if (active != null) return active;

    final future = _withUserLock(session.userId, () => _runSync(session));
    _activeSyncs[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_activeSyncs[key], future)) {
        _activeSyncs.remove(key);
      }
    }
  }

  Future<ScanSyncResult> _runSync(RegisteredUserSession session) async {
    if (!_isCurrent(session)) {
      return const ScanSyncResult(sessionChanged: true);
    }

    var syncedUploads = 0;
    var mergedCloudRecords = 0;
    String? firstError;
    var sessionChanged = false;

    final pending = [
      ...await _db.getPendingScansForUser(session.userId),
      if (_retryInterruptedUploads)
        ...(await _db.getScansForScope(
          syncUserId: session.userId,
        )).where(_isUnresolvedUpload),
    ];
    if (!_isCurrent(session)) {
      return const ScanSyncResult(sessionChanged: true);
    }

    for (final scan in pending) {
      if (!_isCurrent(session)) {
        sessionChanged = true;
        break;
      }
      final localId = scan.id;
      if (localId == null ||
          scan.syncUserId != session.userId ||
          scan.cloudId != null ||
          scan.clientScanId == null ||
          scan.clientScanId!.isEmpty) {
        continue;
      }

      final validationError = _validateScanForUpload(scan);
      if (validationError != null) {
        await _db.updateScanSyncState(
          id: localId,
          syncUserId: session.userId,
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: scan.syncAttempts + 1,
          lastSyncError: validationError,
        );
        firstError ??= validationError;
        continue;
      }

      final attempts = scan.syncAttempts + 1;
      // Save the attempt under this owner before sending. Both upload and
      // deletion use the same user lock, so a deleted row cannot be replayed.
      final preflightUpdated = await _db.updateScanSyncState(
        id: localId,
        syncUserId: session.userId,
        syncStatus: ScanSyncStatus.failed,
        syncAttempts: attempts,
        lastSyncError: 'UPLOAD_IN_PROGRESS',
      );
      if (!_isCurrent(session)) {
        sessionChanged = true;
        break;
      }
      if (preflightUpdated <= 0) continue;

      try {
        final data = await _api.createScan(
          session.token,
          cropName: scan.cropName.trim(),
          diseaseName: scan.diseaseName.trim(),
          confidence: scan.confidence,
          clientScanId: _retryInterruptedUploads ? scan.clientScanId : null,
          diagnosisResult: _diagnosisPayload(scan),
        );
        if (!_isCurrent(session)) {
          sessionChanged = true;
          break;
        }
        final rawUserId = data['user_id'];
        final rawId = data['id'];
        if (rawUserId is! num ||
            rawUserId.toInt() != session.userId ||
            rawId is! num ||
            rawId.toInt() <= 0) {
          await _db.updateScanSyncState(
            id: localId,
            syncUserId: session.userId,
            syncStatus: ScanSyncStatus.failed,
            syncAttempts: attempts,
            lastSyncError: 'INVALID_RESPONSE',
          );
          firstError ??= 'INVALID_RESPONSE';
          break;
        }
        final updated = await _db.updateScanSyncState(
          id: localId,
          syncUserId: session.userId,
          syncStatus: ScanSyncStatus.synced,
          cloudId: rawId.toInt(),
          syncAttempts: attempts,
          clearLastSyncError: true,
        );
        if (updated > 0) syncedUploads++;
      } on ApiException catch (error) {
        await _auth.handleUserSessionApiFailure(session.epoch, error);
        if (!_isCurrent(session)) {
          sessionChanged = true;
          firstError ??= error.code;
          break;
        }
        if (_isAmbiguousApiFailure(error)) {
          final code = _normalizedSyncError(error);
          await _db.updateScanSyncState(
            id: localId,
            syncUserId: session.userId,
            syncStatus: ScanSyncStatus.failed,
            syncAttempts: attempts,
            lastSyncError: code,
          );
          firstError ??= code;
          break;
        }
        if (error.statusCode == 422 || error.code == 'VALIDATION_ERROR') {
          await _db.updateScanSyncState(
            id: localId,
            syncUserId: session.userId,
            syncStatus: ScanSyncStatus.failed,
            syncAttempts: attempts,
            lastSyncError: 'VALIDATION_ERROR',
          );
          firstError ??= 'VALIDATION_ERROR';
          continue;
        }
        if (error.statusCode == 429 || error.code == 'RATE_LIMITED') {
          await _db.updateScanSyncState(
            id: localId,
            syncUserId: session.userId,
            syncStatus: ScanSyncStatus.pending,
            syncAttempts: attempts,
            lastSyncError: 'RATE_LIMITED',
          );
          firstError ??= 'RATE_LIMITED';
          break;
        }
        if (error.statusCode != null &&
            error.statusCode! >= 400 &&
            error.statusCode! < 500) {
          final code = _normalizedSyncError(error);
          await _db.updateScanSyncState(
            id: localId,
            syncUserId: session.userId,
            syncStatus: ScanSyncStatus.failed,
            syncAttempts: attempts,
            lastSyncError: code,
          );
          firstError ??= code;
          continue;
        }
        final code = _normalizedSyncError(error);
        await _db.updateScanSyncState(
          id: localId,
          syncUserId: session.userId,
          syncStatus: ScanSyncStatus.pending,
          syncAttempts: attempts,
          lastSyncError: code,
        );
        firstError ??= code;
        break;
      } catch (_) {
        if (!_isCurrent(session)) {
          sessionChanged = true;
          break;
        }
        await _db.updateScanSyncState(
          id: localId,
          syncUserId: session.userId,
          syncStatus: ScanSyncStatus.failed,
          syncAttempts: attempts,
          lastSyncError: 'UNKNOWN',
        );
        firstError ??= 'UNKNOWN';
        break;
      }
    }

    if (sessionChanged || !_isCurrent(session)) {
      return ScanSyncResult(
        syncedUploads: syncedUploads,
        mergedCloudRecords: mergedCloudRecords,
        errorCode: firstError,
        sessionChanged: true,
      );
    }

    final fetched = await _fetchCloudScans(session);
    if (fetched.sessionChanged || !_isCurrent(session)) {
      return ScanSyncResult(
        syncedUploads: syncedUploads,
        mergedCloudRecords: mergedCloudRecords,
        errorCode: firstError ?? fetched.errorCode,
        sessionChanged: true,
      );
    }
    if (fetched.errorCode != null) {
      firstError ??= fetched.errorCode;
    } else {
      final merge = await _mergeCloudScans(session, fetched.items);
      if (merge.sessionChanged || !_isCurrent(session)) {
        return ScanSyncResult(
          syncedUploads: syncedUploads,
          mergedCloudRecords: mergedCloudRecords,
          errorCode: firstError,
          sessionChanged: true,
        );
      }
      mergedCloudRecords += merge.merged;
    }

    final userScans = await _db.getScansForScope(syncUserId: session.userId);
    if (!_isCurrent(session)) {
      return ScanSyncResult(
        syncedUploads: syncedUploads,
        mergedCloudRecords: mergedCloudRecords,
        errorCode: firstError,
        sessionChanged: true,
      );
    }
    final unresolvedUploads = userScans.where(_isUnresolvedUpload).length;

    return ScanSyncResult(
      syncedUploads: syncedUploads,
      mergedCloudRecords: mergedCloudRecords,
      unresolvedUploads: unresolvedUploads,
      errorCode: firstError,
    );
  }

  bool _isUnresolvedUpload(ScanRecord scan) =>
      scan.syncStatus == ScanSyncStatus.failed &&
      scan.cloudId == null &&
      (scan.clientScanId?.isNotEmpty ?? false) &&
      _isAmbiguousFailureCode(scan.lastSyncError);

  bool _isAmbiguousApiFailure(ApiException error) {
    final status = error.statusCode;
    if (status != null && status >= 400) return status == 408 || status >= 500;
    final code = error.code;
    return code == 'NETWORK_TIMEOUT' ||
        code == 'NETWORK_ERROR' ||
        code == 'INVALID_RESPONSE' ||
        code == 'SERVICE_UNAVAILABLE' ||
        code == 'DATABASE_NOT_CONFIGURED' ||
        code == 'HTTP_ERROR';
  }

  String _normalizedSyncError(ApiException error) {
    final status = error.statusCode;
    if (status != null && status >= 500) {
      return 'SERVICE_UNAVAILABLE';
    }
    return error.code;
  }

  bool _isAmbiguousFailureCode(String? code) {
    if (code == null) return true;
    switch (code) {
      case 'NETWORK_TIMEOUT':
      case 'NETWORK_ERROR':
      case 'INVALID_RESPONSE':
      case 'SERVICE_UNAVAILABLE':
      case 'DATABASE_NOT_CONFIGURED':
      case 'HTTP_ERROR':
      case 'UNKNOWN':
      case 'UPLOAD_IN_PROGRESS':
        return true;
      default:
        return false;
    }
  }

  String? _validateScanForUpload(ScanRecord scan) {
    final crop = scan.cropName.trim();
    final disease = scan.diseaseName.trim();
    if (crop.isEmpty || crop.length > 80) return 'VALIDATION_ERROR';
    if (disease.isEmpty || disease.length > 120) return 'VALIDATION_ERROR';
    if (!scan.confidence.isFinite ||
        scan.confidence < 0 ||
        scan.confidence > 1) {
      return 'VALIDATION_ERROR';
    }
    return null;
  }

  Map<String, dynamic> _diagnosisPayload(ScanRecord scan) {
    final payload = <String, dynamic>{};
    final existing = scan.diagnosisResult;
    if (existing != null) {
      for (final entry in existing.entries) {
        if (_localImageKeys.contains(entry.key)) continue;
        payload[entry.key] = entry.value;
      }
    }
    final clientId = scan.clientScanId;
    if (clientId != null && clientId.isNotEmpty) {
      payload['client_scan_id'] = clientId;
    }
    final diseaseId = scan.diseaseId;
    if (diseaseId != null && diseaseId.isNotEmpty) {
      payload['disease_id'] = diseaseId;
    }
    payload.putIfAbsent(
      'local_created_at',
      () => scan.timestamp.toIso8601String(),
    );
    return payload;
  }

  Future<_CloudFetchResult> _fetchCloudScans(
    RegisteredUserSession session,
  ) async {
    final items = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      if (!_isCurrent(session)) {
        return const _CloudFetchResult(sessionChanged: true);
      }
      Map<String, dynamic> data;
      try {
        data = await _api.listScans(session.token, limit: 100, offset: offset);
      } on ApiException catch (error) {
        await _auth.handleUserSessionApiFailure(session.epoch, error);
        if (!_isCurrent(session)) {
          return const _CloudFetchResult(sessionChanged: true);
        }
        return _CloudFetchResult(errorCode: _normalizedSyncError(error));
      } catch (_) {
        if (!_isCurrent(session)) {
          return const _CloudFetchResult(sessionChanged: true);
        }
        return const _CloudFetchResult(errorCode: 'UNKNOWN');
      }
      if (!_isCurrent(session)) {
        return const _CloudFetchResult(sessionChanged: true);
      }

      final rawItems = data['items'];
      final rawTotal = data['total'];
      if (rawItems is! List || rawTotal is! num) {
        return const _CloudFetchResult(errorCode: 'INVALID_RESPONSE');
      }
      for (final raw in rawItems) {
        if (raw is! Map) {
          return const _CloudFetchResult(errorCode: 'INVALID_RESPONSE');
        }
        items.add(Map<String, dynamic>.from(raw));
      }
      offset += rawItems.length;
      if (rawItems.isEmpty || offset >= rawTotal.toInt()) {
        break;
      }
    }
    return _CloudFetchResult(items: items);
  }

  Future<_MergeResult> _mergeCloudScans(
    RegisteredUserSession session,
    List<Map<String, dynamic>> items,
  ) async {
    var merged = 0;
    for (final item in items) {
      if (!_isCurrent(session)) {
        return _MergeResult(merged: merged, sessionChanged: true);
      }
      final parsed = _parseCloudScan(item, session.userId);
      if (parsed == null) continue;

      ScanRecord? local;
      if (parsed.clientScanId != null) {
        local = await _db.findScanByClientId(
          syncUserId: session.userId,
          clientScanId: parsed.clientScanId!,
        );
        if (!_isCurrent(session)) {
          return _MergeResult(merged: merged, sessionChanged: true);
        }
      }
      local ??= await _db.findScanByCloudId(
        syncUserId: session.userId,
        cloudId: parsed.id,
      );
      if (!_isCurrent(session)) {
        return _MergeResult(merged: merged, sessionChanged: true);
      }

      if (local != null) {
        if (local.id == null) continue;
        if (local.lastSyncError == 'SCAN_CONFLICT') continue;
        if (local.cloudId != null && local.cloudId != parsed.id) {
          continue;
        }
        if (local.syncStatus == ScanSyncStatus.synced &&
            local.cloudId == parsed.id) {
          continue;
        }
        final updated = await _db.updateScanSyncState(
          id: local.id!,
          syncUserId: session.userId,
          syncStatus: ScanSyncStatus.synced,
          cloudId: parsed.id,
          clearLastSyncError: true,
        );
        if (updated > 0) merged++;
        continue;
      }

      await _db.insertScan(
        ScanRecord(
          imagePath: '',
          diseaseName: parsed.diseaseName,
          diseaseId: parsed.diseaseId,
          confidence: parsed.confidence,
          timestamp: parsed.createdAt,
          cropName: parsed.cropName,
          clientScanId: parsed.clientScanId,
          cloudId: parsed.id,
          syncStatus: ScanSyncStatus.synced,
          syncAttempts: 0,
          syncUserId: session.userId,
          diagnosisResult: parsed.diagnosisResult,
        ),
      );
      merged++;
    }
    return _MergeResult(merged: merged);
  }

  _ParsedCloudScan? _parseCloudScan(
    Map<String, dynamic> item,
    int expectedUserId,
  ) {
    final id = item['id'];
    final userId = item['user_id'];
    final crop = item['crop_name'];
    final disease = item['disease_name'];
    final confidence = item['confidence'];
    final createdAtRaw = item['created_at'];
    if (id is! num ||
        id.toInt() <= 0 ||
        userId is! num ||
        userId.toInt() != expectedUserId ||
        crop is! String ||
        crop.trim().isEmpty ||
        disease is! String ||
        disease.trim().isEmpty ||
        confidence is! num ||
        createdAtRaw is! String) {
      return null;
    }
    final confidenceValue = confidence.toDouble();
    if (!confidenceValue.isFinite ||
        confidenceValue < 0 ||
        confidenceValue > 1) {
      return null;
    }
    final createdAt = DateTime.tryParse(createdAtRaw);
    if (createdAt == null) return null;

    Map<String, dynamic>? diagnosisResult;
    final rawDiagnosis = item['diagnosis_result'];
    if (rawDiagnosis is Map) {
      diagnosisResult = Map<String, dynamic>.from(rawDiagnosis);
    }
    final rawClientId = diagnosisResult?['client_scan_id'];
    final rawDiseaseId = diagnosisResult?['disease_id'];
    return _ParsedCloudScan(
      id: id.toInt(),
      cropName: crop,
      diseaseName: disease,
      confidence: confidenceValue,
      createdAt: createdAt.toLocal(),
      diseaseId: rawDiseaseId is String && rawDiseaseId.isNotEmpty
          ? rawDiseaseId
          : null,
      clientScanId: rawClientId is String && rawClientId.isNotEmpty
          ? rawClientId
          : null,
      diagnosisResult: diagnosisResult,
    );
  }

  Future<ScanDeleteResult> deleteScan(ScanRecord scan) async {
    final id = scan.id;
    if (id == null) {
      return const ScanDeleteResult(
        deleted: false,
        errorCode: 'SCAN_NOT_FOUND',
      );
    }

    final initialEpoch = _auth.sessionEpoch;
    final stored = await _db.getScanById(id);
    if (initialEpoch != _auth.sessionEpoch) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }
    if (stored == null) {
      return const ScanDeleteResult(deleted: true);
    }

    if (stored.syncUserId == null) {
      final isLocalScope = !_auth.isLoggedIn || _auth.isGuest;
      if (!isLocalScope || initialEpoch != _auth.sessionEpoch) {
        return const ScanDeleteResult(deleted: false, sessionChanged: true);
      }
      final removed = await _db.deleteScan(id);
      if (initialEpoch != _auth.sessionEpoch) {
        return const ScanDeleteResult(deleted: false, sessionChanged: true);
      }
      return ScanDeleteResult(deleted: removed > 0);
    }

    final ownerId = stored.syncUserId!;
    if (!_auth.isLoggedIn ||
        _auth.isGuest ||
        _auth.currentUser?.id != ownerId ||
        initialEpoch != _auth.sessionEpoch) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }

    final session = await _auth.beginRegisteredUserSession();
    if (session == null || session.userId != ownerId) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }

    return _withUserLock(session.userId, () => _deleteOwnedScan(session, id));
  }

  Future<ScanDeleteResult> _deleteOwnedScan(
    RegisteredUserSession session,
    int scanId,
  ) async {
    if (!_isCurrent(session)) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }
    final row = await _db.getScanById(scanId);
    if (!_isCurrent(session)) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }
    if (row == null) return const ScanDeleteResult(deleted: true);
    if (row.syncUserId != session.userId) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }

    var cloudId = row.cloudId;
    final clientId = row.clientScanId;
    if (cloudId == null &&
        row.syncStatus == ScanSyncStatus.failed &&
        clientId != null &&
        clientId.isNotEmpty &&
        _isAmbiguousFailureCode(row.lastSyncError)) {
      final fetched = await _fetchCloudScans(session);
      if (fetched.sessionChanged || !_isCurrent(session)) {
        return const ScanDeleteResult(deleted: false, sessionChanged: true);
      }
      if (fetched.errorCode != null) {
        return ScanDeleteResult(deleted: false, errorCode: fetched.errorCode);
      }
      for (final item in fetched.items) {
        final parsed = _parseCloudScan(item, session.userId);
        if (parsed != null && parsed.clientScanId == clientId) {
          cloudId = parsed.id;
          break;
        }
      }
      if (cloudId == null) {
        // The original POST outcome is still unknown. Removing the local row
        // now could let a later cloud pull recreate it as a placeholder, so
        // preserve it until the server record can be confirmed and deleted.
        return const ScanDeleteResult(
          deleted: false,
          errorCode: 'SYNC_UNRESOLVED',
        );
      }
    }

    if (cloudId != null) {
      if (!_isCurrent(session)) {
        return const ScanDeleteResult(deleted: false, sessionChanged: true);
      }
      try {
        await _api.deleteScan(session.token, cloudId);
      } on ApiException catch (error) {
        await _auth.handleUserSessionApiFailure(session.epoch, error);
        if (!_isCurrent(session)) {
          return const ScanDeleteResult(deleted: false, sessionChanged: true);
        }
        if (error.statusCode == 404 || error.code == 'SCAN_NOT_FOUND') {
          // Already deleted remotely; continue with local cleanup.
        } else {
          return ScanDeleteResult(
            deleted: false,
            errorCode: _normalizedSyncError(error),
          );
        }
      } catch (_) {
        if (!_isCurrent(session)) {
          return const ScanDeleteResult(deleted: false, sessionChanged: true);
        }
        return const ScanDeleteResult(deleted: false, errorCode: 'UNKNOWN');
      }
    }

    if (!_isCurrent(session)) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }
    final removed = await _db.deleteScanForUser(
      id: scanId,
      syncUserId: session.userId,
    );
    if (!_isCurrent(session)) {
      return const ScanDeleteResult(deleted: false, sessionChanged: true);
    }
    return ScanDeleteResult(deleted: removed > 0);
  }

  void dispose() {
    if (_ownsApi) _api.close();
  }
}
