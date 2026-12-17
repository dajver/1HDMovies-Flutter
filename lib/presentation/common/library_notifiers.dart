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

  Future<void> markWatched(String link) async {
    if (state.contains(link)) return;
    state = {...state, link};
    await ref.read(watchedRepositoryProvider).markWatched(link);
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
