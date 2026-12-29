import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'batched_prefs_writes.dart';

class SyncedRecord {
  final String key;
  final DateTime date;
  final Map<String, Object?> data;
  const SyncedRecord(this.key, this.date, [this.data = const {}]);

  Map<String, Object?> toJson() => {'key': key, 'date': date.millisecondsSinceEpoch, 'data': data};

  factory SyncedRecord.fromJson(Map<String, dynamic> j) => SyncedRecord(
    j['key'] as String,
    DateTime.fromMillisecondsSinceEpoch(j['date'] as int),
    Map<String, Object?>.from(j['data'] as Map? ?? const {}),
  );
}

class SyncedStore with BatchedPrefsWrites {
  SyncedStore(this._prefs, this.name) {
    _load();
  }

  final SharedPreferences _prefs;
  final String name;

  @override
  SharedPreferences get prefs => _prefs;
  final Map<String, SyncedRecord> _records = {};
  final Map<String, DateTime> _tombstones = {};
  final _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  String get _recordsKey => 'sync.$name.records';
  String get _tombstonesKey => 'sync.$name.tombstones';

  Map<String, SyncedRecord> get records => Map.unmodifiable(_records);
  Map<String, DateTime> get tombstones => Map.unmodifiable(_tombstones);

  SyncedRecord? operator [](String key) => _records[key];
  bool contains(String key) => _records.containsKey(key);

  bool get isEmpty => _records.isEmpty && _tombstones.isEmpty;

  Future<void> put(SyncedRecord record) {
    _records[record.key] = record;
    _tombstones.remove(record.key);
    return _save();
  }

  Future<void> delete(String key, DateTime at) {
    _records.remove(key);
    _tombstones[key] = at;
    return _save();
  }

  Future<void> applyRemote(SyncedRecord record) {
    _records[record.key] = record;
    return _save();
  }

  Future<void> removeLocal(String key) {
    _records.remove(key);
    return _save();
  }

  Future<bool> rekey(
    String Function(String) rewrite, {
    Map<String, Object?> Function(Map<String, Object?>)? rewriteData,
  }) async {
    var changed = false;
    for (final old in _records.keys.toList()) {
      final record = _records[old]!;
      final data = rewriteData == null ? record.data : rewriteData(record.data);
      final dataChanged = rewriteData != null && jsonEncode(data) != jsonEncode(record.data);
      final key = rewrite(old);
      if (key == old) {
        if (dataChanged) {
          _records[old] = SyncedRecord(old, record.date, data);
          changed = true;
        }
        continue;
      }
      _records.remove(old);
      changed = true;
      if (_records.containsKey(key)) continue;
      _records[key] = SyncedRecord(key, record.date, data);
    }
    for (final old in _tombstones.keys.toList()) {
      final key = rewrite(old);
      if (key == old) continue;
      final at = _tombstones.remove(old)!;
      changed = true;
      if (_records.containsKey(key)) continue;
      final existing = _tombstones[key];
      if (existing == null || at.isAfter(existing)) _tombstones[key] = at;
    }
    if (changed) await _save();
    return changed;
  }

  Future<void> clearTombstones(Map<String, DateTime> handled) {
    handled.forEach((k, at) {
      if (_tombstones[k] == at) _tombstones.remove(k);
    });
    return _save();
  }

  void _load() {
    try {
      final r = _prefs.getString(_recordsKey);
      if (r != null) {
        for (final e in jsonDecode(r) as List) {
          final rec = SyncedRecord.fromJson(Map<String, dynamic>.from(e as Map));
          _records[rec.key] = rec;
        }
      }
      final t = _prefs.getString(_tombstonesKey);
      if (t != null) {
        (jsonDecode(t) as Map).forEach(
          (k, v) => _tombstones[k as String] = DateTime.fromMillisecondsSinceEpoch(v as int),
        );
      }
    } catch (_) {
      _records.clear();
      _tombstones.clear();
    }
  }

  Future<void> _save() {
    _changes.add(null);
    return persist();
  }

  @override
  Future<void> writeAll() async {
    await writeString(_recordsKey, jsonEncode(_records.values.map((r) => r.toJson()).toList()));
    await writeString(_tombstonesKey, jsonEncode(_tombstones.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch))));
  }
}
