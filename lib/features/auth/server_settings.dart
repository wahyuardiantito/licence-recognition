import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';

class ServerSettings {
  static const String _storageKey = 'server_url';
  static const String _defaultUrl = 'http://192.168.1.85:8000/api/v1';
  
  static final FlutterSecureStorage _storage = const FlutterSecureStorage();

  static Future<String> getServerUrl() async {
    try {
      final url = await _storage.read(key: _storageKey);
      return url ?? _defaultUrl;
    } catch (e) {
      return _defaultUrl;
    }
  }

  static Future<void> setServerUrl(String url) async {
    await _storage.write(key: _storageKey, value: url);
  }

  static Future<bool> testConnection(String url) async {
    try {
      final uri = Uri.parse(url.replaceAll('/api/v1', '/api/v1/health'));
      final response = await http.get(uri, timeout: const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> isServerReachable(BuildContext context) async {
    final url = await getServerUrl();
    return testConnection(url);
  }
}