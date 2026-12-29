import 'package:shared_preferences/shared_preferences.dart';

import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'cloud_sync_repository.dart';

class ProgressRepository {
  ProgressRepository(SharedPreferences prefs, this._cloud) : store = SyncedStore(prefs, 'playbackProgress') {
    _migrateLegacy(prefs);
  }

  final CloudSyncRepository _cloud;
  final SyncedStore store;
  final Map<String, DateTime> _lastUpload = {};

  static const minResume = Duration(seconds: 5);
  static const endTail = Duration(seconds: 15);
  static const finishedFraction = 0.85;
  static const cloudUploadInterval = Duration(seconds: 15);

  Duration? position(String link) {
    final r = store[link];
    if (r == null || !_isResumable(r)) return null;
    return Duration(milliseconds: (_pos(r) * 1000).round());
  }

  List<SyncedRecord> inProgressMovies() =>
      store.records.values
          .where(
            (r) =>
                r.data['contentType'] == 'Movie' && ((r.data['title'] as String?) ?? '').isNotEmpty && _isResumable(r),
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  static double _pos(SyncedRecord r) => (r.data['position'] as num?)?.toDouble() ?? 0;

  static bool _isResumable(SyncedRecord r) {
    final pos = _pos(r);
    final dur = (r.data['duration'] as num?)?.toDouble() ?? 0;
    if (pos < minResume.inSeconds) return false;
    if (dur > 0 && (pos >= dur - endTail.inSeconds || pos >= dur * finishedFraction)) return false;
    return true;
  }

  Future<void> save(
    String link,
    Duration position,
    Duration total, {
    String title = '',
    String thumbnail = '',
    String contentType = '',
    bool force = false,
  }) async {
    final pos = position.inMilliseconds / 1000;
    final dur = total.inMilliseconds / 1000;
    if (dur > 0 && pos >= dur - endTail.inSeconds) return clear(link);
    if (pos < 10) return;

    final now = DateTime.now();
    final record = SyncedRecord(link, now, {
      'position': pos,
      'duration': dur,
      'title': title,
      'thumbnail': thumbnail,
      'contentType': contentType,
    });
    await store.put(record);
    final last = _lastUpload[link];
    if (force || last == null || now.difference(last) >= cloudUploadInterval) {
      _lastUpload[link] = now;
      _cloud.upsert(SyncCollection.playbackProgress, record);
    }
  }

  Future<void> clear(String link) async {
    if (!store.contains(link)) return;
    final at = DateTime.now();
    await store.delete(link, at);
    _cloud.softDelete(SyncCollection.playbackProgress, link, at);
  }

  void _migrateLegacy(SharedPreferences prefs) {
    final now = DateTime.now();
    for (final k in prefs.getKeys().where((k) => k.startsWith('progress.')).toList()) {
      final seconds = prefs.getInt(k);
      final link = k.substring('progress.'.length);
      if (seconds != null && !store.contains(link)) {
        store.put(SyncedRecord(link, now, {'position': seconds.toDouble(), 'duration': 0.0}));
      }
      prefs.remove(k);
    }
  }
}
