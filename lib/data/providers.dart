import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'network/html_client.dart';
import 'repositories/catalog_repository.dart';
import 'repositories/favorites_repository.dart';
import 'repositories/progress_repository.dart';
import 'repositories/search_history_repository.dart';
import 'repositories/stream_repository.dart';
import 'repositories/title_repository.dart';
import 'repositories/watched_repository.dart';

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

final catalogRepositoryProvider = Provider((ref) => CatalogRepository(ref.watch(htmlClientProvider)));
final titleRepositoryProvider = Provider((ref) => TitleRepository(ref.watch(htmlClientProvider)));
final streamRepositoryProvider = Provider((ref) => StreamRepository(ref.watch(htmlClientProvider)));

final favoritesRepositoryProvider = Provider((ref) => FavoritesRepository(ref.watch(sharedPreferencesProvider)));
final watchedRepositoryProvider = Provider((ref) => WatchedRepository(ref.watch(sharedPreferencesProvider)));
final progressRepositoryProvider = Provider((ref) => ProgressRepository(ref.watch(sharedPreferencesProvider)));
final searchHistoryRepositoryProvider =
    Provider((ref) => SearchHistoryRepository(ref.watch(sharedPreferencesProvider)));
