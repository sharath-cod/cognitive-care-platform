import 'dart:convert';

import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:uuid/uuid.dart';

import '../games/engine/game_types.dart';
import 'entity_rows.dart';
import 'local_db.dart';

/// All writes go to the local database FIRST and into the sync queue in the SAME
/// transaction, so the app works fully offline and nothing is lost if the network drops.
class Repository {
  Repository(this.local, {DateTime Function()? now, Uuid? uuid, this.onChanged})
      : _now = now ?? DateTime.now,
        _uuid = uuid ?? const Uuid();

  final LocalDb local;
  final DateTime Function() _now;
  final Uuid _uuid;

  /// Called after every local write (UI uses it to refresh the pending counter).
  final void Function()? onChanged;

  Future<void> _enqueue(dynamic txn, String type, String id, String op, Map<String, dynamic> data, String nowIso) {
    return txn.insert('sync_queue', <String, Object?>{
      'client_op_id': _uuid.v4(),
      'entity_type': type,
      'entity_id': id,
      'op': op,
      'data_json': jsonEncode(data),
      'client_modified_at': nowIso,
      'status': 'pending',
      'attempts': 0,
      'created_at': nowIso,
    });
  }

  /// Create or update. Returns the entity id.
  Future<String> saveEntity(String entityType, Map<String, dynamic> data, {String? id}) async {
    final String table = LocalDb.tables[entityType]!;
    final String eid = id ?? _uuid.v4();
    final String nowIso = _now().toUtc().toIso8601String();
    final Map<String, Object?> row = rowForEntity(entityType, eid, data, nowIso);
    await local.db.transaction((txn) async {
      await txn.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
      await _enqueue(txn, entityType, eid, 'upsert', data, nowIso);
    });
    onChanged?.call();
    return eid;
  }

  /// Removes the row locally and queues a delete for the server.
  Future<void> deleteEntity(String entityType, String id) async {
    final String table = LocalDb.tables[entityType]!;
    final String nowIso = _now().toUtc().toIso8601String();
    await local.db.transaction((txn) async {
      await txn.delete(table, where: 'id = ?', whereArgs: <Object?>[id]);
      await _enqueue(txn, entityType, id, 'delete', <String, dynamic>{}, nowIso);
    });
    onChanged?.call();
  }

  Future<List<Map<String, Object?>>> todaysReminders(DateTime now) async {
    final List<Map<String, Object?>> rows = await local.listRows('reminders',
        where: 'deleted_at IS NULL AND is_active = 1', orderBy: 'scheduled_at');
    return rows.where((Map<String, Object?> r) {
      final DateTime t = DateTime.parse(r['scheduled_at']! as String).toLocal();
      return t.year == now.year && t.month == now.month && t.day == now.day;
    }).toList();
  }

  Future<List<Map<String, Object?>>> rows(String entityType, {String? orderBy}) =>
      local.listRows(LocalDb.tables[entityType]!, where: _hasDeletedAt(entityType) ? 'deleted_at IS NULL' : null, orderBy: orderBy);

  bool _hasDeletedAt(String type) => type != 'game_session';

  /// Language/display preferences live in SharedPreferences; only the sync operation is queued here.
  /// The server stores one preference row per patient, so the entity id is the patient id.
  /// Speech languages are always sent as null: none has been tested yet (the server would refuse them).
  Future<void> queueLanguagePreference(String patientId, {required String language, required double fontScale, required bool highContrast}) async {
    final String nowIso = _now().toUtc().toIso8601String();
    await local.db.transaction((txn) async {
      await _enqueue(txn, 'language_preference', patientId, 'upsert', <String, dynamic>{
        'interface_language': language,
        'speech_recognition_language': null,
        'tts_language': null,
        'font_scale': fontScale,
        'high_contrast': highContrast,
      }, nowIso);
    });
    onChanged?.call();
  }

  /// Finished sessions (newest first). Unfinished sessions have no score and are skipped.
  Future<List<Map<String, Object?>>> gameSessions({String? gameCode, int limit = 50}) =>
      local.listRows('game_sessions',
          where: gameCode == null ? 'score IS NOT NULL' : 'score IS NOT NULL AND game_code = ?',
          args: gameCode == null ? null : <Object?>[gameCode],
          orderBy: 'started_at DESC',
          limit: limit);

  Future<String> saveGameSession({
    required String gameCode,
    required int difficulty,
    required DateTime startedAt,
    required GameResultData result,
    DateTime? endedAt,
  }) =>
      saveEntity('game_session', <String, dynamic>{
        'game_code': gameCode,
        'difficulty': difficulty,
        'started_at': startedAt.toUtc().toIso8601String(),
        'result': result.toJson(endedAt ?? _now()),
      });
}
