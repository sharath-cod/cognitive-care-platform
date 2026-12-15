import 'package:cognitive_care/safety/emergency_flow.dart';
import 'package:cognitive_care/safety/face_policy.dart';
import 'package:cognitive_care/safety/geofence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('face matching policy', () {
    const FaceMatchPolicy policy = FaceMatchPolicy();
    FaceDecision decide(List<double> sims, {bool consent = true}) => policy.decide(
        <FaceCandidate>[for (int i = 0; i < sims.length; i++) FaceCandidate('m$i', sims[i])],
        consentGranted: consent);

    test('cosine similarity', () {
      expect(cosineSimilarity(<double>[1, 0], <double>[1, 0]), closeTo(1.0, 1e-9));
      expect(cosineSimilarity(<double>[1, 0], <double>[0, 1]), closeTo(0.0, 1e-9));
      expect(cosineSimilarity(<double>[1, 2], <double>[-1, -2]), closeTo(-1.0, 1e-9));
      expect(cosineSimilarity(<double>[0, 0], <double>[1, 2]), 0.0);
      expect(() => cosineSimilarity(<double>[1], <double>[1, 2]), throwsA(isA<ArgumentError>()));
    });

    test('nothing is matched without consent, even a perfect match', () {
      expect(decide(<double>[0.99], consent: false).kind, FaceDecisionKind.consentRequired);
      expect(decide(<double>[0.99], consent: false).memberId, isNull);
    });

    test('no enrolled faces', () {
      expect(decide(<double>[]).kind, FaceDecisionKind.noEnrolledFaces);
    });

    test('confident, clear winner is recognised', () {
      final FaceDecision d = decide(<double>[0.5, 0.92, 0.4]);
      expect(d.kind, FaceDecisionKind.known);
      expect(d.memberId, 'm1');
      expect(d.score, 0.92);
    });

    test('two similar candidates need a caregiver, not a guess', () {
      final FaceDecision d = decide(<double>[0.90, 0.88]);
      expect(d.kind, FaceDecisionKind.needsCaregiverVerification);
    });

    test('middling similarity needs a caregiver and is only a possible match', () {
      final FaceDecision d = decide(<double>[0.7]);
      expect(d.kind, FaceDecisionKind.needsCaregiverVerification);
      expect(d.message.toLowerCase(), contains('not sure'));
    });

    test('low similarity is an unknown person and never a family member', () {
      final FaceDecision d = decide(<double>[0.3, 0.2]);
      expect(d.kind, FaceDecisionKind.unknown);
      expect(d.memberId, isNull);
    });

    test('a known match can never come from a score below the accept threshold', () {
      for (double s = 0; s < 0.8; s += 0.01) {
        expect(decide(<double>[s]).kind == FaceDecisionKind.known, isFalse);
      }
    });

    test('thresholds are configurable', () {
      const FaceMatchPolicy strict = FaceMatchPolicy(acceptThreshold: 0.95);
      expect(strict.decide(<FaceCandidate>[const FaceCandidate('a', 0.9)], consentGranted: true).kind,
          FaceDecisionKind.needsCaregiverVerification);
    });

    test('enrolment needs consent and a photo', () {
      expect(enrollmentBlocker(consentGranted: false, hasPhoto: true), isNotNull);
      expect(enrollmentBlocker(consentGranted: true, hasPhoto: false), isNotNull);
      expect(enrollmentBlocker(consentGranted: true, hasPhoto: true), isNull);
    });
  });

  group('emergency flow', () {
    final List<EmergencyStage> stages = <EmergencyStage>[];
    final List<Duration> delays = <Duration>[];
    int sends = 0;
    double? sentLat;
    double? sentLng;
    bool positionAsked = false;

    EmergencyFlow flow({
      required Future<EmergencyOutcome> Function() onSend,
      bool consent = false,
      Future<(double, double)?> Function()? position,
    }) {
      late EmergencyFlow f;
      f = EmergencyFlow(
        send: ({String? message, double? latitude, double? longitude}) {
          sends++;
          sentLat = latitude;
          sentLng = longitude;
          return onSend();
        },
        locationConsent: () async => consent,
        currentPosition: () async {
          positionAsked = true;
          return position == null ? null : position();
        },
        delay: (Duration d) async => delays.add(d),
        onChange: () => stages.add(f.stage),
      );
      return f;
    }

    setUp(() {
      stages.clear();
      delays.clear();
      sends = 0;
      sentLat = null;
      sentLng = null;
      positionAsked = false;
    });

    const EmergencyOutcome ok = EmergencyOutcome(notified: 2, locationShared: false, note: 'Caregivers have been notified.');

    test('needs two steps: begin, then confirm', () async {
      final EmergencyFlow f = flow(onSend: () async => ok);
      await f.confirm();
      expect(sends, 0);
      expect(f.stage, EmergencyStage.idle);
      f.begin();
      expect(f.stage, EmergencyStage.confirming);
      f.cancel();
      expect(f.stage, EmergencyStage.idle);
      expect(sends, 0);
    });

    test('success', () async {
      final EmergencyFlow f = flow(onSend: () async => ok);
      f.begin();
      await f.confirm(message: 'I fell');
      expect(f.stage, EmergencyStage.sent);
      expect(f.outcome!.notified, 2);
      expect(sends, 1);
      expect(stages, equals(<EmergencyStage>[EmergencyStage.confirming, EmergencyStage.sending, EmergencyStage.sent]));
    });

    test('retries when the server cannot be reached, then succeeds', () async {
      int n = 0;
      final EmergencyFlow f = flow(onSend: () async {
        if (++n < 3) throw const EmergencyUnreachable();
        return ok;
      });
      f.begin();
      await f.confirm();
      expect(f.stage, EmergencyStage.sent);
      expect(f.attempts, 3);
      expect(delays.length, 2);
    });

    test('never claims success when every attempt fails: shows the offline stage', () async {
      final EmergencyFlow f = flow(onSend: () async => throw const EmergencyUnreachable());
      f.begin();
      await f.confirm();
      expect(f.stage, EmergencyStage.failedOffline);
      expect(f.outcome, isNull);
      expect(sends, 3);
    });

    test('a server error is not retried blindly', () async {
      final EmergencyFlow f = flow(onSend: () async => throw StateError('server said no'));
      f.begin();
      await f.confirm();
      expect(f.stage, EmergencyStage.failed);
      expect(f.error, contains('server said no'));
      expect(sends, 1);
    });

    test('after a failure the person can try again', () async {
      final EmergencyFlow f = flow(onSend: () async => throw const EmergencyUnreachable());
      f.begin();
      await f.confirm();
      expect(f.stage, EmergencyStage.failedOffline);
      f.begin();
      expect(f.stage, EmergencyStage.confirming);
    });

    test('location is sent only with consent', () async {
      final EmergencyFlow yes = flow(onSend: () async => ok, consent: true, position: () async => (26.14, 91.73));
      yes.begin();
      await yes.confirm();
      expect(sentLat, 26.14);
      expect(sentLng, 91.73);

      positionAsked = false;
      final EmergencyFlow no = flow(onSend: () async => ok, consent: false, position: () async => (26.14, 91.73));
      no.begin();
      await no.confirm();
      expect(sentLat, isNull);
      expect(positionAsked, isFalse);
    });

    test('a failing GPS does not stop the alert', () async {
      final EmergencyFlow f = flow(onSend: () async => ok, consent: true, position: () async => throw StateError('gps off'));
      f.begin();
      await f.confirm();
      expect(f.stage, EmergencyStage.sent);
      expect(sentLat, isNull);
    });

    test('pressing confirm twice sends only once', () async {
      final EmergencyFlow f = flow(onSend: () async => ok);
      f.begin();
      await Future.wait(<Future<void>>[f.confirm(), f.confirm()]);
      expect(sends, 1);
    });
  });

  group('safe zone / wandering decision logic', () {
    const SafeZone zone = SafeZone(latitude: 26.0, longitude: 91.0, radiusMeters: 200);
    const double outLat = 26.01; // about 1.1 km away

    test('distance', () {
      expect(haversineMeters(26.1445, 91.7362, 25.5788, 91.8933), closeTo(64800, 1500)); // Guwahati - Shillong
      expect(haversineMeters(26, 91, 26, 91), 0.0);
    });

    test('inside / outside the zone', () {
      expect(zone.contains(26.0, 91.0), isTrue);
      expect(zone.contains(26.0009, 91.0), isTrue); // about 100 m
      expect(zone.contains(26.00225, 91.0), isFalse); // about 250 m
    });

    test('needs several consecutive readings outside before alerting', () {
      DateTime t = DateTime(2026, 12, 1, 10);
      final WanderingMonitor m = WanderingMonitor(zone: zone, now: () => t);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.none);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.none);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.leftSafeZone);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.none); // already alerted
      t = t.add(const Duration(minutes: 1));
      expect(m.onPosition(26.0, 91.0), WanderingEvent.returnedToSafeZone);
      expect(m.onPosition(26.0, 91.0), WanderingEvent.none);
    });

    test('one reading outside followed by one inside resets the count', () {
      final WanderingMonitor m = WanderingMonitor(zone: zone);
      m.onPosition(outLat, 91.0);
      m.onPosition(outLat, 91.0);
      m.onPosition(26.0, 91.0);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.none);
      expect(m.onPosition(outLat, 91.0), WanderingEvent.none);
    });

    test('poor-accuracy readings are ignored', () {
      final WanderingMonitor m = WanderingMonitor(zone: zone);
      for (int i = 0; i < 5; i++) {
        expect(m.onPosition(outLat, 91.0, accuracyMeters: 500), WanderingEvent.none);
      }
      expect(m.onPosition(outLat, 91.0, accuracyMeters: 20), WanderingEvent.none);
    });

    test('alerts are rate limited and can fire again after the cooldown', () {
      DateTime t = DateTime(2026, 12, 1, 10);
      final WanderingMonitor m = WanderingMonitor(zone: zone, now: () => t, cooldown: const Duration(minutes: 30));
      for (int i = 0; i < 2; i++) {
        m.onPosition(outLat, 91.0);
      }
      expect(m.onPosition(outLat, 91.0), WanderingEvent.leftSafeZone);
      t = t.add(const Duration(minutes: 5));
      expect(m.onPosition(26.0, 91.0), WanderingEvent.returnedToSafeZone);
      // leaves again soon: suppressed by the cooldown
      t = t.add(const Duration(minutes: 5));
      for (int i = 0; i < 3; i++) {
        expect(m.onPosition(outLat, 91.0), WanderingEvent.none);
      }
      t = t.add(const Duration(minutes: 31));
      expect(m.onPosition(outLat, 91.0), WanderingEvent.leftSafeZone);
    });
  });
}
