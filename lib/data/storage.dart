import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Local favorites, persisted as JSON in shared preferences.
class FavoritesStore extends ChangeNotifier {
  FavoritesStore._();
  static final instance = FavoritesStore._();

  static const _key = 'favorites';
  late SharedPreferences _prefs;
  List<MovieItem> _items = [];

  List<MovieItem> get items => List.unmodifiable(_items);

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs.getString(_key);
    if (raw != null) {
      try {
        _items = (jsonDecode(raw) as List).map((e) => MovieItem.fromJson(e)).toList();
      } catch (_) {
        _items = [];
      }
    }
  }

  bool contains(String link) => _items.any((m) => m.link == link);

  Future<void> toggle(MovieItem item) async {
    if (contains(item.link)) {
      _items.removeWhere((m) => m.link == item.link);
    } else {
      _items.insert(0, item);
    }
    notifyListeners();
    await _prefs.setString(_key, jsonEncode(_items.map((e) => e.toJson()).toList()));
  }
}

/// Resume positions (seconds) keyed by the stable content link
/// (movie page / episode page — never the per-session stream URL).
class ProgressStore {
  ProgressStore._();
  static final instance = ProgressStore._();

  static const _prefix = 'progress.';
  late SharedPreferences _prefs;

  Future<void> init() async => _prefs = await SharedPreferences.getInstance();

  Duration? position(String link) {
    final s = _prefs.getInt('$_prefix$link');
    return s == null ? null : Duration(seconds: s);
  }

  Future<void> save(String link, Duration position, Duration total) async {
    // Don't resume into the credits (or from the first few seconds).
    final finished = total > Duration.zero && position.inSeconds > total.inSeconds * 0.95;
    if (finished || position.inSeconds < 10) {
      await _prefs.remove('$_prefix$link');
    } else {
      await _prefs.setInt('$_prefix$link', position.inSeconds);
    }
  }

  /// Episode links the user has started (used to mark episodes in the list).
  bool hasProgress(String link) => _prefs.containsKey('$_prefix$link');
}

/// Per-episode watched marks. An episode counts as watched after 5 minutes of
/// playback (same threshold as the iOS app).
class WatchedStore extends ChangeNotifier {
  WatchedStore._();
  static final instance = WatchedStore._();

  static const threshold = Duration(minutes: 5);
  static const _key = 'watchedEpisodes';
  late SharedPreferences _prefs;
  Set<String> _links = {};

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _links = (_prefs.getStringList(_key) ?? const []).toSet();
  }

  bool isWatched(String link) => _links.contains(link);

  Future<void> markWatched(String link) async {
    if (!_links.add(link)) return;
    notifyListeners();
    await _prefs.setStringList(_key, _links.toList());
  }
}

/// Recent searches (max 20, newest first). Saved only on submit or when a
/// result is opened; saving drops shorter prefixes ("aven" → "avengers").
class SearchHistory extends ChangeNotifier {
  SearchHistory._();
  static final instance = SearchHistory._();

  static const _key = 'search.history';
  late SharedPreferences _prefs;
  List<String> _queries = [];

  List<String> get queries => List.unmodifiable(_queries);

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _queries = _prefs.getStringList(_key) ?? [];
  }

  Future<void> save(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final lower = q.toLowerCase();
    _queries.removeWhere((e) => lower.startsWith(e.toLowerCase()));
    _queries.insert(0, q);
    if (_queries.length > 20) _queries = _queries.sublist(0, 20);
    await _persist();
  }

  Future<void> remove(String query) async {
    _queries.remove(query);
    await _persist();
  }

  Future<void> clear() async {
    _queries.clear();
    await _persist();
  }

  Future<void> _persist() async {
    notifyListeners();
    await _prefs.setStringList(_key, _queries);
  }
}
