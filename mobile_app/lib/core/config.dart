/// Base URL of the backend. Override at build/run time:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000
/// Default 10.0.2.2 is the host machine as seen from the Android emulator.
const String kApiBaseUrl =
    String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');

const String kAppVersion = '0.1.0';
const String kPolicyVersion = 'v1';
