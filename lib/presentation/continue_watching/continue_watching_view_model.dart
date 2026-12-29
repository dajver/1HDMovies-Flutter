import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/favorites_repository.dart';
import '../../data/sync/synced_store.dart';
import '../../domain/models.dart';
import '../common/library_notifiers.dart';

sealed class ContinueWatchingItem {
  final String id;
  final String title;
  final String thumbnail;
  final DateTime lastWatchedAt;
  const ContinueWatchingItem(this.id, this.title, this.thumbnail, this.lastWatchedAt);
}

class ShowItem extends ContinueWatchingItem {
  final List<Episode> episodes;
  final int targetIndex;

  final bool isResume;

  const ShowItem(
    super.id,
    super.title,
    super.thumbnail,
    super.lastWatchedAt, {
    required this.episodes,
    required this.targetIndex,
    required this.isResume,
  });

  Episode get episode => episodes[targetIndex];

  int get remaining => episodes.length - targetIndex;
}

class MovieItemInProgress extends ContinueWatchingItem {
  const MovieItemInProgress(super.id, super.title, super.thumbnail, super.lastWatchedAt);
}

List<ContinueWatchingItem> buildContinueWatching({
  required List<FavoriteShow> favoriteShows,
  required Set<String> watchedEpisodes,
  required Map<String, DateTime> watchedDates,
  required Set<String> watchedShows,
  required bool Function(String link) isResumable,
  required List<SyncedRecord> inProgressMovies,
}) {
  final result = <ContinueWatchingItem>[];
  for (final show in favoriteShows) {
    if (watchedShows.contains(show.link) || show.episodes.isEmpty) continue;
    final eps = show.episodes;

    var furthest = -1;
    for (var i = 0; i < eps.length; i++) {
      if (watchedEpisodes.contains(eps[i].link)) furthest = i;
    }
    if (furthest < 0) continue;

    final int target;
    if (isResumable(eps[furthest].link)) {
      target = furthest;
    } else {
      target = furthest + 1;
      if (target >= eps.length) continue;
    }

    result.add(
      ShowItem(
        show.link,
        show.name,
        show.thumbnail,
        watchedDates[eps[furthest].link] ?? DateTime.fromMillisecondsSinceEpoch(0),
        episodes: eps,
        targetIndex: target,
        isResume: isResumable(eps[target].link),
      ),
    );
  }

  for (final r in inProgressMovies) {
    result.add(
      MovieItemInProgress(r.key, (r.data['title'] as String?) ?? '', (r.data['thumbnail'] as String?) ?? '', r.date),
    );
  }

  result.sort((a, b) => b.lastWatchedAt.compareTo(a.lastWatchedAt));
  return result;
}

class ContinueWatchingViewModel extends Notifier<List<ContinueWatchingItem>> {
  @override
  List<ContinueWatchingItem> build() {
    ref.watch(favoritesProvider);
    final watched = ref.watch(watchedProvider);
    final watchedShows = ref.watch(watchedShowsProvider);
    ref.watch(progressChangesProvider);

    final progress = ref.read(progressRepositoryProvider);
    return buildContinueWatching(
      favoriteShows: ref.read(favoritesRepositoryProvider).shows(),
      watchedEpisodes: watched,
      watchedDates: ref.read(watchedRepositoryProvider).watchedDates(),
      watchedShows: watchedShows,
      isResumable: (link) => progress.position(link) != null,
      inProgressMovies: progress.inProgressMovies(),
    );
  }

  Future<void> remove(ContinueWatchingItem item) async {
    final progress = ref.read(progressRepositoryProvider);
    switch (item) {
      case ShowItem():
        await ref.read(watchedShowsProvider.notifier).markWatched(item.id);
        await progress.clear(item.episode.link);
      case MovieItemInProgress():
        await progress.clear(item.id);
    }
  }
}

final continueWatchingProvider = NotifierProvider<ContinueWatchingViewModel, List<ContinueWatchingItem>>(
  ContinueWatchingViewModel.new,
);
