import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:platrecognition/app/app_config.dart';
import 'package:platrecognition/features/admin/admin_models.dart';
import 'package:platrecognition/features/gate/gate_api.dart';

class AdminApi {
  AdminApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<List<PersonRecord>> getPersons(String token) async {
    final response = await _client.get(
      Uri.parse('${AppConfig.baseUrl}/admin/persons'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map((item) => PersonRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<PersonRecord> createPerson(
    String token,
    String campusReference,
    String displayName,
  ) async {
    final response = await _client.post(
      Uri.parse('${AppConfig.baseUrl}/admin/persons'),
      headers: _headers(token),
      body: jsonEncode({
        'campus_reference': campusReference,
        'display_name': displayName,
      }),
    );
    _throwIfNeeded(response);
    return PersonRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<PersonRecord> updatePerson(
    String token,
    String id,
    Map<String, dynamic> changes,
  ) async {
    final response = await _client.patch(
      Uri.parse('${AppConfig.baseUrl}/admin/persons/$id'),
      headers: _headers(token),
      body: jsonEncode(changes),
    );
    _throwIfNeeded(response);
    return PersonRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<List<VehicleRecord>> getVehicles(String token) async {
    final response = await _client.get(
      Uri.parse('${AppConfig.baseUrl}/admin/vehicles'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map((item) => VehicleRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<VehicleRecord> createVehicle(
    String token,
    String plateNumber,
    String? vehicleType,
  ) async {
    final response = await _client.post(
      Uri.parse('${AppConfig.baseUrl}/admin/vehicles'),
      headers: _headers(token),
      body: jsonEncode({
        'plate_number': plateNumber,
        'vehicle_type': vehicleType,
        'registration_status': 'active',
      }),
    );
    _throwIfNeeded(response);
    return VehicleRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<VehicleRecord> updateVehicle(
    String token,
    String id,
    Map<String, dynamic> changes,
  ) async {
    final response = await _client.patch(
      Uri.parse('${AppConfig.baseUrl}/admin/vehicles/$id'),
      headers: _headers(token),
      body: jsonEncode(changes),
    );
    _throwIfNeeded(response);
    return VehicleRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<List<AuthorizationRecord>> getAuthorizations(String token) async {
    final response = await _client.get(
      Uri.parse('${AppConfig.baseUrl}/admin/authorizations'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    final body = jsonDecode(response.body) as List<dynamic>;
    return body
        .map((item) => AuthorizationRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<AuthorizationRecord> createAuthorization(
    String token,
    String vehicleId,
    String personId,
  ) async {
    final response = await _client.post(
      Uri.parse('${AppConfig.baseUrl}/admin/authorizations'),
      headers: _headers(token),
      body: jsonEncode({
        'vehicle_id': vehicleId,
        'person_id': personId,
        'authorization_type': 'authorized_driver',
      }),
    );
    _throwIfNeeded(response);
    return AuthorizationRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<AuthorizationRecord> updateAuthorization(
    String token,
    String id,
    String status,
  ) async {
    final response = await _client.patch(
      Uri.parse('${AppConfig.baseUrl}/admin/authorizations/$id'),
      headers: _headers(token),
      body: jsonEncode({'status': status}),
    );
    _throwIfNeeded(response);
    return AuthorizationRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  void _throwIfNeeded(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String message = 'Permintaan registrasi gagal';
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is Map && detail['code'] is String) {
        message = 'Registrasi ditolak: ${detail['code']}';
      }
    } catch (_) {}
    throw ApiException(message);
  }

  void close() => _client.close();
}
