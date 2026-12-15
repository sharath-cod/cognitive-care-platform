import 'dart:convert';

/// Pure mapping from an entity's API shape to its local table row (used by Repository and tests).
const Map<String, List<String>> kEntityColumns = <String, List<String>>{
  'reminder': <String>['kind', 'title', 'notes', 'scheduled_at', 'recurrence_rule', 'is_active'],
  'memory_record': <String>['title', 'description', 'media_uri', 'occurred_on'],
  'family_member': <String>['name', 'relationship_label', 'description', 'photo_uri', 'face_consent_id'],
};

Map<String, Object?> rowForEntity(String type, String id, Map<String, dynamic> data, String nowIso) {
  final Map<String, Object?> row = <String, Object?>{
    'id': id,
    'updated_at': nowIso,
    'sync_state': 'local_only',
  };
  if (type == 'game_session') {
    final Map<String, dynamic>? result = data['result'] as Map<String, dynamic>?;
    row
      ..['game_code'] = data['game_code']
      ..['difficulty'] = data['difficulty']
      ..['started_at'] = data['started_at']
      ..['ended_at'] = result?['ended_at']
      ..['status'] = result == null ? 'in_progress' : (result['completed'] == false ? 'abandoned' : 'completed');
    if (result != null) {
      row
        ..['score'] = result['score']
        ..['accuracy'] = result['accuracy']
        ..['avg_response_ms'] = result['avg_response_ms']
        ..['error_count'] = result['error_count'] ?? 0
        ..['completed'] = result['completed'] == false ? 0 : 1
        ..['metrics_json'] = result['metrics'] == null ? null : jsonEncode(result['metrics']);
    }
    return row;
  }
  for (final String col in kEntityColumns[type]!) {
    if (data.containsKey(col)) {
      final dynamic v = data[col];
      row[col] = v is bool ? (v ? 1 : 0) : v;
    }
  }
  if (type == 'reminder') row.putIfAbsent('is_active', () => 1);
  return row;
}
