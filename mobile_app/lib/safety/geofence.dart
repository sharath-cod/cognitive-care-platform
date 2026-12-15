import 'dart:math';

double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const double r = 6371000.0;
  double rad(double d) => d * pi / 180;
  final double dLat = rad(lat2 - lat1);
  final double dLng = rad(lng2 - lng1);
  final double a = pow(sin(dLat / 2), 2) + cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(min(1.0, sqrt(a)));
}

class SafeZone {
  const SafeZone({required this.latitude, required this.longitude, required this.radiusMeters});
  final double latitude;
  final double longitude;
  final double radiusMeters;

  bool contains(double lat, double lng) => haversineMeters(latitude, longitude, lat, lng) <= radiusMeters;
}

enum WanderingEvent { none, leftSafeZone, returnedToSafeZone }

/// Decides when a series of position readings means the person has left the safe zone.
/// This is only the DECISION logic. It does not collect locations: the app does not run
/// continuous background tracking, and nothing here may be presented as such.
/// Readings with poor accuracy are ignored, several consecutive readings outside are needed,
/// and alerts are rate-limited so caregivers are not flooded.
class WanderingMonitor {
  WanderingMonitor({
    required this.zone,
    this.outsideReadingsRequired = 3,
    this.cooldown = const Duration(minutes: 30),
    this.maxAccuracyMeters = 100,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final SafeZone zone;
  final int outsideReadingsRequired;
  final Duration cooldown;
  final double maxAccuracyMeters;
  final DateTime Function() _now;

  int _outside = 0;
  bool _alerted = false;
  DateTime? _lastAlert;

  WanderingEvent onPosition(double lat, double lng, {double? accuracyMeters}) {
    if (accuracyMeters != null && accuracyMeters > maxAccuracyMeters) return WanderingEvent.none;
    if (zone.contains(lat, lng)) {
      _outside = 0;
      if (_alerted) {
        _alerted = false;
        return WanderingEvent.returnedToSafeZone;
      }
      return WanderingEvent.none;
    }
    _outside++;
    if (_outside >= outsideReadingsRequired) {
      final DateTime now = _now();
      final bool coolingDown = _lastAlert != null && now.difference(_lastAlert!) < cooldown;
      if (!coolingDown) {
        _lastAlert = now;
        _alerted = true;
        return WanderingEvent.leftSafeZone;
      }
    }
    return WanderingEvent.none;
  }
}
