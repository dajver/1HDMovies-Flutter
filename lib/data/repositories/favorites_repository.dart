import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models.dart';

/// Favorites persisted as a JSON list (newest first).
class FavoritesRepository {
  FavoritesRepository(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'favorites';

  List<MovieItem> load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => MovieItem.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<MovieItem> items) =>
      _prefs.setString(_key, jsonEncode(items.map((e) => e.toJson()).toList()));
}
