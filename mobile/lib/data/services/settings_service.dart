import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/reel_metadata.dart';
import '../../domain/models/save_preferences.dart';

class SettingsService {
  static const String _themeModeKey = 'reelvault_theme_mode';
  static const String _serverUrlKey = 'reelvault_server_url';
  static const String _youtubeServerUrlKey = 'reelvault_youtube_server_url';
  static const String _saveOptionKey = 'reelvault_save_option';
  static const String _saveCollectionKey = 'reelvault_save_collection';
  static const String _saveSharedDirectlyKey = 'reelvault_save_shared_directly';
  static const String defaultServerUrl = String.fromEnvironment(
    'DEFAULT_SERVER_URL',
    defaultValue: '',
  );

  Future<ThemeMode> loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_themeModeKey);
    return switch (stored) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    final serialized = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
    await prefs.setString(_themeModeKey, serialized);
  }

  Future<String> loadServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_serverUrlKey)?.trim() ?? '';
    if (saved.isNotEmpty) return saved;
    return normalizeBaseUrl(defaultServerUrl);
  }

  Future<void> saveServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlKey, normalizeBaseUrl(url));
  }

  /// The optional PC server used for YouTube, or an empty string if not set.
  Future<String> loadYoutubeServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_youtubeServerUrlKey) ?? '';
  }

  Future<void> saveYoutubeServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_youtubeServerUrlKey, normalizeBaseUrl(url));
  }

  Future<SavePreferences> loadSavePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return SavePreferences(
      option: DownloadOption.values.asNameMap()[
              prefs.getString(_saveOptionKey)] ??
          DownloadOption.p1080,
      collection: prefs.getString(_saveCollectionKey),
      savesSharedLinksDirectly: prefs.getBool(_saveSharedDirectlyKey) ?? true,
    );
  }

  Future<void> saveSavePreferences(SavePreferences preferences) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_saveOptionKey, preferences.option.name);
    await prefs.setBool(
      _saveSharedDirectlyKey,
      preferences.savesSharedLinksDirectly,
    );
    final collection = preferences.collection;
    if (collection == null) {
      await prefs.remove(_saveCollectionKey);
    } else {
      await prefs.setString(_saveCollectionKey, collection);
    }
  }

  /// Home network addresses, where servers have no HTTPS certificate.
  static final RegExp _homeNetworkAddress = RegExp(
    r'^(localhost|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)',
  );

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isNotEmpty &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://')) {
      final scheme = _homeNetworkAddress.hasMatch(trimmed) ? 'http' : 'https';
      trimmed = '$scheme://$trimmed';
    }
    return trimmed;
  }
}
