import 'package:flutter/foundation.dart';

import '../core/config.dart';
import '../data/api_client.dart';
import '../data/patient_session.dart';
import '../settings/settings_controller.dart';
import 'local_pin_verifier.dart';

enum AuthPhase { loading, needsCaregiver, needsPatientChoice, needsPin, signedIn }

/// Device setup flow (needs internet ONCE):
///   caregiver signs in -> picks or creates the patient -> device remembers the patient.
/// Daily use: the patient just enters a PIN, online or offline.
class AuthController extends ChangeNotifier {
  AuthController({required this.api, required this.settings, required this.pin});

  final ApiClient api;
  final SettingsController settings;
  final LocalPinVerifier pin;

  AuthPhase phase = AuthPhase.loading;
  String? error;
  bool busy = false;
  bool offlineSession = false;
  List<Map<String, dynamic>> patients = const <Map<String, dynamic>>[];
  PatientSession? session;

  Future<void> init() async {
    await settings.load();
    phase = settings.patientId == null ? AuthPhase.needsCaregiver : AuthPhase.needsPin;
    notifyListeners();
  }

  static const String _noNet = 'No internet connection. First-time setup needs internet.';

  Future<bool> _guard(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on ApiException catch (e) {
      error = e.message;
    } on NetworkException {
      error = _noNet;
    } catch (e) {
      debugPrint('Auth error: $e');
      error = 'Something went wrong. Please try again.';
    } finally {
      busy = false;
      notifyListeners();
    }
    return false;
  }

  Future<void> caregiverLogin(String email, String password) async {
    final bool ok = await _guard(() async {
      await api.caregiverLogin(email.trim(), password);
      patients = await api.listPatients();
    });
    if (ok) {
      phase = AuthPhase.needsPatientChoice;
      notifyListeners();
    }
  }

  Future<void> registerCaregiver(String email, String password, String name) async {
    final bool ok = await _guard(() async {
      await api.registerCaregiver(email.trim(), password, name.trim());
      patients = await api.listPatients();
    });
    if (ok) {
      phase = AuthPhase.needsPatientChoice;
      notifyListeners();
    }
  }

  Future<void> createPatient(String name, String pinText, bool consent) async {
    final bool ok = await _guard(() async {
      final Map<String, dynamic> p = await api.createPatient(
        name: name.trim(),
        pin: pinText,
        consent: consent,
        policyVersion: kPolicyVersion,
      );
      await pin.setPin(p['id'] as String, pinText);
      await _chooseInternal(p);
    });
    if (ok) {
      phase = AuthPhase.needsPin;
      notifyListeners();
    }
  }

  Future<void> selectPatient(Map<String, dynamic> p) async {
    await _chooseInternal(p);
    phase = AuthPhase.needsPin;
    notifyListeners();
  }

  Future<void> _chooseInternal(Map<String, dynamic> p) async {
    await settings.setPatient(p['id'] as String, p['preferred_name'] as String);
    api.token = null; // the caregiver token must not stay on the patient's device
  }

  Future<void> patientLogin(String pinText) async {
    final String? pid = settings.patientId;
    if (pid == null) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      try {
        final Map<String, dynamic> r = await api.patientLogin(pid, pinText);
        api.token = r['access_token'] as String;
        offlineSession = false;
        await pin.setPin(pid, pinText); // refresh the offline verifier
      } on NetworkException {
        final PinResult res = await pin.verify(pid, pinText);
        if (res == PinResult.wrong) {
          error = 'Wrong PIN. Please try again.';
          return;
        }
        if (res == PinResult.locked) {
          error = 'Too many wrong PINs. Please wait a while or ask your caregiver.';
          return;
        }
        if (res == PinResult.notSet) {
          error = 'First sign-in on this device needs internet.';
          return;
        }
        api.token = null; // offline: data stays local until the next online sign-in
        offlineSession = true;
      }
      await _openSession(pid);
    } on ApiException catch (e) {
      error = e.code == 'pin_locked'
          ? 'Too many wrong PINs. Please wait a while or ask your caregiver.'
          : (e.status == 401 ? 'Wrong PIN. Please try again.' : e.message);
    } catch (e) {
      debugPrint('Sign-in error: $e');
      error = 'Something went wrong. Please try again.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _openSession(String pid) async {
    await session?.dispose();
    final PatientSession s = await PatientSession.open(
      patientId: pid,
      patientName: settings.patientName ?? '',
      api: api,
      settings: settings,
    );
    session = s;
    phase = AuthPhase.signedIn;
    s.start();
  }

  Future<void> signOut() async {
    await session?.dispose();
    session = null;
    api.token = null;
    phase = AuthPhase.needsPin;
    error = null;
    notifyListeners();
  }

  /// Back to caregiver setup. Local data stays on disk (never deleted here).
  Future<void> resetDevice() async {
    await signOut();
    await settings.clearPatient();
    phase = AuthPhase.needsCaregiver;
    notifyListeners();
  }
}
