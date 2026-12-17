import 'package:shared_preferences/shared_preferences.dart';

import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'cloud_sync_repository.dart';

/// Per-episode watched marks (`watchedEpisodes` on the native apps).
class WatchedRepository {
  WatchedRepository(SharedPreferences prefs, this._cloud) : store = SyncedStore(prefs, 'watchedEpisodes') {
    _migrateLegacy(prefs);
  }

  final CloudSyncRepository _cloud;
  final SyncedStore store;

  /// Same rule as the iOS app.
  static const threshold = Duration(minutes: 5);

  Set<String> load() => store.records.keys.toSet();

  /// When each episode was marked watched (orders Continue Watching).
  Map<String, DateTime> watchedDates() => store.records.map((k, r) => MapEntry(k, r.date));

  Future<void> markWatched(String link) async {
    if (store.contains(link)) return;
    final record = SyncedRecord(link, DateTime.now());
    await store.put(record);
    _cloud.upsert(SyncCollection.watchedEpisodes, record);
  }

  Future<void> unmarkWatched(String link) async {
    if (!store.contains(link)) return;
    final at = DateTime.now();
    await store.delete(link, at);
    _cloud.softDelete(SyncCollection.watchedEpisodes, link, at);
  }

  /// Earlier builds stored a plain string list under `watchedEpisodes`.
  void _migrateLegacy(SharedPreferences prefs) {
    final legacy = prefs.getStringList('watchedEpisodes');
    if (legacy == null) return;
    final now = DateTime.now();
    for (final link in legacy) {
      if (!store.contains(link)) store.put(SyncedRecord(link, now));
    }
    prefs.remove('watchedEpisodes');
  }
}
