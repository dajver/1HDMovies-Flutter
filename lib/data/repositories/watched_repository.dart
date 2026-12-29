import 'package:shared_preferences/shared_preferences.dart';

import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'cloud_sync_repository.dart';

class WatchedRepository {
  WatchedRepository(SharedPreferences prefs, this._cloud) : store = SyncedStore(prefs, 'watchedEpisodes') {
    _migrateLegacy(prefs);
  }

  final CloudSyncRepository _cloud;
  final SyncedStore store;

  static const threshold = Duration(minutes: 5);

  Set<String> load() => store.records.keys.toSet();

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
