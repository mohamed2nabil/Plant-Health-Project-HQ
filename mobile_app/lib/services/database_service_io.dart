import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/scan_record.dart';

class DatabaseService {
  DatabaseService._internal();

  factory DatabaseService() => _instance;

  static final DatabaseService _instance = DatabaseService._internal();

  static const String _databaseName = 'scan_history.db';
  static const int _databaseVersion = 5;
  static const String _tableName = 'scans';

  Database? _database;

  Future<Database> get database async {
    final existingDatabase = _database;
    if (existingDatabase != null) {
      return existingDatabase;
    }

    final databasePath = await getDatabasesPath();
    final path = p.join(databasePath, _databaseName);

    final database = await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            image_path TEXT,
            image_bytes TEXT,
            disease_name TEXT,
            disease_id TEXT,
            confidence REAL,
            timestamp TEXT,
            crop_name TEXT,
            client_scan_id TEXT,
            cloud_id INTEGER,
            sync_status TEXT NOT NULL DEFAULT 'local_only',
            sync_attempts INTEGER NOT NULL DEFAULT 0,
            last_sync_error TEXT,
            sync_user_id INTEGER,
            diagnosis_result TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE $_tableName ADD COLUMN crop_name TEXT');
        }
        if (oldVersion < 3) {
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN image_bytes TEXT',
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN disease_id TEXT',
          );
        }
        if (oldVersion < 5) {
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN client_scan_id TEXT',
          );
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN cloud_id INTEGER',
          );
          await db.execute(
            "ALTER TABLE $_tableName ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'local_only'",
          );
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN sync_attempts INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN last_sync_error TEXT',
          );
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN sync_user_id INTEGER',
          );
          await db.execute(
            'ALTER TABLE $_tableName ADD COLUMN diagnosis_result TEXT',
          );
        }
      },
    );

    _database = database;
    return database;
  }

  Future<int> insertScan(ScanRecord scan) async {
    final db = await database;
    return db.insert(
      _tableName,
      scan.toMap()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<ScanRecord>> getAllScans() async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      orderBy: 'timestamp DESC, id DESC',
    );
    return rows.map(ScanRecord.fromMap).toList(growable: false);
  }

  Future<List<ScanRecord>> getScansForScope({int? syncUserId}) async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      where: syncUserId == null ? 'sync_user_id IS NULL' : 'sync_user_id = ?',
      whereArgs: syncUserId == null ? null : [syncUserId],
      orderBy: 'timestamp DESC, id DESC',
    );
    return rows.map(ScanRecord.fromMap).toList(growable: false);
  }

  Future<ScanRecord?> getScanById(int id) async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ScanRecord.fromMap(rows.first);
  }

  Future<ScanRecord?> findScanByClientId({
    required int syncUserId,
    required String clientScanId,
  }) async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      where: 'sync_user_id = ? AND client_scan_id = ?',
      whereArgs: [syncUserId, clientScanId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ScanRecord.fromMap(rows.first);
  }

  Future<ScanRecord?> findScanByCloudId({
    required int syncUserId,
    required int cloudId,
  }) async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      where: 'sync_user_id = ? AND cloud_id = ?',
      whereArgs: [syncUserId, cloudId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ScanRecord.fromMap(rows.first);
  }

  Future<List<ScanRecord>> getPendingScansForUser(int syncUserId) async {
    final db = await database;
    final rows = await db.query(
      _tableName,
      where: "sync_user_id = ? AND sync_status = 'pending'",
      whereArgs: [syncUserId],
      orderBy: 'timestamp ASC, id ASC',
    );
    return rows.map(ScanRecord.fromMap).toList(growable: false);
  }

  Future<int> updateScanSyncState({
    required int id,
    required int syncUserId,
    ScanSyncStatus? syncStatus,
    int? cloudId,
    int? syncAttempts,
    String? lastSyncError,
    bool clearLastSyncError = false,
  }) async {
    final db = await database;
    final values = <String, Object?>{};
    if (syncStatus != null) values['sync_status'] = syncStatus.value;
    if (cloudId != null) values['cloud_id'] = cloudId;
    if (syncAttempts != null) values['sync_attempts'] = syncAttempts;
    if (clearLastSyncError) {
      values['last_sync_error'] = null;
    } else if (lastSyncError != null) {
      values['last_sync_error'] = lastSyncError;
    }
    if (values.isEmpty) return 0;
    return db.update(
      _tableName,
      values,
      where: 'id = ? AND sync_user_id = ?',
      whereArgs: [id, syncUserId],
    );
  }

  Future<int> deleteScan(int id) async {
    final db = await database;
    return db.delete(_tableName, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteScanForUser({
    required int id,
    required int syncUserId,
  }) async {
    final db = await database;
    return db.delete(
      _tableName,
      where: 'id = ? AND sync_user_id = ?',
      whereArgs: [id, syncUserId],
    );
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
