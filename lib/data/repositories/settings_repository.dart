import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/subtitle_style.dart';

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

  static const _dubKey = 'player.preferredDub';
  static const _streamAudioKey = 'player.preferredStreamAudioLanguage';

  String? get preferredDub => _prefs.getString(_dubKey);
  Future<void> setPreferredDub(String? name) => name == null ? _prefs.remove(_dubKey) : _prefs.setString(_dubKey, name);

  String? get preferredStreamAudioLanguage => _prefs.getString(_streamAudioKey);
  Future<void> setPreferredStreamAudioLanguage(String? lang) =>
      lang == null ? _prefs.remove(_streamAudioKey) : _prefs.setString(_streamAudioKey, lang);
}
