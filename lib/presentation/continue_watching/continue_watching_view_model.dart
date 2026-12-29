import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/favorites_repository.dart';
import '../../data/sync/synced_store.dart';
import '../../domain/models.dart';
import '../common/library_notifiers.dart';

/// One card of the Continue Watching row: a TV show (resume / next episode) or
/// a partially watched movie. Port of iOS `ContinueWatchingItem`.
sealed class ContinueWatchingItem {
  /// Show details link, or the movie's watch URL (same page on this site).
  final String id;
  final String title;
  final String thumbnail;
  final DateTime lastWatchedAt;
  const ContinueWatchingItem(this.id, this.title, this.thumbnail, this.lastWatchedAt);
}

class ShowItem extends ContinueWatchingItem {
  final List<Episode> episodes;
  final int targetIndex;

  /// Resuming the target episode (vs. starting it fresh as "next").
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

  /// Episodes left including the proposed one.
  int get remaining => episodes.length - targetIndex;
}

class MovieItemInProgress extends ContinueWatchingItem {
  const MovieItemInProgress(super.id, super.title, super.thumbnail, super.lastWatchedAt);
}

/// Builds the row (iOS `ContinueWatchingViewModel.refresh`):
/// - favorited shows that were started and aren't show-level watched, proposing
///   the episode after the **furthest** watched one (never an earlier season) —
///   or that same episode if it was abandoned mid-way (still resumable);
///   caught-up shows drop out;
/// - every partially watched movie (favorited or not);
/// - ordered by when each was last watched.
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
    if (furthest < 0) continue; // not started

    final int target;
    if (isResumable(eps[furthest].link)) {
      target = furthest;
    } else {
      target = furthest + 1;
      if (target >= eps.length) continue; // caught up / finished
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

/// `ContinueWatchingViewModel`: the row recomputes whenever favorites,
/// watched marks or resume points change.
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

  /// "Remove from Continue Watching": a show is marked show-level watched (it
  /// returns when a new season appears); a movie's resume point is cleared.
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
