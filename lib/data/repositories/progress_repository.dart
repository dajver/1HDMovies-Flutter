import 'package:shared_preferences/shared_preferences.dart';

/// Resume positions keyed by the stable content link (movie / episode page —
/// never the per-session stream URL).
class ProgressRepository {
  ProgressRepository(this._prefs);
  final SharedPreferences _prefs;
  static const _prefix = 'progress.';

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
}
