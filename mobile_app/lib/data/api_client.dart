import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'sync_api.dart';

export 'sync_api.dart';

class ApiClient implements SyncApi {
  ApiClient({required this.baseUrl, http.Client? client, this.timeout = const Duration(seconds: 15)})
      : _http = client ?? http.Client();

  final String baseUrl;
  final Duration timeout;
  final http.Client _http;
  String? token;

  @override
  bool get hasToken => token != null;

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    final Uri uri = Uri.parse(baseUrl).replace(path: path, queryParameters: query);
    final http.Request req = http.Request(method, uri)
      ..headers['Content-Type'] = 'application/json';
    if (auth && token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) req.body = jsonEncode(body);

    final http.Response res;
    try {
      final http.StreamedResponse streamed = await _http.send(req).timeout(timeout);
      res = await http.Response.fromStream(streamed);
    } on SocketException catch (e) {
      throw NetworkException(e.message);
    } on TimeoutException {
      throw NetworkException('Request timed out');
    } on http.ClientException catch (e) {
      throw NetworkException(e.message);
    }

    final String text = utf8.decode(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    String code = 'http_${res.statusCode}';
    String message = 'Request failed (${res.statusCode})';
    try {
      final Map<String, dynamic> err = (jsonDecode(text) as Map<String, dynamic>)['error'] as Map<String, dynamic>;
      code = (err['code'] as String?) ?? code;
      message = (err['message'] as String?) ?? message;
    } catch (_) {
      // Non-JSON error body: keep defaults.
    }
    throw ApiException(res.statusCode, code, message);
  }

  Future<Map<String, dynamic>> caregiverLogin(String email, String password) async {
    final Map<String, dynamic> r = await _send('POST', '/auth/caregivers/login',
        body: <String, String>{'email': email, 'password': password}, auth: false) as Map<String, dynamic>;
    token = r['access_token'] as String;
    return r;
  }

  Future<Map<String, dynamic>> registerCaregiver(String email, String password, String name) async {
    final Map<String, dynamic> r = await _send('POST', '/auth/caregivers/register',
        body: <String, String>{'email': email, 'password': password, 'display_name': name},
        auth: false) as Map<String, dynamic>;
    token = r['access_token'] as String;
    return r;
  }

  Future<List<Map<String, dynamic>>> listPatients() async {
    final List<dynamic> r = await _send('GET', '/patients') as List<dynamic>;
    return r.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> createPatient({
    required String name,
    required String pin,
    required bool consent,
    required String policyVersion,
  }) async {
    return await _send('POST', '/patients', body: <String, Object?>{
      'preferred_name': name,
      'pin': pin,
      'caregiver_sharing_consent': consent,
      'policy_version': policyVersion,
    }) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> patientLogin(String patientId, String pin) async {
    return await _send('POST', '/auth/patients/login',
        body: <String, String>{'patient_id': patientId, 'pin': pin}, auth: false) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> emergencyAlert(String patientId,
      {String? message, double? latitude, double? longitude}) async {
    return await _send('POST', '/patients/$patientId/emergency-alerts', body: <String, Object?>{
      if (message != null) 'message': message,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    }) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getConsents(String patientId) async =>
      await _send('GET', '/patients/$patientId/consents') as Map<String, dynamic>;

  Future<void> setConsent(String patientId, String purpose, bool granted, String policyVersion) async {
    await _send('POST', '/patients/$patientId/consents', body: <String, Object?>{
      'purpose': purpose,
      'granted': granted,
      'policy_version': policyVersion,
    });
  }

  @override
  Future<Map<String, dynamic>> push(Map<String, dynamic> body) async =>
      await _send('POST', '/sync/push', body: body) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> pull({required String deviceUuid, String? since}) async =>
      await _send('GET', '/sync/pull', query: <String, String>{
        'device_uuid': deviceUuid,
        if (since != null) 'since': since,
      }) as Map<String, dynamic>;
}
