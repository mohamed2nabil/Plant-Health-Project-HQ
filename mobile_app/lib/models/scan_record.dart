import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

enum ScanSyncStatus {
  localOnly('local_only'),
  pending('pending'),
  synced('synced'),
  failed('failed');

  const ScanSyncStatus(this.value);

  final String value;

  static ScanSyncStatus fromValue(Object? raw) {
    switch (raw) {
      case 'pending':
        return ScanSyncStatus.pending;
      case 'synced':
        return ScanSyncStatus.synced;
      case 'failed':
        return ScanSyncStatus.failed;
      case 'local_only':
      default:
        return ScanSyncStatus.localOnly;
    }
  }
}

class ScanRecord {
  const ScanRecord({
    this.id,
    required this.imagePath,
    this.imageBytesBase64,
    required this.diseaseName,
    this.diseaseId,
    required this.confidence,
    required this.timestamp,
    required this.cropName,
    this.clientScanId,
    this.cloudId,
    this.syncStatus = ScanSyncStatus.localOnly,
    this.syncAttempts = 0,
    this.lastSyncError,
    this.syncUserId,
    this.diagnosisResult,
  });

  final int? id;
  final String imagePath;
  final String? imageBytesBase64;
  final String diseaseName;
  final String? diseaseId;
  final double confidence;
  final DateTime timestamp;
  final String cropName;
  final String? clientScanId;
  final int? cloudId;
  final ScanSyncStatus syncStatus;
  final int syncAttempts;
  final String? lastSyncError;
  final int? syncUserId;
  final Map<String, dynamic>? diagnosisResult;

  static String generateClientScanId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'image_path': imagePath,
      'image_bytes': imageBytesBase64,
      'disease_name': diseaseName,
      'disease_id': diseaseId,
      'confidence': confidence,
      'timestamp': timestamp.toIso8601String(),
      'crop_name': cropName,
      'client_scan_id': clientScanId,
      'cloud_id': cloudId,
      'sync_status': syncStatus.value,
      'sync_attempts': syncAttempts,
      'last_sync_error': lastSyncError,
      'sync_user_id': syncUserId,
      'diagnosis_result': diagnosisResult == null
          ? null
          : jsonEncode(diagnosisResult),
    };
  }

  factory ScanRecord.fromMap(Map<String, Object?> map) {
    return ScanRecord(
      id: (map['id'] as num?)?.toInt(),
      imagePath: map['image_path'] as String? ?? '',
      imageBytesBase64: map['image_bytes'] as String?,
      diseaseName: map['disease_name'] as String? ?? 'Unknown',
      diseaseId: map['disease_id'] as String?,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0,
      timestamp:
          DateTime.tryParse(map['timestamp'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      cropName:
          map['crop_name'] as String? ??
          _cropFromDiseaseLabel(map['disease_name'] as String? ?? ''),
      clientScanId: map['client_scan_id'] as String?,
      cloudId: (map['cloud_id'] as num?)?.toInt(),
      syncStatus: ScanSyncStatus.fromValue(map['sync_status']),
      syncAttempts: (map['sync_attempts'] as num?)?.toInt() ?? 0,
      lastSyncError: map['last_sync_error'] as String?,
      syncUserId: (map['sync_user_id'] as num?)?.toInt(),
      diagnosisResult: _decodeDiagnosisResult(map['diagnosis_result']),
    );
  }

  ScanRecord copyWith({
    int? id,
    String? imagePath,
    String? imageBytesBase64,
    String? diseaseName,
    String? diseaseId,
    double? confidence,
    DateTime? timestamp,
    String? cropName,
    String? clientScanId,
    int? cloudId,
    ScanSyncStatus? syncStatus,
    int? syncAttempts,
    String? lastSyncError,
    bool clearLastSyncError = false,
    int? syncUserId,
    Map<String, dynamic>? diagnosisResult,
  }) {
    return ScanRecord(
      id: id ?? this.id,
      imagePath: imagePath ?? this.imagePath,
      imageBytesBase64: imageBytesBase64 ?? this.imageBytesBase64,
      diseaseName: diseaseName ?? this.diseaseName,
      diseaseId: diseaseId ?? this.diseaseId,
      confidence: confidence ?? this.confidence,
      timestamp: timestamp ?? this.timestamp,
      cropName: cropName ?? this.cropName,
      clientScanId: clientScanId ?? this.clientScanId,
      cloudId: cloudId ?? this.cloudId,
      syncStatus: syncStatus ?? this.syncStatus,
      syncAttempts: syncAttempts ?? this.syncAttempts,
      lastSyncError: clearLastSyncError
          ? null
          : (lastSyncError ?? this.lastSyncError),
      syncUserId: syncUserId ?? this.syncUserId,
      diagnosisResult: diagnosisResult ?? this.diagnosisResult,
    );
  }

  Uint8List? get imageBytes {
    final encoded = imageBytesBase64;
    if (encoded == null || encoded.isEmpty) {
      return null;
    }

    try {
      return base64Decode(encoded);
    } on FormatException {
      return null;
    }
  }

  String get confidencePercent => '${(confidence * 100).toStringAsFixed(1)}%';

  static Map<String, dynamic>? _decodeDiagnosisResult(Object? raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static String _cropFromDiseaseLabel(String label) {
    if (label.contains('___')) {
      return label.split('___').first.replaceAll('_', ' ');
    }

    final firstWord = label.trim().split(RegExp(r'\s+')).firstOrNull;
    return firstWord == null || firstWord.isEmpty ? 'Unknown' : firstWord;
  }
}
