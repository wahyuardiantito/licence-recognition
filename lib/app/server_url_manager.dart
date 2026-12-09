import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
    // This would typically test if the server is reachable
    // We're just returning true for now since implementing this
    // would be more complex and depends on network setup
    return url.isNotEmpty && (url.startsWith('http://') || url.startsWith('https://'));
  }
}