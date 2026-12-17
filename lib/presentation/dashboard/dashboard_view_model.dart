import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/catalog.dart';
import '../../domain/models.dart';

class DashboardState {
  final List<FeaturedItem> featured;
  final List<MovieItem> movies;
  final List<MovieItem> tvShows;
  final Map<String, List<MovieItem>> genreRows;
  final bool homeLoading;
  final bool homeFailed;

  const DashboardState({
    this.featured = const [],
    this.movies = const [],
    this.tvShows = const [],
    this.genreRows = const {},
    this.homeLoading = true,
    this.homeFailed = false,
  });

  /// Carousel content as poster cards that open details.
  List<MovieItem> get newReleases => [
        for (final f in featured)
          MovieItem(
            name: f.name,
            thumbnail: f.backdrop,
            link: f.link,
            type: f.link.contains('/movie/') ? MediaType.movie : MediaType.tvShow,
            quality: f.info.split(' · ').first,
          ),
      ];


  /// Nothing to show and the home page failed → full-screen error.
  bool get isOffline => homeFailed && featured.isEmpty && movies.isEmpty;

  DashboardState copyWith({
    List<FeaturedItem>? featured,
    List<MovieItem>? movies,
    List<MovieItem>? tvShows,
    Map<String, List<MovieItem>>? genreRows,
    bool? homeLoading,
    bool? homeFailed,
  }) =>
      DashboardState(
        featured: featured ?? this.featured,
        movies: movies ?? this.movies,
        tvShows: tvShows ?? this.tvShows,
        genreRows: genreRows ?? this.genreRows,
        homeLoading: homeLoading ?? this.homeLoading,
        homeFailed: homeFailed ?? this.homeFailed,
      );
}

/// Loads every dashboard section independently, so one broken page doesn't
/// blank the rest (`DashboardViewModel.fetchAll` on iOS).
class DashboardViewModel extends Notifier<DashboardState> {
  @override
  DashboardState build() {
    Future.microtask(refresh);
    return const DashboardState();
  }

  Future<void> refresh() async {
    final repo = ref.read(catalogRepositoryProvider);
    state = state.copyWith(homeLoading: true, homeFailed: false);

    Future<void> section<T>(Future<T> load, DashboardState Function(T) apply, {void Function()? onError}) async {
      try {
        final value = await load;
        if (ref.mounted) state = apply(value);
      } catch (_) {
        if (ref.mounted) onError?.call();
      }
    }

    await Future.wait([
      // The home page feeds the carousel (and New Releases); its other rows
      // duplicate the Movies / TV Shows catalogues, so they aren't shown.
      section(repo.home(), (HomeContent h) => state.copyWith(featured: h.featured, homeLoading: false), onError: () => state = state.copyWith(homeLoading: false, homeFailed: true)),
      section(repo.listing(ListingSource.movies, 1), (v) => state.copyWith(movies: v)),
      section(repo.listing(ListingSource.tvShows, 1), (v) => state.copyWith(tvShows: v)),
      for (final g in dashboardGenres)
        section(repo.listing(ListingSource.tag(g), 1),
            (v) => state.copyWith(genreRows: {...state.genreRows, g.name: v})),
    ]);
  }
}

final dashboardViewModelProvider =
    NotifierProvider<DashboardViewModel, DashboardState>(DashboardViewModel.new);
