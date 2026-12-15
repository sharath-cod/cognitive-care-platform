import 'package:cognitive_care/data/sync_status.dart';
import 'package:cognitive_care/screens/onboarding_screen.dart';
import 'package:cognitive_care/screens/pin_login_screen.dart';
import 'package:cognitive_care/screens/shell.dart';
import 'package:cognitive_care/screens/sync_banner.dart';
import 'package:cognitive_care/settings/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('bottom navigation', () {
    Widget app(void Function(int)? capture) => MaterialApp(
          home: AppShell(
            pagesBuilder: (BuildContext ctx, void Function(int) goTo) {
              capture?.call(0);
              return <Widget>[
                Center(
                  child: FilledButton(onPressed: () => goTo(2), child: const Text('Go to memories')),
                ),
                const Center(child: Text('Games page')),
                const Center(child: Text('Memories page')),
                const Center(child: Text('Progress page')),
                const Center(child: Text('Settings page')),
              ];
            },
          ),
        );

    testWidgets('shows the five destinations', (WidgetTester tester) async {
      await tester.pumpWidget(app(null));
      for (final String label in <String>['Home', 'Games', 'Memories', 'Progress', 'Settings']) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('tapping each destination shows its page', (WidgetTester tester) async {
      await tester.pumpWidget(app(null));
      expect(find.text('Go to memories'), findsOneWidget);
      for (final List<String> pair in <List<String>>[
        <String>['Games', 'Games page'],
        <String>['Memories', 'Memories page'],
        <String>['Progress', 'Progress page'],
        <String>['Settings', 'Settings page'],
      ]) {
        await tester.tap(find.text(pair[0]));
        await tester.pumpAndSettle();
        expect(find.text(pair[1]), findsOneWidget);
      }
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Go to memories'), findsOneWidget);
    });

    testWidgets('a control on the home page can switch tabs', (WidgetTester tester) async {
      await tester.pumpWidget(app(null));
      await tester.tap(find.text('Go to memories'));
      await tester.pumpAndSettle();
      expect(find.text('Memories page'), findsOneWidget);
    });
  });

  group('PIN pad', () {
    testWidgets('submits a 4 digit PIN and clears itself', (WidgetTester tester) async {
      String? submitted;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: PinPad(onSubmit: (String p) => submitted = p))));
      for (final String d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin-$d')));
      }
      await tester.pump();
      expect(find.text('\u25CF \u25CF \u25CF \u25CF '), findsOneWidget);
      await tester.tap(find.byKey(const Key('pin-ok')));
      await tester.pump();
      expect(submitted, '1234');
    });

    testWidgets('does not submit fewer than 4 digits', (WidgetTester tester) async {
      String? submitted;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: PinPad(onSubmit: (String p) => submitted = p))));
      await tester.tap(find.byKey(const Key('pin-1')));
      await tester.tap(find.byKey(const Key('pin-2')));
      await tester.tap(find.byKey(const Key('pin-ok')));
      await tester.pump();
      expect(submitted, isNull);
    });

    testWidgets('backspace removes a digit and the PIN is capped at 6 digits', (WidgetTester tester) async {
      String? submitted;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: PinPad(onSubmit: (String p) => submitted = p))));
      for (final String d in <String>['1', '2', '3', '4', '5', '6', '7', '8']) {
        await tester.tap(find.byKey(Key('pin-$d')));
      }
      await tester.tap(find.byKey(const Key('pin-back')));
      await tester.tap(find.byKey(const Key('pin-ok')));
      await tester.pump();
      expect(submitted, '12345');
    });

    testWidgets('is disabled while signing in', (WidgetTester tester) async {
      String? submitted;
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PinPad(enabled: false, onSubmit: (String p) => submitted = p))));
      for (final String d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin-$d')), warnIfMissed: false);
      }
      await tester.tap(find.byKey(const Key('pin-ok')), warnIfMissed: false);
      await tester.pump();
      expect(submitted, isNull);
    });
  });

  group('onboarding', () {
    testWidgets('Next, Next, Get started completes', (WidgetTester tester) async {
      bool done = false;
      await tester.pumpWidget(MaterialApp(home: OnboardingScreen(onDone: () => done = true)));
      expect(find.text('Welcome'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Works without internet'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Get started'), findsOneWidget);
      expect(done, isFalse);
      await tester.tap(find.text('Get started'));
      expect(done, isTrue);
    });

    testWidgets('Skip completes immediately', (WidgetTester tester) async {
      bool done = false;
      await tester.pumpWidget(MaterialApp(home: OnboardingScreen(onDone: () => done = true)));
      await tester.tap(find.text('Skip'));
      expect(done, isTrue);
    });
  });

  group('sync wording separates phone-only data from server-confirmed data', () {
    test('describeSync', () {
      final SyncStatus s = SyncStatus();
      expect(describeSync(s), 'Saved on this phone.');
      s.update(pending: 3);
      expect(describeSync(s), contains('3 change(s) saved on this phone'));
      s.update(state: SyncState.offline);
      expect(describeSync(s), startsWith('Offline.'));
      s.update(state: SyncState.idle, pending: 0, lastSyncAt: DateTime.utc(2026, 12, 1, 10));
      expect(describeSync(s), contains('confirmed by the server'));
      s.update(state: SyncState.needsSignIn);
      expect(describeSync(s), contains('Sign in'));
    });
  });

  group('settings', () {
    test('font scale is clamped and persisted', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SettingsController a = SettingsController();
      await a.load();
      expect(a.onboardingDone, isFalse);
      await a.setFontScale(3.0);
      expect(a.fontScale, 2.0);
      await a.setHighContrast(true);
      await a.setPatient('p1', 'Asha');
      await a.completeOnboarding();

      final SettingsController b = SettingsController();
      await b.load();
      expect(b.fontScale, 2.0);
      expect(b.highContrast, isTrue);
      expect(b.patientId, 'p1');
      expect(b.onboardingDone, isTrue);
      await b.clearPatient();
      expect(b.patientId, isNull);
    });
  });
}
