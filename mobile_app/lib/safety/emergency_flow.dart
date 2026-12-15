enum EmergencyStage { idle, confirming, sending, sent, failedOffline, failed }

class EmergencyOutcome {
  const EmergencyOutcome({required this.notified, required this.locationShared, required this.note});
  final int notified;
  final bool locationShared;
  final String note;
}

/// The server could not be reached (offline, timeout).
class EmergencyUnreachable implements Exception {
  const EmergencyUnreachable();
}

typedef EmergencySender = Future<EmergencyOutcome> Function({String? message, double? latitude, double? longitude});

/// State machine behind the emergency button. Two steps (press, then confirm) so it is not
/// triggered by accident. It tries the server a few times; if it cannot get through, the screen
/// must tell the person to CALL (112 or a caregiver). This flow never claims help was sent unless
/// the server confirmed it.
class EmergencyFlow {
  EmergencyFlow({
    required this.send,
    required this.locationConsent,
    required this.currentPosition,
    this.maxAttempts = 3,
    this.retryDelay = const Duration(seconds: 2),
    Future<void> Function(Duration)? delay,
    this.onChange,
  }) : _delay = delay ?? Future<void>.delayed;

  final EmergencySender send;
  final Future<bool> Function() locationConsent;

  /// One-shot position (latitude, longitude) or null. Only called when consent is granted.
  final Future<(double, double)?> Function() currentPosition;
  final int maxAttempts;
  final Duration retryDelay;
  final Future<void> Function(Duration) _delay;
  final void Function()? onChange;

  EmergencyStage stage = EmergencyStage.idle;
  EmergencyOutcome? outcome;
  String? error;
  int attempts = 0;

  void _set(EmergencyStage s) {
    stage = s;
    onChange?.call();
  }

  void begin() {
    if (stage == EmergencyStage.idle || stage == EmergencyStage.failed || stage == EmergencyStage.failedOffline) {
      outcome = null;
      error = null;
      _set(EmergencyStage.confirming);
    }
  }

  void cancel() {
    if (stage == EmergencyStage.confirming) _set(EmergencyStage.idle);
  }

  void reset() {
    if (stage != EmergencyStage.sending) {
      outcome = null;
      error = null;
      attempts = 0;
      _set(EmergencyStage.idle);
    }
  }

  Future<void> confirm({String? message}) async {
    if (stage != EmergencyStage.confirming) return;
    _set(EmergencyStage.sending);
    attempts = 0;

    double? lat, lng;
    try {
      if (await locationConsent()) {
        final (double, double)? pos = await currentPosition();
        if (pos != null) {
          lat = pos.$1;
          lng = pos.$2;
        }
      }
    } catch (_) {
      // No location is better than no alert.
    }

    while (attempts < maxAttempts) {
      attempts++;
      try {
        outcome = await send(message: message, latitude: lat, longitude: lng);
        _set(EmergencyStage.sent);
        return;
      } on EmergencyUnreachable {
        if (attempts < maxAttempts) await _delay(retryDelay);
      } catch (e) {
        error = '$e';
        _set(EmergencyStage.failed);
        return;
      }
    }
    _set(EmergencyStage.failedOffline);
  }
}
