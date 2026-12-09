import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'package:platrecognition/app/app_config.dart';

/// Satu sumber konfigurasi server untuk seluruh aplikasi.
///
/// Menyimpan URL yang dipilih pengguna agar tetap dipakai setelah aplikasi
/// ditutup. Membangun URL health tanpa menggandakan segmen `/api/v1`.
class ServerConfig {
  ServerConfig({FlutterSecureStorage? storage, http.Client? client})
      : _storage = storage ?? const FlutterSecureStorage(),
        _client = client ?? http.Client();

  static const storageKey = 'server_url';

  final FlutterSecureStorage _storage;
  final http.Client _client;

  static Uri healthUri(String baseUrl) {
    final uri = Uri.parse(baseUrl.trim());
    final segments = [
      ...uri.pathSegments.where((segment) => segment.isNotEmpty),
      'health',
    ];
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      pathSegments: segments,
    );
  }

  Future<String> readBaseUrl() async {
    try {
      final saved = await _storage.read(key: storageKey);
      if (saved != null && saved.trim().isNotEmpty) {
        return saved.trim();
      }
    } catch (_) {
      // Fall back to the build-time default when secure storage is unavailable.
    }
    return AppConfig.baseUrl;
  }

  Future<void> saveBaseUrl(String url) async {
    final normalized = url.trim();
    await _storage.write(key: storageKey, value: normalized);
    AppConfig.baseUrl = normalized;
  }

  Future<bool> testConnection(String url) async {
    try {
      final response = await _client
          .get(healthUri(url))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void close() => _client.close();
}