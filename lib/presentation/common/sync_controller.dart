import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/sync/sync_collection.dart';
import '../notifications/notifications_view_model.dart';
import 'library_notifiers.dart';

class SyncStatus {
  final bool isSyncing;
  final DateTime? lastSync;
  final String? error;
  const SyncStatus({this.isSyncing = false, this.lastSync, this.error});
}

/// Runs full syncs (launch / sign-in / Sync Now / back to foreground) and
/// refreshes the library state afterwards — `FirebaseSyncService.syncAll` +
/// the `syncDidComplete` notification on iOS.
class SyncController extends Notifier<SyncStatus> {
  static const _lastSyncKey = 'sync.lastSyncDate';

  /// Re-sync on foreground only if the last sync is older than this.
  static const foregroundInterval = Duration(minutes: 2);

  @override
  SyncStatus build() {
    final millis = ref.read(sharedPreferencesProvider).getInt(_lastSyncKey);
    return SyncStatus(lastSync: millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis));
  }

  Future<void>? _inFlight;

  /// Concurrent callers share one run (and can await its end).
  Future<void> syncNow() => _inFlight ??= _sync().whenComplete(() => _inFlight = null);

  Future<void> _sync() async {
    final cloud = ref.read(cloudSyncRepositoryProvider);
    if (!cloud.isSignedIn) return;
    state = SyncStatus(isSyncing: true, lastSync: state.lastSync);
    String? error;
    try {
      // Domain-move hygiene first: records are matched by link, so old-host
      // links (local or cloud) would otherwise be duplicated.
      final migration = ref.read(linkMigrationProvider);
      await migration.runLocal();
      await cloud.migrateStoredLinks();
      await cloud.syncAll({
        SyncCollection.favorites: ref.read(favoritesRepositoryProvider).store,
        SyncCollection.watched: ref.read(watchedShowsRepositoryProvider).store,
        SyncCollection.watchedEpisodes: ref.read(watchedRepositoryProvider).store,
        SyncCollection.playbackProgress: ref.read(progressRepositoryProvider).store,
      });
      await cloud.syncNotifications(ref.read(notificationsRepositoryProvider));
      // Old-host records another (older) device uploaded meanwhile.
      await migration.runLocal();
    } catch (e) {
      debugPrint('[sync] failed: $e');
      error = 'Sync failed. Check your connection and try again.';
    }
    if (!ref.mounted) return;
    final now = DateTime.now();
    await ref.read(sharedPreferencesProvider).setInt(_lastSyncKey, now.millisecondsSinceEpoch);
    ref.read(favoritesProvider.notifier).reload();
    ref.read(watchedProvider.notifier).reload();
    ref.read(watchedShowsProvider.notifier).reload();
    ref.read(notificationsProvider.notifier).reload();
    state = SyncStatus(lastSync: now, error: error);
  }

  /// Foreground re-sync: picks up what another device did meanwhile.
  Future<void> syncIfStale() async {
    final last = state.lastSync;
    if (last != null && DateTime.now().difference(last) < foregroundInterval) return;
    await syncNow();
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
