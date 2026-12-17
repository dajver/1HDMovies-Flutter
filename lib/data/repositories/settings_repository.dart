import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/subtitle_style.dart';

/// Device-local player preferences (not synced, same as iOS).
class SettingsRepository {
  SettingsRepository(this._prefs);
  final SharedPreferences _prefs;
  static const _subtitleKey = 'player.subtitleStyle';

  SubtitleStyle subtitleStyle() {
    final raw = _prefs.getString(_subtitleKey);
    if (raw == null) return const SubtitleStyle();
    try {
      return SubtitleStyle.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return const SubtitleStyle();
    }
  }

  Future<void> saveSubtitleStyle(SubtitleStyle style) => _prefs.setString(_subtitleKey, jsonEncode(style.toJson()));
}
