import 'package:shared_preferences/shared_preferences.dart';

import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'cloud_sync_repository.dart';

/// Show-level "watched" marks (`watched` collection on the native apps): a
/// show you're done with. It leaves Continue Watching and active Favorites.
class WatchedShowsRepository {
  WatchedShowsRepository(SharedPreferences prefs, this._cloud) : store = SyncedStore(prefs, 'watched');

  final CloudSyncRepository _cloud;
  final SyncedStore store;

  Set<String> load() => store.records.keys.toSet();

  Future<void> markWatched(String showLink) async {
    final record = SyncedRecord(showLink, DateTime.now());
    await store.put(record);
    _cloud.upsert(SyncCollection.watched, record);
  }

  Future<void> removeWatched(String showLink) async {
    if (!store.contains(showLink)) return;
    final at = DateTime.now();
    await store.delete(showLink, at);
    _cloud.softDelete(SyncCollection.watched, showLink, at);
  }
}
