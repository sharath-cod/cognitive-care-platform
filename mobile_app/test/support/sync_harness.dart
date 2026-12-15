import 'dart:convert';
import 'dart:math';

import 'package:cognitive_care/data/entity_rows.dart';
import 'package:cognitive_care/data/memory_sync_store.dart';
import 'package:cognitive_care/data/sync_api.dart';
import 'package:cognitive_care/data/sync_store.dart';

/// A phone's local storage plus the "save" and "delete" actions the app performs, so the SAME sync tests
/// can run against SQLite (on a device) and against memory (anywhere).
abstract class SyncHarness {
  SyncStore get store;
  Future<String> save(String entityType, Map<String, dynamic> data, {String? id});
  Future<void> delete(String entityType, String id);
  Future<Map<String, Object?>?> row(String table, String id);
  Future<void> close();
}

String newUuid([Random? rnd]) {
  final Random r = rnd ?? Random.secure();
  String h(int n) => List<String>.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${h(8)}-${h(4)}-4${h(3)}-${'89ab'[r.nextInt(4)]}${h(3)}-${h(12)}';
}

class MemoryHarness implements SyncHarness {
  MemoryHarness(this.now);
  final DateTime Function() now;
  final MemorySyncStore _store = MemorySyncStore();
  int _n = 0;

  @override
  MemorySyncStore get store => _store;

  void _enqueue(String type, String id, String op, Map<String, dynamic> data, String nowIso) {
    _store.queue.add(<String, Object?>{
      'client_op_id': 'op-${_n++}-${newUuid().substring(0, 8)}',
      'entity_type': type,
      'entity_id': id,
      'op': op,
      'data_json': jsonEncode(data),
      'client_modified_at': nowIso,
      'status': 'pending',
      'attempts': 0,
      'next_retry_at': null,
      'last_error': null,
      'created_at': nowIso,
    });
  }

  @override
  Future<String> save(String entityType, Map<String, dynamic> data, {String? id}) async {
    final String eid = id ?? newUuid();
    final String nowIso = now().toUtc().toIso8601String();
    await _store.upsertRow(kEntityTables[entityType]!, rowForEntity(entityType, eid, data, nowIso));
    _enqueue(entityType, eid, 'upsert', data, nowIso);
    return eid;
  }

  /// Queue a change that has no local table (for example language preferences).
  void queueOnly(String type, String id, Map<String, dynamic> data) =>
      _enqueue(type, id, 'upsert', data, now().toUtc().toIso8601String());

  @override
  Future<void> delete(String entityType, String id) async {
    await _store.deleteRow(kEntityTables[entityType]!, id);
    _enqueue(entityType, id, 'delete', <String, dynamic>{}, now().toUtc().toIso8601String());
  }

  @override
  Future<Map<String, Object?>?> row(String table, String id) async => _store.row(table, id);

  @override
  Future<void> close() async {}
}

/// Scripted fake server API for fast unit tests.
class FakeApi implements SyncApi {
  bool token = true;
  final List<Map<String, dynamic>> pushBodies = <Map<String, dynamic>>[];
  final List<String?> pullSinces = <String?>[];
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? onPush;
  Map<String, dynamic> pullResponse = <String, dynamic>{
    'reminders': <dynamic>[],
    'memory_records': <dynamic>[],
    'family_members': <dynamic>[],
    'language_preference': null,
    'truncated': false,
    'next_since': '2026-12-01T10:00:00+00:00',
  };

  @override
  bool get hasToken => token;

  @override
  Future<Map<String, dynamic>> push(Map<String, dynamic> body) async {
    pushBodies.add(body);
    if (onPush != null) return onPush!(body);
    return allWith('applied')(body);
  }

  @override
  Future<Map<String, dynamic>> pull({required String deviceUuid, String? since}) async {
    pullSinces.add(since);
    return pullResponse;
  }

  static Map<String, dynamic> Function(Map<String, dynamic>) allWith(String status) =>
      (Map<String, dynamic> body) => <String, dynamic>{
            'results': <dynamic>[
              for (final dynamic o in body['operations'] as List<dynamic>)
                <String, dynamic>{'client_op_id': (o as Map<String, dynamic>)['client_op_id'], 'status': status},
            ],
          };
}

const Map<String, dynamic> kReminder = <String, dynamic>{
  'kind': 'meal',
  'title': 'Lunch',
  'scheduled_at': '2030-01-01T13:00:00+05:30',
  'is_active': true,
};
