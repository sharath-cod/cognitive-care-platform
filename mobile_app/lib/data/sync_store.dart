/// What the sync engine needs from local storage. `LocalDb` (SQLite) implements it for the app and
/// `MemorySyncStore` implements it for tests and tools, so the real sync code can run without a phone.
abstract class SyncStore {
  Future<List<Map<String, Object?>>> dueOps(DateTime nowUtc, {int limit = 100});
  Future<int> countOps(String status);
  Future<int> pendingForEntity(String entityType, String entityId);
  Future<Map<String, Object?>?> getOp(String id);
  Future<void> updateOp(String id, Map<String, Object?> values);
  Future<void> deleteOp(String id);
  Future<void> bumpAttempts(Iterable<String> ids, DateTime nowUtc, {String error = 'network'});
  Future<void> upsertRow(String table, Map<String, Object?> row);
  Future<void> deleteRow(String table, String id);
  Future<void> setRowSyncState(String table, String id, String state);
  Future<String?> getMeta(String key);
  Future<void> setMeta(String key, String value);
}

/// entity_type (API) -> local table name
const Map<String, String> kEntityTables = <String, String>{
  'reminder': 'reminders',
  'memory_record': 'memory_records',
  'family_member': 'family_members',
  'game_session': 'game_sessions',
};

/// Retry delay after a failure: 5 s, 10 s, 20 s ... capped at 15 minutes.
int backoffSeconds(int attempts) => (5 * (1 << (attempts > 9 ? 9 : attempts))).clamp(5, 900).toInt();
