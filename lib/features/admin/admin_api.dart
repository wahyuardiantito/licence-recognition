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

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = AppConfig.baseUrl.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path').replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Future<List<PersonRecord>> getPersons(String token) async {
    final response = await _client.get(
      _uri('/admin/persons'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => PersonRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<PersonRecord> createPerson(
    String token,
    String campusReference,
    String displayName,
  ) async {
    final response = await _client.post(
      _uri('/admin/persons'),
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
      _uri('/admin/persons/$id'),
      headers: _headers(token),
      body: jsonEncode(changes),
    );
    _throwIfNeeded(response);
    return PersonRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<PersonDetail> getPerson(String token, String personId) async {
    final response = await _client.get(
      _uri('/admin/persons/$personId'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return PersonDetail.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<PersonDetail> createRegistration(
    String token, {
    required String campusReference,
    required String displayName,
    String? plateNumber,
    String? vehicleType,
    String? vehicleModel,
  }) async {
    final response = await _client.post(
      _uri('/admin/registrations'),
      headers: _headers(token),
      body: jsonEncode({
        'campus_reference': campusReference,
        'display_name': displayName,
        'plate_number': plateNumber,
        'vehicle_type': vehicleType,
        'vehicle_model': vehicleModel,
      }),
    );
    _throwIfNeeded(response);
    return PersonDetail.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<PersonDetail> updateRegistration(
    String token,
    String personId,
    Map<String, dynamic> changes,
  ) async {
    final response = await _client.patch(
      _uri('/admin/registrations/$personId'),
      headers: _headers(token),
      body: jsonEncode(changes),
    );
    _throwIfNeeded(response);
    return PersonDetail.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<List<VehicleRecord>> getVehicles(String token) async {
    final response = await _client.get(
      _uri('/admin/vehicles'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => VehicleRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<VehicleRecord> createVehicle(
    String token, {
    required String plateNumber,
    required String ownerId,
    String? vehicleType,
    String? vehicleModel,
  }) async {
    final response = await _client.post(
      _uri('/admin/vehicles'),
      headers: _headers(token),
      body: jsonEncode({
        'plate_number': plateNumber,
        'owner_id': ownerId,
        'vehicle_type': vehicleType,
        'vehicle_model': vehicleModel,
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
      _uri('/admin/vehicles/$id'),
      headers: _headers(token),
      body: jsonEncode(changes),
    );
    _throwIfNeeded(response);
    return VehicleRecord.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<List<OperatorRecord>> getOperators(String token) async {
    final response = await _client.get(
      _uri('/auth/admin/operators'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => OperatorRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> createOperator(
    String token, {
    required String username,
    required String password,
    required String displayName,
  }) async {
    final response = await _client.post(
      _uri('/auth/admin/operators'),
      headers: _headers(token),
      body: jsonEncode({
        'username': username,
        'password': password,
        'display_name': displayName,
      }),
    );
    _throwIfNeeded(response);
  }

  Future<void> setOperatorStatus(
    String token, {
    required String id,
    required bool isActive,
  }) async {
    final response = await _client.patch(
      _uri('/auth/admin/operators/$id'),
      headers: _headers(token),
      body: jsonEncode({'is_active': isActive}),
    );
    _throwIfNeeded(response);
  }

  Future<List<FaceTemplateRecord>> getFaceTemplates(
    String token,
    String personId,
  ) async {
    final response = await _client.get(
      _uri('/admin/persons/$personId/face-templates'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => FaceTemplateRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> createFaceTemplate(
    String token, {
    required String personId,
    required List<double> embedding,
    required String modelVersion,
    required String preprocessingVersion,
  }) async {
    final response = await _client.post(
      _uri('/admin/persons/$personId/face-templates'),
      headers: _headers(token),
      body: jsonEncode({
        'embedding': embedding,
        'model_version': modelVersion,
        'preprocessing_version': preprocessingVersion,
        'consent_confirmed': true,
      }),
    );
    _throwIfNeeded(response);
  }

  Future<void> deactivateFaceTemplate(
    String token, {
    required String personId,
    required String templateId,
  }) async {
    final response = await _client.delete(
      _uri('/admin/persons/$personId/face-templates/$templateId'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
  }

  Future<Map<String, dynamic>> getStats(String token) async {
    final response = await _client.get(
      _uri('/admin/stats'),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<CheckRecord>> getChecks(
    String token, {
    String plate = '',
    String recommendation = '',
    String decision = '',
    int limit = 100,
  }) async {
    final response = await _client.get(
      _uri('/admin/checks', {
        if (plate.isNotEmpty) 'plate': plate,
        if (recommendation.isNotEmpty) 'recommendation': recommendation,
        if (decision.isNotEmpty) 'decision': decision,
        'limit': '$limit',
      }),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => CheckRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<AuditRecord>> getAuditLogs(
    String token, {
    String action = '',
    String entityType = '',
    int limit = 100,
  }) async {
    final response = await _client.get(
      _uri('/admin/audit-logs', {
        if (action.isNotEmpty) 'action': action,
        if (entityType.isNotEmpty) 'entity_type': entityType,
        'limit': '$limit',
      }),
      headers: _headers(token),
    );
    _throwIfNeeded(response);
    return (jsonDecode(response.body) as List<dynamic>)
        .map((item) => AuditRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  void _throwIfNeeded(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String message = 'Permintaan admin gagal';
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final detail = body['detail'];
      if (detail is String && detail.isNotEmpty) {
        message = detail;
      } else if (detail is Map && detail['message'] is String) {
        message = detail['message'] as String;
      }
    } catch (_) {}
    throw ApiException(message);
  }

  void close() => _client.close();
}