import 'package:shared_preferences/shared_preferences.dart';

/// Links of episodes / movies watched past [threshold].
class WatchedRepository {
  WatchedRepository(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'watchedEpisodes';

  /// Same rule as the iOS app.
  static const threshold = Duration(minutes: 5);

  Set<String> load() => (_prefs.getStringList(_key) ?? const []).toSet();

  Future<void> save(Set<String> links) => _prefs.setStringList(_key, links.toList());
}
