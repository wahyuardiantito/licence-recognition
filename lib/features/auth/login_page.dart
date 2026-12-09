import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:platrecognition/app/app_brand.dart';
import 'package:platrecognition/app/app_config.dart';
import 'package:platrecognition/features/auth/auth_storage.dart';
import 'package:platrecognition/features/gate/gate_api.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.onAuthenticated,
    required this.onPilotMode,
  });

  final ValueChanged<String> onAuthenticated;
  final VoidCallback onPilotMode;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  /// Peran petugas di backend. Akun lain tidak diperbolehkan masuk aplikasi.
  static const _officerRole = 'operator';

  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _api = GateApi();
  final _storage = AuthStorage();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final token = await _api.login(
        _usernameController.text.trim(),
        _passwordController.text,
      );

      // Aplikasi ini hanya untuk petugas. Akun admin dikelola lewat web admin.
      final profile = await _api.readCurrentUser(token);
      final role = profile['role'] as String?;
      if (role != _officerRole) {
        await _storage.clear();
        if (!mounted) return;
        setState(() => _error = _roleError(role));
        return;
      }

      await _storage.writeToken(token);
      widget.onAuthenticated(token);
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(
        () => _error =
            'Tidak dapat terhubung ke ${AppConfig.baseUrl}. Periksa alamat server dan jaringan.',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _roleError(String? role) {
    if (role == 'registry_admin') {
      return 'Akun admin hanya dapat masuk melalui web admin. '
          'Silakan masuk dengan akun petugas.';
    }
    return 'Akun ini tidak memiliki peran petugas dan tidak dapat '
        'digunakan di aplikasi.';
  }

  Future<void> _showServerConfigDialog(BuildContext context) async {
    String currentUrl = AppConfig.baseUrl;
    final TextEditingController _urlController = TextEditingController(text: currentUrl);
    
    bool isValidUrl = await _testServerUrl(currentUrl);
    
    await showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Konfigurasi Server'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Koneksi saat ini: ${isValidUrl ? 'Berhasil' : 'Gagal'}'),
              const SizedBox(height: 10),
              TextFormField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'URL Server',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.link),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Masukkan URL server';
                  }
                  if (!value.startsWith('http://') && !value.startsWith('https://')) {
                    return 'URL harus dimulai dengan http:// atau https://';
                  }
                  return null;
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                final url = _urlController.text.trim();
                if (url.isNotEmpty) {
                  bool isConnected = await _testServerUrl(url);
                  if (isConnected) {
                    // Save the new URL to AppConfig
                    AppConfig.baseUrl = url;
                    // Also save to secure storage for persistence
                    await const FlutterSecureStorage().write(
                      key: 'server_url', 
                      value: url
                    );
                    Navigator.of(context).pop();
                    // Show success message
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('URL server disimpan')),
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('URL server tidak dapat dihubungi')),
                    );
                  }
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _testServerUrl(String url) async {
    try {
      final uri = Uri.parse(url.replaceAll('/api/v1', '/api/v1/health'));
      final response = await http.get(uri, timeout: const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            return Row(
              children: [
                if (wide)
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            colorScheme.primary,
                            Color.alphaBlend(
                              const Color(0xFF0D5B53),
                              colorScheme.primary,
                            ),
                          ],
                        ),
                      ),
                      child: const Center(
                        child: Padding(
                          padding: EdgeInsets.all(48),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppLogo(size: 112),
                              SizedBox(height: 28),
                              Icon(Icons.verified_user_outlined,
                                  size: 42, color: Colors.white),
                              SizedBox(height: 12),
                              Text(
                                'Akses gerbang kampus yang terkontrol',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!wide) ...[
                              const Center(child: AppLogo(size: 78)),
                              const SizedBox(height: 28),
                            ],
                            Text(
                              'Masuk petugas',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Gunakan akun terdaftar untuk mengakses sistem.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 28),
                            TextField(
                              controller: _usernameController,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(
                                labelText: 'Username',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              onSubmitted: (_) =>
                                  _isLoading ? null : _login(),
                              autofillHints: const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? 'Tampilkan password'
                                      : 'Sembunyikan password',
                                  onPressed: () => setState(() =>
                                      _obscurePassword = !_obscurePassword),
                                  icon: Icon(_obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined),
                                ),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                      color: colorScheme.onErrorContainer),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            SizedBox(
                              height: 50,
                              child: FilledButton.icon(
                                onPressed: _isLoading ? null : _login,
                                icon: _isLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.login_rounded),
                                label: Text(_isLoading ? 'Masuk...' : 'Masuk'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 50,
                              child: OutlinedButton.icon(
                                onPressed:
                                    _isLoading ? null : widget.onPilotMode,
                                icon: const Icon(Icons.science_outlined),
                                label:
                                    const Text('Sign in for Pilot Test'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextButton.icon(
                              onPressed: () => _showServerConfigDialog(context),
                              icon: const Icon(Icons.settings),
                              label: const Text('Konfigurasi Server'),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Server: ${AppConfig.baseUrl}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Universitas Negeri Medan',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
