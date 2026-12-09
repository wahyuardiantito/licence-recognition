import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthStorage {
  AuthStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _tokenKey = 'campus_gate_access_token';
  static const _roleKey = 'campus_gate_role';
  static const _usernameKey = 'campus_gate_username';
  static const _displayNameKey = 'campus_gate_display_name';

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<String?> readRole() => _storage.read(key: _roleKey);

  Future<String?> readUsername() => _storage.read(key: _usernameKey);

  Future<String?> readDisplayName() => _storage.read(key: _displayNameKey);

  Future<void> writeToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  Future<void> writeSession({
    required String token,
    required String role,
    String? username,
    String? displayName,
  }) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _roleKey, value: role);
    if (username != null) {
      await _storage.write(key: _usernameKey, value: username);
    }
    if (displayName != null) {
      await _storage.write(key: _displayNameKey, value: displayName);
    }
  }

  Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _roleKey);
    await _storage.delete(key: _usernameKey);
    await _storage.delete(key: _displayNameKey);
  }
}