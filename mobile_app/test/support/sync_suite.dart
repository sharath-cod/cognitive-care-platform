import 'package:cognitive_care/data/sync_api.dart';
import 'package:cognitive_care/data/sync_service.dart';
import 'package:cognitive_care/data/sync_status.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_harness.dart';

/// The real SyncService, tested against any storage. Run it with SQLite on a device and with memory anywhere.
void runSyncSuite(String label, Future<SyncHarness> Function(DateTime Function() now) make) {
  group('SyncService [$label]', () {
    late SyncHarness h;
    late FakeApi api;
    late SyncStatus status;
    late SyncService sync;
    late DateTime clock;

    setUp(() async {
      clock = DateTime.utc(2026, 12, 1, 10);
      h = await make(() => clock);
      api = FakeApi();
      status = SyncStatus();
      sync = SyncService(local: h.store, api: api, status: status, now: () => clock);
    });

    tearDown(() => h.close());

  group('offline behaviour', () {
    test('network failure keeps all local data and schedules a retry', () async {
      final String id = await h.save('reminder', kReminder);
      api.onPush = (_) async => throw NetworkException('down');

      await sync.syncNow();

      expect(await h.row('reminders', id), isNotNull);
      final Map<String, Object?> op = (await h.store.dueOps(clock.add(const Duration(days: 1)))).first;
      expect(op['attempts'], 1);
      expect(op['status'], 'pending');
      expect(DateTime.parse(op['next_retry_at']! as String).isAfter(clock), isTrue);
      expect(status.state, SyncState.offline);
      expect(status.pending, 1);
      expect(api.pullSinces, isEmpty);
    });

    test('operations are not retried before the backoff time, then retried with the SAME id', () async {
      await h.save('reminder', kReminder);
      api.onPush = (_) async => throw NetworkException('down');
      await sync.syncNow();
      expect(api.pushBodies.length, 1);
      final String firstId = (api.pushBodies.first['operations'] as List<dynamic>).first['client_op_id'] as String;

      await sync.syncNow(); // same clock: not due yet
      expect(api.pushBodies.length, 1);

      clock = clock.add(const Duration(seconds: 6));
      api.onPush = null; // connection is back
      await sync.syncNow();
      expect(api.pushBodies.length, 2);
      expect((api.pushBodies.last['operations'] as List<dynamic>).first['client_op_id'], firstId);
    });

    test('after reconnect the row becomes server-confirmed and the queue is empty', () async {
      final String id = await h.save('reminder', kReminder);
      api.onPush = (_) async => throw NetworkException('down');
      await sync.syncNow();
      clock = clock.add(const Duration(minutes: 1));
      api.onPush = null;
      await sync.syncNow();

      expect((await h.row('reminders', id))!['sync_state'], 'synced');
      expect(await h.store.countOps('pending'), 0);
      expect(status.state, SyncState.idle);
      expect(status.pending, 0);
      expect(status.lastSyncAt, isNotNull);
    });

    test('backoff grows and is capped at 15 minutes', () async {
      await h.save('reminder', kReminder);
      api.onPush = (_) async => throw NetworkException('down');
      DateTime? last;
      for (int i = 0; i < 14; i++) {
        clock = clock.add(const Duration(minutes: 20));
        await sync.syncNow();
        final Map<String, Object?> op = (await h.store.dueOps(clock.add(const Duration(days: 1)))).first;
        last = DateTime.parse(op['next_retry_at']! as String);
      }
      expect(last!.difference(clock).inSeconds, 900);
    });

    test('signed-out device (no token) keeps data and asks to sign in', () async {
      final String id = await h.save('reminder', kReminder);
      api.token = false;
      await sync.syncNow();
      expect(status.state, SyncState.needsSignIn);
      expect(api.pushBodies, isEmpty);
      expect(await h.row('reminders', id), isNotNull);
      expect(status.pending, 1);
    });

    test('401 from the server keeps data and does not burn retries', () async {
      await h.save('reminder', kReminder);
      api.onPush = (_) async => throw ApiException(401, 'invalid_token', 'Invalid or expired token');
      await sync.syncNow();
      expect(status.state, SyncState.needsSignIn);
      final Map<String, Object?> op = (await h.store.dueOps(clock)).first;
      expect(op['attempts'], 0);
    });

    test('server errors (5xx) are retried later', () async {
      await h.save('reminder', kReminder);
      api.onPush = (_) async => throw ApiException(503, 'http_503', 'unavailable');
      await sync.syncNow();
      expect(status.state, SyncState.error);
      expect((await h.store.dueOps(clock)), isEmpty);
      expect(await h.store.countOps('pending'), 1);
    });
  });

  group('server results', () {
    test('duplicate is treated as success', () async {
      final String id = await h.save('reminder', kReminder);
      api.onPush = (Map<String, dynamic> b) async => FakeApi.allWith('duplicate')(b);
      await sync.syncNow();
      expect((await h.row('reminders', id))!['sync_state'], 'synced');
      expect(await h.store.countOps('pending'), 0);
    });

    test('conflict: the newer server copy replaces the local one and is reported', () async {
      final String id = await h.save('reminder', kReminder);
      api.onPush = (Map<String, dynamic> body) async => <String, dynamic>{
            'results': <dynamic>[
              <String, dynamic>{
                'client_op_id': (body['operations'] as List<dynamic>).first['client_op_id'],
                'status': 'conflict',
                'server_state': <String, dynamic>{
                  'id': id,
                  'kind': 'meal',
                  'title': 'Early lunch',
                  'notes': null,
                  'scheduled_at': '2030-01-01T12:00:00+05:30',
                  'recurrence_rule': null,
                  'is_active': true,
                  'updated_at': '2026-12-01T10:30:00+00:00',
                  'deleted_at': null,
                },
              },
            ],
          };
      await sync.syncNow();
      final Map<String, Object?> row = (await h.row('reminders', id))!;
      expect(row['title'], 'Early lunch');
      expect(row['sync_state'], 'synced');
      expect(status.conflicts, 1);
      expect(await h.store.countOps('pending'), 0);
    });

    test('rejected: data stays on the phone, is flagged, and is not retried', () async {
      final String id = await h.save('reminder', kReminder);
      api.onPush = (Map<String, dynamic> body) async => <String, dynamic>{
            'results': <dynamic>[
              <String, dynamic>{
                'client_op_id': (body['operations'] as List<dynamic>).first['client_op_id'],
                'status': 'rejected',
                'error': <String, dynamic>{'code': 'validation_error'},
              },
            ],
          };
      await sync.syncNow();
      expect((await h.row('reminders', id))!['sync_state'], 'rejected');
      expect(status.rejected, 1);
      expect(await h.store.countOps('pending'), 0);
      api.pushBodies.clear();
      await sync.syncNow();
      expect(api.pushBodies, isEmpty);
    });

    test('a result missing from the response is retried later', () async {
      await h.save('reminder', kReminder);
      api.onPush = (_) async => <String, dynamic>{'results': <dynamic>[]};
      await sync.syncNow();
      expect(await h.store.countOps('pending'), 1);
      expect((await h.store.dueOps(clock)), isEmpty);
    });
  });

  group('pull', () {
    Map<String, dynamic> remoteReminder(String id, {String title = 'From server', String? deletedAt}) =>
        <String, dynamic>{
          'id': id,
          'kind': 'medicine',
          'title': title,
          'notes': null,
          'scheduled_at': '2030-01-01T08:00:00+05:30',
          'recurrence_rule': 'FREQ=DAILY',
          'is_active': true,
          'updated_at': '2026-12-01T09:00:00+00:00',
          'deleted_at': deletedAt,
        };

    test('server rows are stored as server-confirmed and the cursor is reused', () async {
      api.pullResponse['reminders'] = <dynamic>[remoteReminder('r1')];
      await sync.syncNow();
      final Map<String, Object?> row = (await h.row('reminders', 'r1'))!;
      expect(row['title'], 'From server');
      expect(row['sync_state'], 'synced');
      expect(row['is_active'], 1);
      expect(api.pullSinces.first, isNull);

      await sync.syncNow();
      expect(api.pullSinces.last, '2026-12-01T10:00:00+00:00');
    });

    test('a server tombstone removes the local row', () async {
      api.pullResponse['reminders'] = <dynamic>[remoteReminder('r1')];
      await sync.syncNow();
      api.pullResponse['reminders'] = <dynamic>[remoteReminder('r1', deletedAt: '2026-12-01T10:05:00+00:00')];
      await sync.syncNow();
      expect(await h.row('reminders', 'r1'), isNull);
    });

    test('a waiting local change is never overwritten or deleted by a pull', () async {
      final String id = await h.save('reminder', <String, dynamic>{...kReminder, 'title': 'My edit'});
      api.onPush = (_) async => <String, dynamic>{'results': <dynamic>[]}; // server has not seen it yet
      api.pullResponse['reminders'] = <dynamic>[remoteReminder(id, title: 'Server version')];
      await sync.syncNow();
      expect((await h.row('reminders', id))!['title'], 'My edit');

      api.pullResponse['reminders'] = <dynamic>[remoteReminder(id, deletedAt: '2026-12-01T10:05:00+00:00')];
      await sync.syncNow();
      expect(await h.row('reminders', id), isNotNull);
    });

    test('a truncated pull is repeated until complete', () async {
      api.pullResponse['truncated'] = true;
      int calls = 0;
      final SyncApi counting = _CountingApi(api, () => calls++);
      final SyncService s2 = SyncService(local: h.store, api: counting, status: status, now: () => clock);
      await s2.syncNow();
      expect(calls, 5); // capped at 5 rounds per sync
    });
  });
  });
}

class _CountingApi implements SyncApi {
  _CountingApi(this.inner, this.onPull);
  final FakeApi inner;
  final void Function() onPull;
  @override
  bool get hasToken => inner.hasToken;
  @override
  Future<Map<String, dynamic>> push(Map<String, dynamic> body) => inner.push(body);
  @override
  Future<Map<String, dynamic>> pull({required String deviceUuid, String? since}) {
    onPull();
    return inner.pull(deviceUuid: deviceUuid, since: since);
  }
}
