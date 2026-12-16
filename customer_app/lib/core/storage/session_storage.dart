import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/support_session.dart';
import '../config/app_config.dart';

abstract class SessionStorage {
  Future<void> saveSession(PersistedSession session);
  Future<PersistedSession?> readSession();
  Future<void> clearSession();
  Future<String> readApiBaseUrl();
  Future<void> saveApiBaseUrl(String url);
}

class DeviceSessionStorage implements SessionStorage {
  DeviceSessionStorage({
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences>? prefsFuture,
  })  : _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _prefsFuture = prefsFuture ?? SharedPreferences.getInstance();

  static const String _sessionKey = 'netbuddy_active_session_v1';
  static const String _apiUrlKey = 'netbuddy_api_base_url_v1';

  final FlutterSecureStorage _secureStorage;
  final Future<SharedPreferences> _prefsFuture;

  @override
  Future<void> saveSession(PersistedSession session) async {
    await _secureStorage.write(
      key: _sessionKey,
      value: jsonEncode(session.toJson()),
    );
  }

  @override
  Future<PersistedSession?> readSession() async {
    final raw = await _secureStorage.read(key: _sessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PersistedSession.fromJson(decoded);
      }
      return null;
    } catch (_) {
      await clearSession();
      return null;
    }
  }

  @override
  Future<void> clearSession() async {
    await _secureStorage.delete(key: _sessionKey);
  }

  @override
  Future<String> readApiBaseUrl() async {
    final prefs = await _prefsFuture;
    return AppConfig.normalizeApiBaseUrl(
      prefs.getString(_apiUrlKey) ?? AppConfig.defaultApiBaseUrl,
    );
  }

  @override
  Future<void> saveApiBaseUrl(String url) async {
    final prefs = await _prefsFuture;
    await prefs.setString(_apiUrlKey, AppConfig.normalizeApiBaseUrl(url));
  }
}
