import 'package:shared_preferences/shared_preferences.dart';

class SearchHistoryRepository {
  SearchHistoryRepository(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'search.history';

  List<String> load() => _prefs.getStringList(_key) ?? [];

  Future<void> save(List<String> queries) => _prefs.setStringList(_key, queries);
}
