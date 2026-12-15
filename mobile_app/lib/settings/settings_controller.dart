import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-level settings (not patient health data).
class SettingsController extends ChangeNotifier {
  SharedPreferences? _prefs;

  bool loaded = false;
  bool onboardingDone = false;
  double fontScale = 1.0; // 0.8 - 2.0
  bool highContrast = false;
  String language = 'en';
  bool voiceExperimental = false;
  DateTime? languageUpdatedAt; // when the language/display preferences last changed on this phone
  String? patientId;
  String? patientName;

  Future<void> load() async {
    final SharedPreferences p = _prefs ??= await SharedPreferences.getInstance();
    onboardingDone = p.getBool('onboarding_done') ?? false;
    fontScale = (p.getDouble('font_scale') ?? 1.0).clamp(0.8, 2.0).toDouble();
    highContrast = p.getBool('high_contrast') ?? false;
    language = p.getString('language') ?? 'en';
    voiceExperimental = p.getBool('voice_experimental') ?? false;
    final int? ts = p.getInt('prefs_updated_ms');
    languageUpdatedAt = ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true);
    patientId = p.getString('patient_id');
    patientName = p.getString('patient_name');
    loaded = true;
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    onboardingDone = true;
    await _prefs?.setBool('onboarding_done', true);
    notifyListeners();
  }

  Future<void> _touch() async {
    languageUpdatedAt = DateTime.now().toUtc();
    await _prefs?.setInt('prefs_updated_ms', languageUpdatedAt!.millisecondsSinceEpoch);
  }

  Future<void> setFontScale(double v) async {
    fontScale = v.clamp(0.8, 2.0).toDouble();
    await _prefs?.setDouble('font_scale', fontScale);
    await _touch();
    notifyListeners();
  }

  Future<void> setHighContrast(bool v) async {
    highContrast = v;
    await _prefs?.setBool('high_contrast', v);
    await _touch();
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    language = code;
    await _prefs?.setString('language', code);
    await _touch();
    notifyListeners();
  }

  Future<void> setVoiceExperimental(bool v) async {
    voiceExperimental = v;
    await _prefs?.setBool('voice_experimental', v);
    notifyListeners();
  }

  /// Applies preferences that came from the server (caregiver changed them). Does not queue a sync.
  Future<void> applyRemote({required String language, required double fontScale, required bool highContrast, required DateTime updatedAt}) async {
    this.language = language;
    this.fontScale = fontScale.clamp(0.8, 2.0).toDouble();
    this.highContrast = highContrast;
    languageUpdatedAt = updatedAt.toUtc();
    await _prefs?.setString('language', language);
    await _prefs?.setDouble('font_scale', this.fontScale);
    await _prefs?.setBool('high_contrast', highContrast);
    await _prefs?.setInt('prefs_updated_ms', languageUpdatedAt!.millisecondsSinceEpoch);
    notifyListeners();
  }

  Future<void> setPatient(String id, String name) async {
    patientId = id;
    patientName = name;
    await _prefs?.setString('patient_id', id);
    await _prefs?.setString('patient_name', name);
    notifyListeners();
  }

  Future<void> clearPatient() async {
    patientId = null;
    patientName = null;
    await _prefs?.remove('patient_id');
    await _prefs?.remove('patient_name');
    notifyListeners();
  }
}
