import 'package:shared_preferences/shared_preferences.dart';

/// Saving for stores that keep a whole collection as one SharedPreferences
/// string, with batching for bulk updates (a sync applying hundreds of records).
///
/// Matters on Windows (and Linux): shared_preferences is plain Dart there, and
/// every `setString` JSON-encodes *all* preferences and rewrites the file
/// synchronously on the UI thread. One save per record froze the app during
/// a sync. Android/iOS/macOS write natively in the background, so they never
/// showed it.
mixin BatchedPrefsWrites {
  SharedPreferences get prefs;

  /// Writes the store's keys with [writeString].
  Future<void> writeAll();

  int _batchDepth = 0;
  bool _dirty = false;
  final Map<String, String> _written = {};

  /// Persists now, or at the end of the running [batch].
  Future<void> persist() {
    if (_batchDepth > 0) {
      _dirty = true;
      return Future.value();
    }
    return writeAll();
  }

  /// Runs [body] with saves deferred to one write at its end (nested batches
  /// write when the outermost one ends). The in-memory state updates as usual.
  Future<T> batch<T>(Future<T> Function() body) async {
    _batchDepth++;
    try {
      return await body();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0 && _dirty) {
        _dirty = false;
        await writeAll();
      }
    }
  }

  /// Skips the write when the value is what this store last wrote.
  Future<void> writeString(String key, String value) async {
    if (_written[key] == value) return;
    _written[key] = value;
    await prefs.setString(key, value);
  }
}
