import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth/auth_controller.dart';
import 'core/theme.dart';
import 'data/patient_session.dart';
import 'data/sync_status.dart';
import 'games/ui/games_screen.dart';
import 'games/ui/progress_screen.dart';
import 'screens/caregiver_auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/memories_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/patient_setup_screen.dart';
import 'screens/pin_login_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';
import 'settings/settings_controller.dart';

class CognitiveCareApp extends StatelessWidget {
  const CognitiveCareApp({super.key});

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'Cognitive Care',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(highContrast: settings.highContrast),
      builder: (BuildContext context, Widget? child) {
        final MediaQueryData mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(settings.fontScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const RootGate(),
    );
  }
}

/// Chooses the screen from app state: splash -> onboarding -> setup/PIN -> main app.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final AuthController auth = context.watch<AuthController>();
    final SettingsController settings = context.watch<SettingsController>();

    if (auth.phase == AuthPhase.loading) return const SplashScreen();
    if (!settings.onboardingDone) {
      return OnboardingScreen(onDone: settings.completeOnboarding);
    }
    switch (auth.phase) {
      case AuthPhase.loading:
        return const SplashScreen();
      case AuthPhase.needsCaregiver:
        return const CaregiverAuthScreen();
      case AuthPhase.needsPatientChoice:
        return const PatientSetupScreen();
      case AuthPhase.needsPin:
        return const PinLoginScreen();
      case AuthPhase.signedIn:
        final PatientSession s = auth.session!;
        return MultiProvider(
          key: ObjectKey(s),
          providers: [
            Provider<PatientSession>.value(value: s),
            ChangeNotifierProvider<SyncStatus>.value(value: s.status),
          ],
          child: AppShell(
            pagesBuilder: (BuildContext ctx, void Function(int) goTo) => <Widget>[
              HomeScreen(goTo: goTo),
              const GamesScreen(),
              const MemoriesScreen(),
              const ProgressScreen(),
              const SettingsScreen(),
            ],
          ),
        );
    }
  }
}
