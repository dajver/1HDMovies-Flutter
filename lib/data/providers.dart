import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'network/html_client.dart';
import 'platform/keep_awake_service.dart';
import 'platform/media_keys_service.dart';
import 'platform/pip_service.dart';
import 'repositories/auth_repository.dart';
import 'repositories/catalog_repository.dart';
import 'repositories/dub_repository.dart';
import 'repositories/cloud_sync_repository.dart';
import 'repositories/favorites_repository.dart';
import 'repositories/notifications_repository.dart';
import 'repositories/progress_repository.dart';
import 'repositories/search_history_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/stream_repository.dart';
import 'repositories/title_repository.dart';
import 'repositories/watched_repository.dart';
import 'repositories/watched_shows_repository.dart';
import 'sync/link_migration.dart';

/// Dependency graph. Override any of these in tests (or `main`) to swap an
/// implementation — e.g. a fake [CatalogRepository] in a view-model test.

/// Loaded before `runApp` and provided via `ProviderScope.overrides`.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override sharedPreferencesProvider in ProviderScope'),
);

final htmlClientProvider = Provider<HtmlClient>((ref) {
  final client = HtmlClient();
  ref.onDispose(client.close);
  return client;
});

// Platform
final pipServiceProvider = Provider((ref) => PipService());

/// Screen stays on while a video plays.
final keepAwakeServiceProvider = Provider((ref) => KeepAwakeService());

/// Mac media keys (⏮ ⏯ ⏭) for the player.
final mediaKeysServiceProvider = Provider((ref) => MediaKeysService());

/// Whether the app is in the Picture-in-Picture window right now.
final inPipProvider = StreamProvider<bool>((ref) {
  final pip = ref.watch(pipServiceProvider);
  return pip.changes;
});

// Site (remote)
final catalogRepositoryProvider = Provider((ref) => CatalogRepository(ref.watch(htmlClientProvider)));
final titleRepositoryProvider = Provider((ref) => TitleRepository(ref.watch(htmlClientProvider)));
final streamRepositoryProvider = Provider((ref) => StreamRepository(ref.watch(htmlClientProvider)));
final dubRepositoryProvider = Provider((ref) => DubRepository(ref.watch(htmlClientProvider)));

// Account + cloud sync (Firebase project shared with the native apps)
final authRepositoryProvider = Provider((ref) => AuthRepository());
final authStateProvider = StreamProvider<User?>((ref) => ref.watch(authRepositoryProvider).authStateChanges());
final cloudSyncRepositoryProvider = Provider((ref) {
  final auth = ref.watch(authRepositoryProvider);
  return CloudSyncRepository(uid: () => auth.uid);
});

// User library (local, synced)
final favoritesRepositoryProvider = Provider(
  (ref) => FavoritesRepository(ref.watch(sharedPreferencesProvider), ref.watch(cloudSyncRepositoryProvider)),
);
final watchedRepositoryProvider = Provider(
  (ref) => WatchedRepository(ref.watch(sharedPreferencesProvider), ref.watch(cloudSyncRepositoryProvider)),
);
final progressRepositoryProvider = Provider(
  (ref) => ProgressRepository(ref.watch(sharedPreferencesProvider), ref.watch(cloudSyncRepositoryProvider)),
);
final notificationsRepositoryProvider = Provider(
  (ref) => NotificationsRepository(ref.watch(sharedPreferencesProvider), ref.watch(cloudSyncRepositoryProvider)),
);
final watchedShowsRepositoryProvider = Provider(
  (ref) => WatchedShowsRepository(ref.watch(sharedPreferencesProvider), ref.watch(cloudSyncRepositoryProvider)),
);

/// Re-keys saved links after a site-domain move.
final linkMigrationProvider = Provider(
  (ref) => LinkMigration(
    favorites: ref.watch(favoritesRepositoryProvider),
    watched: ref.watch(watchedRepositoryProvider),
    watchedShows: ref.watch(watchedShowsRepositoryProvider),
    progress: ref.watch(progressRepositoryProvider),
    notifications: ref.watch(notificationsRepositoryProvider),
  ),
);

/// Ticks whenever resume points change (player saves, clears, syncs), so
/// screens derived from them — Continue Watching — recompute.
final progressChangesProvider = StreamProvider<int>((ref) {
  var revision = 0;
  return ref.watch(progressRepositoryProvider).store.changes.map((_) => ++revision);
});
final settingsRepositoryProvider = Provider((ref) => SettingsRepository(ref.watch(sharedPreferencesProvider)));
final searchHistoryRepositoryProvider = Provider(
  (ref) => SearchHistoryRepository(ref.watch(sharedPreferencesProvider)),
);
