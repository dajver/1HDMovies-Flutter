import 'package:shared_preferences/shared_preferences.dart';

mixin BatchedPrefsWrites {
  SharedPreferences get prefs;

  Future<void> writeAll();

  int _batchDepth = 0;
  bool _dirty = false;
  final Map<String, String> _written = {};

  Future<void> persist() {
    if (_batchDepth > 0) {
      _dirty = true;
      return Future.value();
    }
    return writeAll();
  }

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

  Future<void> writeString(String key, String value) async {
    if (_written[key] == value) return;
    _written[key] = value;
    await prefs.setString(key, value);
  }
}
