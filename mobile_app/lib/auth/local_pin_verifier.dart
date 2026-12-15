import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../core/secret_store.dart';

enum PinResult { ok, wrong, locked, notSet }

/// Lets the patient open the app OFFLINE. After one successful online PIN login the
/// device keeps a salted, iterated HMAC-SHA256 verifier in secure storage.
///
/// This is a convenience lock, not strong protection: a 4-6 digit PIN has a tiny keyspace,
/// so the real defences are Android secure storage plus the lockout below.
class LocalPinVerifier {
  LocalPinVerifier(
    this._store, {
    DateTime Function()? now,
    this.maxAttempts = 5,
    this.lockFor = const Duration(minutes: 15),
    this.iterations = 10000,
  }) : _now = now ?? DateTime.now;

  final SecretStore _store;
  final DateTime Function() _now;
  final int maxAttempts;
  final Duration lockFor;
  final int iterations;

  String _key(String patientId) => 'pin_v1_$patientId';

  List<int> _derive(String pin, List<int> salt, int rounds) {
    final Hmac hmac = Hmac(sha256, salt);
    List<int> h = hmac.convert(utf8.encode(pin)).bytes;
    for (int i = 1; i < rounds; i++) {
      h = hmac.convert(h).bytes;
    }
    return h;
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<void> setPin(String patientId, String pin) async {
    final Random rnd = Random.secure();
    final List<int> salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final List<int> hash = _derive(pin, salt, iterations);
    await _store.write(
      _key(patientId),
      jsonEncode(<String, Object?>{
        'salt': base64Encode(salt),
        'hash': base64Encode(hash),
        'iter': iterations,
        'fails': 0,
        'lockedUntil': null,
      }),
    );
  }

  Future<bool> isSet(String patientId) async => (await _store.read(_key(patientId))) != null;

  Future<Map<String, dynamic>?> _load(String patientId) async {
    final String? raw = await _store.read(_key(patientId));
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<DateTime?> lockedUntil(String patientId) async {
    final Map<String, dynamic>? rec = await _load(patientId);
    final String? s = rec?['lockedUntil'] as String?;
    return s == null ? null : DateTime.parse(s);
  }

  Future<PinResult> verify(String patientId, String pin) async {
    final Map<String, dynamic>? rec = await _load(patientId);
    if (rec == null) return PinResult.notSet;

    final String? lockedStr = rec['lockedUntil'] as String?;
    if (lockedStr != null && DateTime.parse(lockedStr).isAfter(_now())) {
      return PinResult.locked;
    }

    final List<int> salt = base64Decode(rec['salt'] as String);
    final List<int> expected = base64Decode(rec['hash'] as String);
    final List<int> actual = _derive(pin, salt, rec['iter'] as int);

    if (_constantTimeEquals(expected, actual)) {
      rec['fails'] = 0;
      rec['lockedUntil'] = null;
      await _store.write(_key(patientId), jsonEncode(rec));
      return PinResult.ok;
    }

    final int fails = ((rec['fails'] as int?) ?? 0) + 1;
    if (fails >= maxAttempts) {
      rec['fails'] = 0;
      rec['lockedUntil'] = _now().add(lockFor).toIso8601String();
    } else {
      rec['fails'] = fails;
    }
    await _store.write(_key(patientId), jsonEncode(rec));
    return PinResult.wrong;
  }

  Future<void> clear(String patientId) => _store.delete(_key(patientId));
}
