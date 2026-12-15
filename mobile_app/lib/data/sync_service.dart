import 'dart:convert';
import 'dart:math';

import '../core/config.dart';
import 'sync_api.dart';
import 'sync_status.dart';
import 'sync_store.dart';

/// Pushes queued changes and pulls server changes.
/// Rules (see docs/SYNC.md):
///  - local data is NEVER deleted because a sync failed;
///  - failed operations are retried with the SAME client_op_id (server dedupes);
///  - server tombstones only remove a local row when no local change is waiting for that row.
class SyncService {
  SyncService({
    required this.local,
    required this.api,
    required this.status,
    DateTime Function()? now,
    this.platform = 'android',
  }) : _now = now ?? DateTime.now;

  final SyncStore local;
  final SyncApi api;
  final SyncStatus status;
  final DateTime Function() _now;
  final String platform;

  bool _running = false;

  Future<String> _deviceUuid() async {
    String? id = await local.getMeta('device_uuid');
    if (id == null) {
      final Random rnd = Random.secure();
      id = List<String>.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await local.setMeta('device_uuid', id);
    }
    return id;
  }

  Future<void> refreshCounts({bool dataChanged = false}) async {
    status.update(
      pending: await local.countOps('pending'),
      conflicts: await local.countOps('conflict'),
      rejected: await local.countOps('rejected'),
      dataChanged: dataChanged,
    );
  }

  Map<String, Object?> _opToJson(Map<String, Object?> op) => <String, Object?>{
        'client_op_id': op['client_op_id'],
        'entity_type': op['entity_type'],
        'op': op['op'],
        'entity_id': op['entity_id'],
        'client_modified_at': op['client_modified_at'],
        'data': jsonDecode(op['data_json']! as String),
      };

  Future<void> syncNow() async {
    if (_running) return;
    _running = true;
    List<String> attempted = <String>[];
    try {
      if (!api.hasToken) {
        await refreshCounts();
        status.update(
            state: SyncState.needsSignIn,
            message: 'Sign in with your PIN while online to sync.');
        return;
      }
      status.update(state: SyncState.syncing, clearMessage: true);
      final String device = await _deviceUuid();

      for (int i = 0; i < 10; i++) {
        final List<Map<String, Object?>> ops = await local.dueOps(_now().toUtc());
        if (ops.isEmpty) break;
        attempted = ops.map((Map<String, Object?> o) => o['client_op_id']! as String).toList();
        final Map<String, dynamic> res = await api.push(<String, dynamic>{
          'device_uuid': device,
          'platform': platform,
          'app_version': kAppVersion,
          'operations': ops.map(_opToJson).toList(),
        });
        await _applyPushResults(ops, res);
        attempted = <String>[];
      }

      await _pull(device);
      final DateTime now = _now();
      await local.setMeta('last_sync_at', now.toUtc().toIso8601String());
      await refreshCounts(dataChanged: true);
      status.update(state: SyncState.idle, lastSyncAt: now, clearMessage: true);
    } on NetworkException {
      await local.bumpAttempts(attempted, _now());
      await refreshCounts();
      status.update(state: SyncState.offline, message: 'Offline. Your changes are saved on this device.');
    } on ApiException catch (e) {
      if (e.status == 401) {
        await refreshCounts();
        status.update(state: SyncState.needsSignIn, message: 'Session expired. Sign in again while online.');
      } else {
        if (e.status >= 500) await local.bumpAttempts(attempted, _now(), error: 'server_${e.status}');
        await refreshCounts();
        status.update(state: SyncState.error, message: e.message);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _applyPushResults(List<Map<String, Object?>> ops, Map<String, dynamic> res) async {
    final Map<String, Map<String, dynamic>> byId = <String, Map<String, dynamic>>{
      for (final dynamic r in (res['results'] as List<dynamic>? ?? <dynamic>[]))
        (r as Map<String, dynamic>)['client_op_id'] as String: r,
    };
    final List<String> missing = <String>[];

    for (final Map<String, Object?> op in ops) {
      final String id = op['client_op_id']! as String;
      final String type = op['entity_type']! as String;
      final String entityId = op['entity_id']! as String;
      final String? table = kEntityTables[type];
      final Map<String, dynamic>? r = byId[id];
      if (r == null) {
        missing.add(id);
        continue;
      }
      switch (r['status'] as String?) {
        case 'applied':
        case 'duplicate':
          await local.deleteOp(id);
          if (table != null && await local.pendingForEntity(type, entityId) == 0) {
            await local.setRowSyncState(table, entityId, 'synced');
          }
          break;
        case 'conflict':
          await local.updateOp(id, <String, Object?>{
            'status': 'conflict',
            'last_error': 'The server had a newer version; the server copy was kept.',
          });
          final dynamic serverState = r['server_state'];
          if (serverState is Map<String, dynamic>) {
            await _applyRemote(type, serverState);
          }
          break;
        case 'rejected':
          final dynamic err = r['error'];
          await local.updateOp(id, <String, Object?>{
            'status': 'rejected',
            'last_error': err is Map ? '${err['code']}' : 'rejected',
          });
          if (table != null) await local.setRowSyncState(table, entityId, 'rejected');
          break;
        default:
          missing.add(id);
      }
    }
    if (missing.isNotEmpty) await local.bumpAttempts(missing, _now(), error: 'no_result');
  }

  Future<void> _pull(String device) async {
    for (int i = 0; i < 5; i++) {
      final String? since = await local.getMeta('pull_cursor');
      final Map<String, dynamic> res = await api.pull(deviceUuid: device, since: since);
      const Map<String, String> keys = <String, String>{
        'reminders': 'reminder',
        'memory_records': 'memory_record',
        'family_members': 'family_member',
      };
      for (final MapEntry<String, String> e in keys.entries) {
        for (final dynamic item in (res[e.key] as List<dynamic>? ?? <dynamic>[])) {
          await _applyRemote(e.value, item as Map<String, dynamic>);
        }
      }
      if (res['language_preference'] != null) {
        await local.setMeta('language_pref_json', jsonEncode(res['language_preference']));
      }
      if (res['caregiver_contacts'] != null) {
        await local.setMeta('caregiver_contacts_json', jsonEncode(res['caregiver_contacts']));
      }
      final String? next = res['next_since'] as String?;
      if (next != null) await local.setMeta('pull_cursor', next);
      if (res['truncated'] != true) break;
    }
  }

  Future<void> _applyRemote(String type, Map<String, dynamic> remote) async {
    final String? table = kEntityTables[type];
    if (table == null) return;
    final String id = remote['id'] as String;
    // A local change is waiting to be pushed: it wins until the server has seen it.
    if (await local.pendingForEntity(type, id) > 0) return;
    if (remote['deleted_at'] != null) {
      await local.deleteRow(table, id);
      return;
    }
    final Map<String, Object?> row = <String, Object?>{
      for (final MapEntry<String, dynamic> e in remote.entries)
        if (e.key != 'deleted_at') e.key: e.value is bool ? ((e.value as bool) ? 1 : 0) : e.value,
      'sync_state': 'synced',
    };
    await local.upsertRow(table, row);
  }
}
