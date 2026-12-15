/// Pure Dart (no plugins) so the sync engine can run and be tested anywhere.

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;
  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// No usable connection to the server (offline, DNS, timeout...). Never means "data invalid".
class NetworkException implements Exception {
  NetworkException(this.message);
  final String message;
  @override
  String toString() => 'NetworkException: $message';
}

/// The slice of the API that the sync engine needs (lets tests use a fake).
abstract class SyncApi {
  bool get hasToken;
  Future<Map<String, dynamic>> push(Map<String, dynamic> body);
  Future<Map<String, dynamic>> pull({required String deviceUuid, String? since});
}
