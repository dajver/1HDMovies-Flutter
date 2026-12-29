import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'batched_prefs_writes.dart';

/// One locally stored record of a synced collection.
///
/// [date] is the record's last-writer-wins date (favorite `addedAt`, episode
/// `watchedAt`, progress `updatedAt`). [data] holds the Firestore-shaped fields
/// (JSON-safe: no Timestamps) so records round-trip to the cloud unchanged —
/// including fields this app doesn't use but the native apps do.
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

/// Local half of a synced collection: active records + tombstones.
///
/// Same model as the iOS app (`SyncTombstone`): deleting a record leaves a
/// tombstone dated at the deletion until a sync has pushed it to the cloud;
/// (re-)adding a record clears its tombstone.
/// Bulk updates (a sync) go through [batch] so they're written once.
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

  /// Fires after every local mutation (including ones applied by a sync).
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

  /// Deletes locally and remembers the deletion for the next sync.
  Future<void> delete(String key, DateTime at) {
    _records.remove(key);
    _tombstones[key] = at;
    return _save();
  }

  // ---- used by the sync engine (no tombstone bookkeeping) ----

  Future<void> applyRemote(SyncedRecord record) {
    _records[record.key] = record;
    return _save();
  }

  Future<void> removeLocal(String key) {
    _records.remove(key);
    return _save();
  }

  /// Re-keys everything after a site-domain move ([rewrite] maps an old-host
  /// link to the live host; [rewriteData] fixes links inside the data).
  /// Collision rule (iOS `LinkMigration`): a record already under the new key
  /// was saved after the move, so it wins and the old-host one is dropped.
  /// Returns whether anything changed.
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
      if (_records.containsKey(key)) continue; // newer copy under the live host wins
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

  /// Drops tombstones a sync has handled — unless one was re-dated meanwhile.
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
