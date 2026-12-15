import 'package:geolocator/geolocator.dart';

/// One-shot location lookup, used ONLY when the patient has given location_sharing consent and
/// is raising an emergency alert. There is no background or continuous tracking in this app.
Future<(double, double)?> currentPositionOnce() async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  LocationPermission perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
  final Position p = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
  );
  return (p.latitude, p.longitude);
}
