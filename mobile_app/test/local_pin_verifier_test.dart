import 'package:cognitive_care/auth/local_pin_verifier.dart';
import 'package:cognitive_care/core/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemorySecretStore store;
  late DateTime clock;
  late LocalPinVerifier verifier;

  setUp(() {
    store = MemorySecretStore();
    clock = DateTime.utc(2026, 12, 1, 10);
    verifier = LocalPinVerifier(store, now: () => clock, iterations: 50); // fast for tests
  });

  test('not set until a PIN is stored', () async {
    expect(await verifier.isSet('p1'), isFalse);
    expect(await verifier.verify('p1', '1234'), PinResult.notSet);
  });

  test('correct and wrong PIN', () async {
    await verifier.setPin('p1', '1234');
    expect(await verifier.verify('p1', '1234'), PinResult.ok);
    expect(await verifier.verify('p1', '4321'), PinResult.wrong);
  });

  test('PIN is not stored in plain text', () async {
    await verifier.setPin('p1', '482913');
    final String raw = (await store.read('pin_v1_p1'))!;
    expect(raw.contains('482913'), isFalse);
  });

  test('same PIN gets a different salt each time', () async {
    await verifier.setPin('p1', '1234');
    final String a = (await store.read('pin_v1_p1'))!;
    await verifier.setPin('p1', '1234');
    final String b = (await store.read('pin_v1_p1'))!;
    expect(a == b, isFalse);
  });

  test('locks after 5 wrong PINs, even for the correct PIN, then unlocks', () async {
    await verifier.setPin('p1', '1234');
    for (int i = 0; i < 5; i++) {
      expect(await verifier.verify('p1', '0000'), PinResult.wrong);
    }
    expect(await verifier.verify('p1', '1234'), PinResult.locked);
    expect(await verifier.lockedUntil('p1'), isNotNull);

    clock = clock.add(const Duration(minutes: 16));
    expect(await verifier.verify('p1', '1234'), PinResult.ok);
  });

  test('a correct PIN resets the failure counter', () async {
    await verifier.setPin('p1', '1234');
    for (int i = 0; i < 4; i++) {
      await verifier.verify('p1', '0000');
    }
    expect(await verifier.verify('p1', '1234'), PinResult.ok);
    for (int i = 0; i < 4; i++) {
      expect(await verifier.verify('p1', '0000'), PinResult.wrong);
    }
    expect(await verifier.verify('p1', '1234'), PinResult.ok);
  });

  test('PINs are per patient', () async {
    await verifier.setPin('p1', '1111');
    await verifier.setPin('p2', '2222');
    expect(await verifier.verify('p1', '2222'), PinResult.wrong);
    expect(await verifier.verify('p2', '2222'), PinResult.ok);
  });
}
