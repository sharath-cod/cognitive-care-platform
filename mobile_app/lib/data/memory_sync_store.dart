import 'sync_store.dart';

/// In-memory SyncStore for tests and tools. Mirrors the SQL behaviour of LocalDb
/// (queue order, due rule, backoff) so the real SyncService can run without SQLite.
class MemorySyncStore implements SyncStore {
  final Map<String, Map<String, Map<String, Object?>>> tables = <String, Map<String, Map<String, Object?>>>{};
  final List<Map<String, Object?>> queue = <Map<String, Object?>>[];
  final Map<String, String> meta = <String, String>{};

  Map<String, Map<String, Object?>> table(String name) => tables.putIfAbsent(name, () => <String, Map<String, Object?>>{});

  @override
  Future<List<Map<String, Object?>>> dueOps(DateTime nowUtc, {int limit = 100}) async {
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    for (final Map<String, Object?> op in queue) {
      if (op['status'] != 'pending') continue;
      final String? next = op['next_retry_at'] as String?;
      if (next != null && DateTime.parse(next).isAfter(nowUtc.toUtc())) continue;
      out.add(Map<String, Object?>.of(op));
      if (out.length >= limit) break;
    }
    return out;
  }

  Map<String, Object?>? _find(String id) {
    for (final Map<String, Object?> op in queue) {
      if (op['client_op_id'] == id) return op;
    }
    return null;
  }

  @override
  Future<int> countOps(String status) async => queue.where((Map<String, Object?> o) => o['status'] == status).length;

  @override
  Future<int> pendingForEntity(String entityType, String entityId) async => queue
      .where((Map<String, Object?> o) => o['entity_type'] == entityType && o['entity_id'] == entityId && o['status'] == 'pending')
      .length;

  @override
  Future<Map<String, Object?>?> getOp(String id) async => _find(id) == null ? null : Map<String, Object?>.of(_find(id)!);

  @override
  Future<void> updateOp(String id, Map<String, Object?> values) async => _find(id)?.addAll(values);

  @override
  Future<void> deleteOp(String id) async => queue.removeWhere((Map<String, Object?> o) => o['client_op_id'] == id);

  @override
  Future<void> bumpAttempts(Iterable<String> ids, DateTime nowUtc, {String error = 'network'}) async {
    for (final String id in ids) {
      final Map<String, Object?>? op = _find(id);
      if (op == null) continue;
      final int attempts = (op['attempts'] as int?) ?? 0;
      op['attempts'] = attempts + 1;
      op['next_retry_at'] = nowUtc.toUtc().add(Duration(seconds: backoffSeconds(attempts))).toIso8601String();
      op['last_error'] = error;
    }
  }

  @override
  Future<void> upsertRow(String t, Map<String, Object?> row) async => table(t)[row['id']! as String] = Map<String, Object?>.of(row);

  @override
  Future<void> deleteRow(String t, String id) async => table(t).remove(id);

  @override
  Future<void> setRowSyncState(String t, String id, String state) async => table(t)[id]?['sync_state'] = state;

  @override
  Future<String?> getMeta(String key) async => meta[key];

  @override
  Future<void> setMeta(String key, String value) async => meta[key] = value;

  Map<String, Object?>? row(String t, String id) => table(t)[id];
}
