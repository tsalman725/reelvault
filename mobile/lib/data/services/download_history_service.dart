import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/download_history_item.dart';

class DownloadHistoryService {
  static const String _historyKey = 'reelvault_download_history_v1';

  Future<List<DownloadHistoryItem>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DownloadHistoryItem.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHistory(List<DownloadHistoryItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await prefs.setString(_historyKey, encoded);
  }
}
