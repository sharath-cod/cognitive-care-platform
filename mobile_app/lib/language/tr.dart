import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../settings/settings_controller.dart';
import 'strings.dart';

/// `context.tr('nav.home')` in the language chosen in Settings. Falls back to English when no settings
/// provider is above (for example in small widget tests).
extension TranslateContext on BuildContext {
  String get appLanguage {
    try {
      return watch<SettingsController>().language;
    } catch (_) {
      return 'en';
    }
  }

  String tr(String key, {Map<String, String> args = const <String, String>{}}) =>
      translate(appLanguage, key, args: args);
}
