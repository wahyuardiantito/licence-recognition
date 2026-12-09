import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'package:platrecognition/app/app_config.dart';
import 'package:platrecognition/features/gate/gate_models.dart';

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GateApi {
  GateApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<Map<String, dynamic>> readCurrentUser(String token) async {
    final response = await _client
        .get(
          Uri.parse('${AppConfig.baseUrl}/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw const ApiException('Sesi petugas tidak dapat diverifikasi');
    }
    return body;
  }

  Future<String> login(String username, String password) async {
    final response = await _client
        .post(
          Uri.parse('${AppConfig.baseUrl}/auth/token'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'username': username, 'password': password}),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw const ApiException('Username atau password tidak valid');
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final token = body['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw const ApiException('Respons login tidak memuat token');
    }
    return token;
  }

  Future<GateCheckResult> createCheck({
    required String token,
    String? plateNumber,
    double? ocrConfidence,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${AppConfig.baseUrl}/gate/checks'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'client_check_id': const Uuid().v4(),
            'gate_id': AppConfig.gateId,
            'plate_number': plateNumber,
            'ocr_confidence': ocrConfidence,
          }),
        )
        .timeout(const Duration(seconds: 10));

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 201) {
      throw ApiException(_detailMessage(body));
    }

    return GateCheckResult.fromJson(body);
  }

  Future<GateCheckResult> matchFace({
    required String token,
    required String checkId,
    required List<double> embedding,
    required String modelVersion,
    required String preprocessingVersion,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${AppConfig.baseUrl}/gate/checks/$checkId/face-match'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'embedding': embedding,
            'model_version': modelVersion,
            'preprocessing_version': preprocessingVersion,
          }),
        )
        .timeout(const Duration(seconds: 20));

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw ApiException(_detailMessage(body));
    }
    return GateCheckResult.fromJson(body);
  }

  Future<GateDecisionResult> recordDecision({
    required String token,
    required String checkId,
    required String decision,
    required String reason,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${AppConfig.baseUrl}/gate/checks/$checkId/decision'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'decision': decision,
            'reason': reason,
          }),
        )
        .timeout(const Duration(seconds: 10));

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw ApiException(_detailMessage(body));
    }
    return GateDecisionResult.fromJson(body);
  }

  String _detailMessage(Map<String, dynamic> body) {
    final detail = body['detail'];
    if (detail is Map && detail['code'] is String) {
      return 'Permintaan ditolak: ${detail['code']}';
    }
    return 'Pemeriksaan gerbang tidak dapat diproses';
  }

  void close() => _client.close();
}
