import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/saved_clip.dart';

class DownloadHistoryService {
  // QuickSaveStore.kt also reads this key, to spot links that are already saved.
  static const String _historyKey = 'reelvault_download_history_v1';

  Future<List<SavedClip>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SavedClip.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHistory(List<SavedClip> items) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await prefs.setString(_historyKey, encoded);
  }
}
