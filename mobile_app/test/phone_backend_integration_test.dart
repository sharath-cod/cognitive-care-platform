/// The phone's REAL sync code (SyncService + game engine) talking to the REAL backend over HTTP.
/// Needs a running backend:  API_URL=http://127.0.0.1:8765 flutter test test/phone_backend_integration_test.dart
/// (scripts/run_phone_integration.sh starts one). Skipped when API_URL is not set.
/// Phone storage is in memory here; the SQL storage (LocalDb) is covered by offline_sync_test.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cognitive_care/data/sync_api.dart';
import 'package:cognitive_care/data/sync_service.dart';
import 'package:cognitive_care/data/sync_status.dart';
import 'package:cognitive_care/games/engine/attention.dart';
import 'package:cognitive_care/games/engine/game_factory.dart';
import 'package:cognitive_care/games/engine/game_types.dart';
import 'package:cognitive_care/games/engine/memory_match.dart';
import 'package:cognitive_care/games/engine/quiz.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_harness.dart';

final String? kUrl = Platform.environment['API_URL'];

class Http {
  Http(this.base);
  final String base;
  final HttpClient _c = HttpClient();

  Future<(int, dynamic)> call(String method, String path, {String? token, Object? body}) async {
    try {
      final HttpClientRequest req = await _c.openUrl(method, Uri.parse(base + path));
      req.headers.contentType = ContentType.json;
      if (token != null) req.headers.set('Authorization', 'Bearer $token');
      if (body != null) req.write(jsonEncode(body));
      final HttpClientResponse res = await req.close();
      final String text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
    } on SocketException catch (e) {
      throw NetworkException(e.message);
    }
  }
}

class DartIoApi implements SyncApi {
  DartIoApi(this.http, this.token);
  final Http http;
  String? token;
  bool down = false;
  bool dropNextResponse = false;
  int pushes = 0;

  @override
  bool get hasToken => token != null;

  Never _fail(int status, dynamic body) {
    final dynamic err = (body is Map) ? body['error'] : null;
    throw ApiException(status, (err is Map ? err['code'] : null) as String? ?? 'http_$status', (err is Map ? err['message'] : null) as String? ?? 'failed');
  }

  @override
  Future<Map<String, dynamic>> push(Map<String, dynamic> body) async {
    if (down) throw NetworkException('simulated: no connection');
    pushes++;
    final (int s, dynamic j) = await http.call('POST', '/sync/push', token: token, body: body);
    if (dropNextResponse) {
      dropNextResponse = false;
      throw NetworkException('simulated: connection dropped before the answer arrived');
    }
    if (s >= 400) _fail(s, j);
    return j as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> pull({required String deviceUuid, String? since}) async {
    if (down) throw NetworkException('simulated: no connection');
    final String q = 'device_uuid=${Uri.encodeQueryComponent(deviceUuid)}${since == null ? '' : '&since=${Uri.encodeQueryComponent(since)}'}';
    final (int s, dynamic j) = await http.call('GET', '/sync/pull?$q', token: token);
    if (s >= 400) _fail(s, j);
    return j as Map<String, dynamic>;
  }
}

class Phone {
  Phone(this.http, this.cgToken, this.patientId, this.api, this.h, this.status, this.sync, this.setClock);
  final Http http;
  final String cgToken;
  final String patientId;
  final DartIoApi api;
  final MemoryHarness h;
  final SyncStatus status;
  final SyncService sync;
  final void Function(DateTime) setClock;

  Future<List<dynamic>> serverList(String path) async {
    final (int s, dynamic j) = await http.call('GET', '/patients/$patientId/$path', token: cgToken);
    expect(s, 200, reason: path);
    return j as List<dynamic>;
  }
}

Future<Phone> newPhone() async {
  final Http http = Http(kUrl!);
  final String email = 'phone-${newUuid()}@example.com';
  final (int s1, dynamic reg) = await http.call('POST', '/auth/caregivers/register',
      body: <String, Object?>{'email': email, 'password': 'integration-pw-1', 'display_name': 'Ravi', 'phone': '+91 98765 43210'});
  expect(s1, 201);
  final String cg = reg['access_token'] as String;
  final (int s2, dynamic pat) = await http.call('POST', '/patients',
      token: cg, body: <String, Object?>{'preferred_name': 'Asha', 'pin': '2468', 'caregiver_sharing_consent': true, 'policy_version': 'v1'});
  expect(s2, 201);
  final String pid = pat['id'] as String;
  final (int s3, dynamic login) = await http.call('POST', '/auth/patients/login', body: <String, Object?>{'patient_id': pid, 'pin': '2468'});
  expect(s3, 200);
  DateTime clock = DateTime.now().toUtc();
  final MemoryHarness h = MemoryHarness(() => clock);
  final DartIoApi api = DartIoApi(http, login['access_token'] as String);
  final SyncStatus status = SyncStatus();
  final SyncService sync = SyncService(local: h.store, api: api, status: status, now: () => clock);
  return Phone(http, cg, pid, api, h, status, sync, (DateTime t) => clock = t);
}

Map<String, dynamic> playForJson(String code, int difficulty) {
  final Random rnd = Random(difficulty);
  final CognitiveGame g = buildGame(code, difficulty: difficulty, random: rnd, now: () => DateTime.utc(2026, 12, 2, 9));
  if (g is QuizGame) {
    while (!g.isComplete) {
      g.answer(g.current.correctIndex, 1200);
    }
  } else if (g is MemoryMatchGame) {
    for (int i = 0; i < g.cards.length; i++) {
      if (!g.isMatched(i)) {
        g.flip(i, 900);
        g.flip(List<int>.generate(g.cards.length, (int k) => k).firstWhere((int k) => k != i && g.cards[k] == g.cards[i]), 800);
      }
    }
  } else if (g is AttentionGame) {
    for (int i = 0; i < g.stimuli.length; i++) {
      final bool star = g.stimuli[i] == AttentionGame.target;
      g.record(i, tapped: star, reactionMs: star ? 500 : null);
    }
  }
  return g.result().toJson(DateTime.now().toUtc());
}

Map<String, dynamic> sessionData(String code, int difficulty) => <String, dynamic>{
      'game_code': code,
      'difficulty': difficulty,
      'started_at': DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String(),
      'result': playForJson(code, difficulty),
    };

void main() {
  if (kUrl == null) {
    test('phone <-> backend integration is skipped (set API_URL to run it)', () {});
    return;
  }

  group('phone sync against the real backend', () {
    test('offline play, then reconnect: everything reaches the server exactly once', () async {
      final Phone p = await newPhone();
      p.api.down = true;
      for (final String code in <String>['number_sequence', 'word_association', 'orientation']) {
        await p.h.save('game_session', sessionData(code, 2));
      }
      await p.h.save('reminder', <String, dynamic>{'kind': 'medicine', 'title': 'Morning tablet', 'scheduled_at': '2030-01-01T02:30:00Z', 'recurrence_rule': 'FREQ=DAILY', 'is_active': true});
      await p.h.save('family_member', <String, dynamic>{'name': 'Ravi', 'relationship_label': 'Son'});
      await p.h.save('memory_record', <String, dynamic>{'title': 'Our wedding'});

      await p.sync.syncNow();
      expect(p.status.state, SyncState.offline);
      expect(p.status.pending, 6);
      expect(await p.serverList('game-sessions'), isEmpty);

      p.setClock(DateTime.now().toUtc().add(const Duration(seconds: 10))); // past the first backoff
      p.api.down = false;
      await p.sync.syncNow();
      expect(p.status.state, SyncState.idle);
      expect(p.status.pending, 0);
      expect((await p.serverList('game-sessions')).length, 3);
      expect(((await p.serverList('reminders')).first as Map)['title'], 'Morning tablet');
      expect((await p.serverList('family-members')).length, 1);
      expect(((await p.serverList('memories')).first as Map)['title'], 'Our wedding');
      final int pushes = p.api.pushes;
      await p.sync.syncNow();
      expect(p.api.pushes, pushes); // nothing left to send
    });

    test('a response lost on the way back is retried without creating duplicates', () async {
      final Phone p = await newPhone();
      p.api.dropNextResponse = true;
      await p.h.save('game_session', sessionData('number_sequence', 1));
      await p.h.save('game_session', sessionData('orientation', 1));
      await p.sync.syncNow(); // the server saved them, but the phone never heard back
      expect(p.status.state, SyncState.offline);
      expect(p.status.pending, 2);
      expect((await p.serverList('game-sessions')).length, 2);

      p.setClock(DateTime.now().toUtc().add(const Duration(seconds: 10)));
      await p.sync.syncNow();
      expect(p.status.pending, 0);
      expect((await p.serverList('game-sessions')).length, 2); // still 2, not 4
    });

    test('a newer caregiver edit wins over an older offline edit; the phone adopts the server copy', () async {
      final Phone p = await newPhone();
      final String id = await p.h.save('reminder', <String, dynamic>{'kind': 'meal', 'title': 'Lunch', 'scheduled_at': '2030-01-01T07:30:00Z', 'is_active': true});
      await p.sync.syncNow();
      expect(p.status.pending, 0);

      p.setClock(DateTime.now().toUtc()); // the phone edits the reminder (offline)...
      await p.h.save('reminder', <String, dynamic>{'kind': 'meal', 'title': 'Phone edit', 'scheduled_at': '2030-01-01T07:30:00Z', 'is_active': true}, id: id);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final (int s, dynamic _) = await p.http.call('PUT', '/patients/${p.patientId}/reminders/$id', token: p.cgToken,
          body: <String, Object?>{'kind': 'meal', 'title': 'Caregiver edit', 'scheduled_at': '2030-01-01T07:30:00Z', 'is_active': true});
      expect(s, 200); // ...and a caregiver edits it later, online

      await p.sync.syncNow();
      expect(p.status.conflicts, 1);
      expect(p.h.store.row('reminders', id)!['title'], 'Caregiver edit');
      expect(((await p.serverList('reminders')).first as Map)['title'], 'Caregiver edit');
      expect(await p.h.store.countOps('pending'), 0);
    });

    test('a newer phone edit is applied on the server', () async {
      final Phone p = await newPhone();
      final String id = await p.h.save('reminder', <String, dynamic>{'kind': 'meal', 'title': 'Lunch', 'scheduled_at': '2030-01-01T07:30:00Z', 'is_active': true});
      await p.sync.syncNow();
      p.setClock(DateTime.now().toUtc().add(const Duration(minutes: 5)));
      await p.h.save('reminder', <String, dynamic>{'kind': 'meal', 'title': 'Late lunch', 'scheduled_at': '2030-01-01T08:30:00Z', 'is_active': true}, id: id);
      await p.sync.syncNow();
      expect(p.status.conflicts, 0);
      expect(((await p.serverList('reminders')).first as Map)['title'], 'Late lunch');
    });

    test('caregiver changes (including deletions) flow to the phone, and caregiver phone numbers are cached', () async {
      final Phone p = await newPhone();
      final (int _, dynamic rem) = await p.http.call('POST', '/patients/${p.patientId}/reminders', token: p.cgToken,
          body: <String, Object?>{'kind': 'appointment', 'title': 'Doctor', 'scheduled_at': '2030-02-01T04:00:00Z', 'is_active': true});
      await p.http.call('POST', '/patients/${p.patientId}/family-members', token: p.cgToken, body: <String, Object?>{'name': 'Sita', 'relationship_label': 'Daughter'});
      await p.http.call('POST', '/patients/${p.patientId}/memories', token: p.cgToken, body: <String, Object?>{'title': 'Garden'});

      await p.sync.syncNow();
      final String rid = rem['id'] as String;
      expect(p.h.store.row('reminders', rid)!['title'], 'Doctor');
      expect(p.h.store.row('reminders', rid)!['sync_state'], 'synced');
      expect(p.h.store.table('family_members').length, 1);
      expect(p.h.store.table('memory_records').length, 1);
      expect(await p.h.store.getMeta('pull_cursor'), isNotNull);
      final List<dynamic> contacts = jsonDecode((await p.h.store.getMeta('caregiver_contacts_json'))!) as List<dynamic>;
      expect((contacts.first as Map)['phone'], '+91 98765 43210');

      await p.http.call('DELETE', '/patients/${p.patientId}/reminders/$rid', token: p.cgToken);
      await p.sync.syncNow();
      expect(p.h.store.row('reminders', rid), isNull); // the tombstone removed it from the phone
    });

    test('a change the server refuses stays on the phone, is flagged, and is not retried', () async {
      final Phone p = await newPhone();
      final String id = await p.h.save('reminder', <String, dynamic>{'kind': 'meal', 'title': 'Bad rule', 'scheduled_at': '2030-01-01T07:30:00Z', 'recurrence_rule': 'EVERY DAY', 'is_active': true});
      await p.sync.syncNow();
      expect(p.h.store.row('reminders', id)!['sync_state'], 'rejected');
      expect(p.status.rejected, 1);
      expect(await p.h.store.countOps('pending'), 0);
      expect(await p.serverList('reminders'), isEmpty);
      final int pushes = p.api.pushes;
      await p.sync.syncNow();
      expect(p.api.pushes, pushes);
    });

    test('an invalid session keeps every local change and asks the user to sign in again', () async {
      final Phone p = await newPhone();
      await p.h.save('memory_record', <String, dynamic>{'title': 'Kept safe'});
      p.api.token = 'not-a-valid-token';
      await p.sync.syncNow();
      expect(p.status.state, SyncState.needsSignIn);
      expect(await p.h.store.countOps('pending'), 1);
      expect(p.h.store.table('memory_records').length, 1);
    });

    test('language preferences reach the server; an untested speech language is refused', () async {
      final Phone p = await newPhone();
      p.h.queueOnly('language_preference', p.patientId, <String, dynamic>{
        'interface_language': 'hi', 'speech_recognition_language': null, 'tts_language': null, 'font_scale': 1.5, 'high_contrast': true,
      });
      await p.sync.syncNow();
      final (int s, dynamic j) = await p.http.call('GET', '/patients/${p.patientId}/language-preferences', token: p.cgToken);
      expect(s, 200);
      expect(j['interface_language'], 'hi');
      expect(j['font_scale'], 1.5);
      expect(j['high_contrast'], true);

      p.setClock(DateTime.now().toUtc().add(const Duration(minutes: 1)));
      p.h.queueOnly('language_preference', p.patientId, <String, dynamic>{
        'interface_language': 'hi', 'speech_recognition_language': 'hi', 'tts_language': null, 'font_scale': 1.0, 'high_contrast': false,
      });
      await p.sync.syncNow();
      expect(p.status.rejected, 1);
      final (int _, dynamic after) = await p.http.call('GET', '/patients/${p.patientId}/language-preferences', token: p.cgToken);
      expect(after['speech_recognition_language'], isNull);
      expect(after['font_scale'], 1.5);
    });

    test('results played with the real game engine, for all seven games, are accepted through the real sync path', () async {
      final Phone p = await newPhone();
      for (final String code in GameCodes.all) {
        await p.h.save('game_session', sessionData(code, 3));
      }
      await p.sync.syncNow();
      expect(p.status.rejected, 0);
      expect(p.status.pending, 0);
      final List<dynamic> sessions = await p.serverList('game-sessions');
      expect(sessions.length, 7);
      expect(sessions.every((dynamic s) => (s as Map)['status'] == 'completed' && (s['result'] as Map)['accuracy'] == 1.0), isTrue);
      final (int _, dynamic summary) = await p.http.call('GET', '/patients/${p.patientId}/reports/summary?days=7', token: p.cgToken);
      expect(summary['overall']['sessions'], 7);
      expect((summary['per_game'] as List<dynamic>).length, 7);
    });
  });
}
