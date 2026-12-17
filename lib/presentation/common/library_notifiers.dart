import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';

/// App-wide user library state. Screens `ref.watch` these and rebuild on change;
/// the notifiers persist through their repositories.

class FavoritesNotifier extends Notifier<List<MovieItem>> {
  @override
  List<MovieItem> build() => ref.watch(favoritesRepositoryProvider).load();

  bool contains(String link) => state.any((m) => m.link == link);

  Future<void> toggle(MovieDetails details) async {
    final repo = ref.read(favoritesRepositoryProvider);
    if (repo.contains(details.link)) {
      await repo.remove(details.link);
    } else {
      await repo.add(details);
    }
    state = repo.load();
  }

  /// Updates a favorite's stored name / poster / episodes from a freshly
  /// loaded page (no-op if it isn't a favorite or nothing changed).
  Future<void> refreshIfNeeded(MovieDetails details) async {
    if (await ref.read(favoritesRepositoryProvider).refreshIfNeeded(details)) reload();
  }

  /// Re-read after a sync changed the store underneath.
  void reload() => state = ref.read(favoritesRepositoryProvider).load();
}

final favoritesProvider = NotifierProvider<FavoritesNotifier, List<MovieItem>>(FavoritesNotifier.new);

/// `ref.watch(isFavoriteProvider(link))` rebuilds only when that title flips.
final isFavoriteProvider = Provider.family<bool, String>(
  (ref, link) => ref.watch(favoritesProvider).any((m) => m.link == link),
);

class WatchedNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => ref.watch(watchedRepositoryProvider).load();

  Future<void> markWatched(String link) => markAll([link]);

  Future<void> unmarkWatched(String link) => unmarkAll([link]);

  /// Only touches links that need changing (iOS "Mark season as watched").
  Future<void> markAll(Iterable<String> links) async {
    final todo = links.where((l) => !state.contains(l)).toList();
    if (todo.isEmpty) return;
    state = {...state, ...todo};
    final repo = ref.read(watchedRepositoryProvider);
    for (final l in todo) {
      await repo.markWatched(l);
    }
  }

  Future<void> unmarkAll(Iterable<String> links) async {
    final todo = links.where(state.contains).toList();
    if (todo.isEmpty) return;
    state = {...state}..removeAll(todo);
    final repo = ref.read(watchedRepositoryProvider);
    for (final l in todo) {
      await repo.unmarkWatched(l);
    }
  }

  void reload() => state = ref.read(watchedRepositoryProvider).load();
}

final watchedProvider = NotifierProvider<WatchedNotifier, Set<String>>(WatchedNotifier.new);

/// Show-level "watched" (whole show done).
class WatchedShowsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => ref.watch(watchedShowsRepositoryProvider).load();

  Future<void> markWatched(String showLink) async {
    state = {...state, showLink};
    await ref.read(watchedShowsRepositoryProvider).markWatched(showLink);
  }

  Future<void> toggle(String showLink) => state.contains(showLink) ? removeWatched(showLink) : markWatched(showLink);

  Future<void> removeWatched(String showLink) async {
    state = {...state}..remove(showLink);
    await ref.read(watchedShowsRepositoryProvider).removeWatched(showLink);
  }

  void reload() => state = ref.read(watchedShowsRepositoryProvider).load();
}

final watchedShowsProvider = NotifierProvider<WatchedShowsNotifier, Set<String>>(WatchedShowsNotifier.new);

/// Recent searches (max 20, newest first). Saving drops shorter prefixes of the
/// query ("aven" → "avengers").
class SearchHistoryNotifier extends Notifier<List<String>> {
  static const maxItems = 20;

  @override
  List<String> build() => ref.watch(searchHistoryRepositoryProvider).load();

  Future<void> save(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final lower = q.toLowerCase();
    state = [q, ...state.where((e) => !lower.startsWith(e.toLowerCase()))].take(maxItems).toList();
    await _persist();
  }

  Future<void> remove(String query) async {
    state = state.where((e) => e != query).toList();
    await _persist();
  }

  Future<void> clear() async {
    state = [];
    await _persist();
  }

  Future<void> _persist() => ref.read(searchHistoryRepositoryProvider).save(state);
}

final searchHistoryProvider = NotifierProvider<SearchHistoryNotifier, List<String>>(SearchHistoryNotifier.new);

/// `ref.watch(isShowWatchedProvider(link))` rebuilds only when that show flips.
final isShowWatchedProvider = Provider.family<bool, String>(
  (ref, link) => ref.watch(watchedShowsProvider).contains(link),
);

/// Favorites screen: favorites not marked show-level watched (those live in Watched).
final activeFavoritesProvider = Provider<List<MovieItem>>((ref) {
  final watched = ref.watch(watchedShowsProvider);
  return ref.watch(favoritesProvider).where((m) => !watched.contains(m.link)).toList();
});

/// Watched screen: favorites marked show-level watched.
final watchedFavoritesProvider = Provider<List<MovieItem>>((ref) {
  final watched = ref.watch(watchedShowsProvider);
  return ref.watch(favoritesProvider).where((m) => watched.contains(m.link)).toList();
});
