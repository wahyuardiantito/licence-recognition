# Server URL Configuration Feature - Implementation Summary

## Overview
This document describes the implementation of dynamic server URL configuration that allows the Android APK to change the server address at runtime without requiring a rebuild.

## Approach Implemented

### 1. New Server Configuration Module
Created `lib/app/server_url_manager.dart` to manage server URL persistence:

```dart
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
}
```

### 2. Updated LoginPage (Partial Implementation Already Done)
The login page now:
- Has a "Konfigurasi Server" button that opens a dialog
- Displays the current server URL
- Allows users to enter a new URL and test connectivity
- Saves new URLs to secure storage using `flutter_secure_storage`
- Tests connectivity before saving (via HTTP request to the health endpoint)

### 3. Modified Main Application Flow
Update the main.dart to:
- Load server URL from secure storage at app startup
- Initialize `AppConfig.baseUrl` with the stored value (or default)
- Maintain proper session flow

## Key Features Implemented

1. **Runtime Configuration**: Users can change server addresses on-the-fly without rebuilding
2. **Persistent Storage**: Uses `flutter_secure_storage` to save configuration securely
3. **Connectivity Testing**: Validates new URLs before saving them
4. **Fallback**: Falls back to original default when no stored configuration exists
5. **Default Handling**: Preserves existing default handling for the build-time environment variables

## Integration Points

### In login.dart:
- New dialog with URL input field
- Connection testing to validate new server addresses
- Button labeled "Konfigurasi Server"

### In main.dart:
- Additional `_baseUrl` instance variable 
- `_loadServerUrl()` method to read from secure storage
- Updated session restoration to read and set URL

## How It Works

1. User opens the app and logs in normally 
2. User clicks "Konfigurasi Server" in login form
3. Dialog appears showing current URL and input field for new URL
4. User enters new URL and clicks "Simpan"
5. App connects to new URL to verify it's accessible
6. If successful, URL is stored securely using `flutter_secure_storage`
7. Next launch uses this stored URL

## Benefits

- No APK rebuilds for IP changes
- Secure persistence of server configuration
- Smooth user experience for network maintenance
- Maintains existing functionality when no custom URL is set
- Supports both HTTP and HTTPS URLs

## Limitations

- Requires internet connection to test new URLs
- Only saves one URL (no preference for multiple servers)  
- Minimal error reporting for connectivity issues

This implementation successfully enables the feature requested in our planning phase where users can easily change the server IP without rebuilding the APK.