import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../common/library_notifiers.dart';

class DetailsState {
  final MovieDetails? details;
  final String? error;
  final int selectedSeason;

  const DetailsState({this.details, this.error, this.selectedSeason = 0});

  bool get isLoading => details == null && error == null;
  Season? get season => (details?.seasons.isEmpty ?? true) ? null : details!.seasons[selectedSeason];
}

/// `MovieDetailsViewModel`: one per details page.
class DetailsViewModel extends Notifier<DetailsState> {
  DetailsViewModel(this.url);
  final String url;

  @override
  DetailsState build() {
    Future.microtask(load);
    return const DetailsState();
  }

  Future<void> load() async {
    state = const DetailsState();
    try {
      final d = await ref.read(titleRepositoryProvider).details(url);
      if (!ref.mounted) return;
      state = DetailsState(details: d, selectedSeason: landingSeason(d.seasons, ref.read(watchedProvider)));
      // Keep a favorited title's saved copy (episode list!) current.
      await ref.read(favoritesProvider.notifier).refreshIfNeeded(d);
    } catch (_) {
      if (ref.mounted) state = const DetailsState(error: 'Could not load details.');
    }
  }

  void selectSeason(int index) =>
      state = DetailsState(details: state.details, selectedSeason: index);

  Future<void> toggleFavorite() async {
    final d = state.details;
    if (d != null) await ref.read(favoritesProvider.notifier).toggle(d);
  }

  Future<void> toggleWatched() async {
    final d = state.details;
    if (d != null) await ref.read(watchedShowsProvider.notifier).toggle(d.link);
  }

  // ---- manual episode marks (long-press on iOS) ----

  Future<void> markEpisode(Episode e, {required bool watched}) => watched
      ? ref.read(watchedProvider.notifier).markWatched(e.link)
      : ref.read(watchedProvider.notifier).unmarkWatched(e.link);

  Future<void> markSeason(Season s, {required bool watched}) {
    final links = s.episodes.map((e) => e.link);
    final notifier = ref.read(watchedProvider.notifier);
    return watched ? notifier.markAll(links) : notifier.unmarkAll(links);
  }

  /// The site has no trailers — a YouTube search for "`title` `year` trailer".
  Uri? trailerUri() {
    final d = state.details;
    if (d == null) return null;
    final year = d.years.isNotEmpty ? d.years.first.name : d.release;
    return Uri.https('www.youtube.com', '/results', {'search_query': '${d.name} $year trailer'.trim()});
  }

  /// Season to open on (iOS `currentWatchingSeason`): nothing watched → first;
  /// furthest-watched season has unwatched episodes → that season; it's fully
  /// watched → the next one.
  static int landingSeason(List<Season> seasons, Set<String> watched) {
    for (var s = seasons.length - 1; s >= 0; s--) {
      final eps = seasons[s].episodes;
      if (!eps.any((e) => watched.contains(e.link))) continue;
      final finished = eps.every((e) => watched.contains(e.link));
      return finished && s < seasons.length - 1 ? s + 1 : s;
    }
    return 0;
  }
}

final detailsViewModelProvider =
    NotifierProvider.autoDispose.family<DetailsViewModel, DetailsState, String>(DetailsViewModel.new);
