import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'auth/auth_controller.dart';
import 'auth/local_pin_verifier.dart';
import 'core/config.dart';
import 'core/secret_store.dart';
import 'data/api_client.dart';
import 'settings/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final SettingsController settings = SettingsController();
  final ApiClient api = ApiClient(baseUrl: kApiBaseUrl);
  final AuthController auth = AuthController(
    api: api,
    settings: settings,
    pin: LocalPinVerifier(SecureSecretStore()),
  );
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: const CognitiveCareApp(),
    ),
  );
  await auth.init();
}
