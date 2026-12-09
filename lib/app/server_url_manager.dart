import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ServerUrlManager {
  static const _storageKey = 'server_url';
  static const _defaultUrl = 'http://10.0.2.2:8000/api/v1';

  static Future<String> getServerUrl() async {
    try {
      final storage = const FlutterSecureStorage();
      final url = await storage.read(key: _storageKey);
      return url ?? _defaultUrl;
    } catch (e) {
      return _defaultUrl;
    }
  }

  static Future<void> setServerUrl(String url) async {
    try {
      final storage = const FlutterSecureStorage();
      await storage.write(key: _storageKey, value: url);
    } catch (e) {
      // Ignore errors in saving (optional feature)
    }
  }

  static Future<bool> isUrlReachable(String url) async {
    try {
      final uri = Uri.parse(url.replaceAll('/api/v1', '/api/v1/health'));
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }
}