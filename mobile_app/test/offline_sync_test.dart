import 'dart:convert';

import 'package:cognitive_care/data/local_db.dart';
import 'package:cognitive_care/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/sync_harness.dart';
import 'support/sync_suite.dart';

/// SQLite storage for the shared sync suite (needs a host with libsqlite3; see mobile_app/README.md).
class SqliteHarness implements SyncHarness {
  SqliteHarness(this.db, this.repo);
  final LocalDb db;
  final Repository repo;

  @override
  LocalDb get store => db;
  @override
  Future<String> save(String entityType, Map<String, dynamic> data, {String? id}) => repo.saveEntity(entityType, data, id: id);
  @override
  Future<void> delete(String entityType, String id) => repo.deleteEntity(entityType, id);
  @override
  Future<Map<String, Object?>?> row(String table, String id) => db.getRow(table, id);
  @override
  Future<void> close() => db.close();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  // The exact same tests that run against memory in memory_sync_test.dart.
  runSyncSuite('sqlite', (DateTime Function() now) async {
    final LocalDb db = await LocalDb.open(inMemoryDatabasePath);
    return SqliteHarness(db, Repository(db, now: now));
  });

  group('Repository (SQLite specifics)', () {
    late LocalDb local;
    late Repository repo;
    late DateTime clock;

    setUp(() async {
      clock = DateTime.utc(2026, 12, 1, 10);
      local = await LocalDb.open(inMemoryDatabasePath);
      repo = Repository(local, now: () => clock);
    });

    tearDown(() => local.close());

  group('local writes', () {
    test('saving writes the row and the queue entry together, marked local only', () async {
      final String id = await repo.saveEntity('reminder', kReminder);
      final Map<String, Object?> row = (await local.getRow('reminders', id))!;
      expect(row['sync_state'], 'local_only');
      expect(row['is_active'], 1);
      final List<Map<String, Object?>> ops = await local.dueOps(clock);
      expect(ops.length, 1);
      expect(ops.first['entity_id'], id);
      expect(ops.first['op'], 'upsert');
      expect(jsonDecode(ops.first['data_json']! as String)['title'], 'Lunch');
    });

    test('delete removes the row and queues a delete', () async {
      final String id = await repo.saveEntity('reminder', kReminder);
      await repo.deleteEntity('reminder', id);
      expect(await local.getRow('reminders', id), isNull);
      final List<Map<String, Object?>> ops = await local.dueOps(clock);
      expect(ops.map((Map<String, Object?> o) => o['op']), <String>['upsert', 'delete']);
    });

    test('a finished game session is stored flat and queued with its result', () async {
      final String id = await repo.saveEntity('game_session', <String, dynamic>{
        'game_code': 'memory_matching',
        'difficulty': 2,
        'started_at': '2026-12-01T09:50:00+00:00',
        'result': <String, dynamic>{
          'score': 70,
          'accuracy': 0.7,
          'avg_response_ms': 1200,
          'error_count': 1,
          'completed': true,
          'ended_at': '2026-12-01T09:55:00+00:00',
        },
      });
      final Map<String, Object?> row = (await local.getRow('game_sessions', id))!;
      expect(row['status'], 'completed');
      expect(row['score'], 70);
      expect(row['completed'], 1);
    });
  });
  });
}
