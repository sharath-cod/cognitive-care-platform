import 'package:sqflite/sqflite.dart';

import 'sync_store.dart';

/// Local SQLite database: the source of truth on the device. Every synced table has a
/// `sync_state` column so the UI can tell local-only data from server-confirmed data:
///   local_only  - saved on this device, not yet confirmed by the server
///   synced      - confirmed by the server
///   rejected    - the server refused it (the data stays on the device)
class LocalDb implements SyncStore {
  LocalDb._(this.db);
  final Database db;

  /// entity_type (API) -> table name
  static const Map<String, String> tables = kEntityTables;

  static const List<String> _schema = <String>[
    '''CREATE TABLE reminders(
         id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, notes TEXT,
         scheduled_at TEXT NOT NULL, recurrence_rule TEXT, is_active INTEGER NOT NULL DEFAULT 1,
         updated_at TEXT NOT NULL, deleted_at TEXT, sync_state TEXT NOT NULL DEFAULT 'local_only')''',
    '''CREATE TABLE memory_records(
         id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT, media_uri TEXT, occurred_on TEXT,
         updated_at TEXT NOT NULL, deleted_at TEXT, sync_state TEXT NOT NULL DEFAULT 'local_only')''',
    '''CREATE TABLE family_members(
         id TEXT PRIMARY KEY, name TEXT NOT NULL, relationship_label TEXT NOT NULL, description TEXT,
         photo_uri TEXT, face_consent_id TEXT,
         updated_at TEXT NOT NULL, deleted_at TEXT, sync_state TEXT NOT NULL DEFAULT 'local_only')''',
    '''CREATE TABLE game_sessions(
         id TEXT PRIMARY KEY, game_code TEXT NOT NULL, difficulty INTEGER NOT NULL,
         started_at TEXT NOT NULL, ended_at TEXT, status TEXT NOT NULL DEFAULT 'in_progress',
         score INTEGER, accuracy REAL, avg_response_ms REAL, error_count INTEGER, completed INTEGER,
         metrics_json TEXT, updated_at TEXT NOT NULL, sync_state TEXT NOT NULL DEFAULT 'local_only')''',
    '''CREATE TABLE sync_queue(
         client_op_id TEXT PRIMARY KEY, entity_type TEXT NOT NULL, entity_id TEXT NOT NULL,
         op TEXT NOT NULL, data_json TEXT NOT NULL, client_modified_at TEXT NOT NULL,
         status TEXT NOT NULL DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0,
         next_retry_at TEXT, last_error TEXT, created_at TEXT NOT NULL)''',
    'CREATE INDEX ix_queue_status ON sync_queue(status, next_retry_at)',
    'CREATE INDEX ix_queue_entity ON sync_queue(entity_type, entity_id, status)',
    'CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)',
  ];

  static Future<LocalDb> open(String path, {DatabaseFactory? factory}) async {
    final DatabaseFactory f = factory ?? databaseFactory;
    final Database db = await f.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (Database d, int version) async {
          for (final String sql in _schema) {
            await d.execute(sql);
          }
        },
      ),
    );
    return LocalDb._(db);
  }

  Future<void> close() => db.close();

  // ------------------------------------------------------------------ rows
  @override
  Future<void> upsertRow(String table, Map<String, Object?> row) =>
      db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<Map<String, Object?>?> getRow(String table, String id) async {
    final List<Map<String, Object?>> r = await db.query(table, where: 'id = ?', whereArgs: <Object?>[id]);
    return r.isEmpty ? null : r.first;
  }

  Future<List<Map<String, Object?>>> listRows(String table,
      {String? where, List<Object?>? args, String? orderBy, int? limit}) {
    return db.query(table, where: where, whereArgs: args, orderBy: orderBy, limit: limit);
  }

  @override
  Future<void> deleteRow(String table, String id) =>
      db.delete(table, where: 'id = ?', whereArgs: <Object?>[id]);

  @override
  Future<void> setRowSyncState(String table, String id, String state) =>
      db.update(table, <String, Object?>{'sync_state': state}, where: 'id = ?', whereArgs: <Object?>[id]);

  // ----------------------------------------------------------------- queue
  @override
  Future<List<Map<String, Object?>>> dueOps(DateTime nowUtc, {int limit = 100}) {
    return db.query(
      'sync_queue',
      where: "status = 'pending' AND (next_retry_at IS NULL OR next_retry_at <= ?)",
      whereArgs: <Object?>[nowUtc.toUtc().toIso8601String()],
      orderBy: 'rowid',
      limit: limit,
    );
  }

  @override
  Future<int> countOps(String status) async {
    final List<Map<String, Object?>> r =
        await db.rawQuery('SELECT COUNT(*) AS c FROM sync_queue WHERE status = ?', <Object?>[status]);
    return (r.first['c'] as int?) ?? 0;
  }

  @override
  Future<int> pendingForEntity(String entityType, String entityId) async {
    final List<Map<String, Object?>> r = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM sync_queue WHERE entity_type = ? AND entity_id = ? AND status = 'pending'",
      <Object?>[entityType, entityId],
    );
    return (r.first['c'] as int?) ?? 0;
  }

  @override
  Future<Map<String, Object?>?> getOp(String id) async {
    final List<Map<String, Object?>> r =
        await db.query('sync_queue', where: 'client_op_id = ?', whereArgs: <Object?>[id]);
    return r.isEmpty ? null : r.first;
  }

  @override
  Future<void> updateOp(String id, Map<String, Object?> values) =>
      db.update('sync_queue', values, where: 'client_op_id = ?', whereArgs: <Object?>[id]);

  @override
  Future<void> deleteOp(String id) =>
      db.delete('sync_queue', where: 'client_op_id = ?', whereArgs: <Object?>[id]);

  /// Exponential backoff after a network/server failure: 5s, 10s, 20s ... capped at 15 min.
  /// The operation (and its client_op_id) is kept, so a retry is idempotent on the server.
  @override
  Future<void> bumpAttempts(Iterable<String> ids, DateTime nowUtc, {String error = 'network'}) async {
    for (final String id in ids) {
      final Map<String, Object?>? op = await getOp(id);
      if (op == null) continue;
      final int attempts = (op['attempts'] as int?) ?? 0;
      final int seconds = backoffSeconds(attempts);
      await updateOp(id, <String, Object?>{
        'attempts': attempts + 1,
        'next_retry_at': nowUtc.toUtc().add(Duration(seconds: seconds)).toIso8601String(),
        'last_error': error,
      });
    }
  }

  // ------------------------------------------------------------------ meta
  @override
  Future<String?> getMeta(String key) async {
    final List<Map<String, Object?>> r = await db.query('meta', where: 'key = ?', whereArgs: <Object?>[key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  @override
  Future<void> setMeta(String key, String value) => db.insert(
      'meta', <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
