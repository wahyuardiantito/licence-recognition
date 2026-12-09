# Server URL Configuration Feature - Implementation Summary

## Overview

Aplikasi Android dapat mengganti alamat server saat runtime tanpa rebuild.
Implementasi dipusatkan di `lib/app/server_config.dart` (class `ServerConfig`).

## Approach Implemented

### 1. Modul konfigurasi server tunggal

```dart
class ServerConfig {
  static const defaultUrl = 'http://10.0.2.2:8080/api/v1';

  Future<String> readBaseUrl();
  Future<void> saveBaseUrl(String url);
  Future<bool> testConnection(String url);
  static Uri healthUri(String baseUrl);
}
```

- URL disimpan di `flutter_secure_storage` dengan key `server_url`.
- URL dibaca saat startup (`_restoreSession` di `lib/main.dart`) sebelum
  verifikasi sesi, sehingga pilihan pengguna bertahan setelah aplikasi ditutup.
- `healthUri` menambahkan `/health` ke path API (`.../api/v1` menjadi
  `.../api/v1/health`) tanpa menggandakan segmen.

### 2. LoginPage

- Tombol **Konfigurasi Server** membuka dialog berisi URL saat ini.
- URL diuji ke `/api/v1/health` sebelum disimpan.
- URL yang berhasil disimpan langsung dipakai oleh permintaan berikutnya.

### 3. Alur aplikasi

- `main.dart` memuat URL tersimpan, lalu memverifikasi token ke `/auth/me`.
- Role yang diterima: `operator` (layar gerbang) dan `registry_admin`
  (konsol admin di aplikasi).

## Default

- Emulator Android: `http://10.0.2.2:8080/api/v1`
- HP fisik: `http://<IP-LAN-komputer>:8080/api/v1`

Nilai build-time `API_BASE_URL` tetap menjadi fallback bila belum ada URL
tersimpan.

## Limitations

- Hanya satu URL tersimpan.
- Uji koneksi memerlukan jaringan yang dapat menjangkau server.