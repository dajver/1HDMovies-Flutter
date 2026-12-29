import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/catalog.dart';
import '../../domain/filter.dart';
import '../../domain/models.dart';

class ListingState {
  final List<MovieItem> items;
  final int page;
  final bool loading;
  final bool hasMore;
  final String? error;
  final FilterOptions filters;

  const ListingState({
    this.items = const [],
    this.page = 0,
    this.loading = false,
    this.hasMore = true,
    this.error,
    this.filters = const FilterOptions(),
  });

  /// Loaded everything and got nothing (e.g. a filter combination with no titles).
  bool get isEmptyResult => items.isEmpty && !loading && !hasMore && error == null;

  ListingState copyWith({List<MovieItem>? items, int? page, bool? loading, bool? hasMore, String? Function()? error}) =>
      ListingState(
        items: items ?? this.items,
        page: page ?? this.page,
        loading: loading ?? this.loading,
        hasMore: hasMore ?? this.hasMore,
        error: error != null ? error() : this.error,
        filters: filters,
      );
}

/// Infinite pagination over one [ListingSource] (`AllMoviesViewModel` etc.).
class ListingViewModel extends Notifier<ListingState> {
  ListingViewModel(this.source);
  final ListingSource source;

  @override
  ListingState build() {
    Future.microtask(loadMore);
    return const ListingState();
  }

  /// Filters exist for the two full catalogues (like iOS All Movies / All TV Shows).
  bool get supportsFilters => source.kind == ListingKind.movies || source.kind == ListingKind.tvShows;

  /// Applies new filters and restarts pagination from page 1.
  void setFilters(FilterOptions filters) {
    if (filters == state.filters) return;
    _generation++;
    state = ListingState(filters: filters);
    loadMore();
  }

  /// Bumped on every filter change so a slow page from the old filters is dropped.
  int _generation = 0;

  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;
    final generation = _generation;
    final filters = state.filters;
    state = state.copyWith(loading: true, error: () => null);
    try {
      final repo = ref.read(catalogRepositoryProvider);
      final page = state.page + 1;
      final next = supportsFilters && !filters.isEmpty
          ? await repo.filtered(filters, movies: source.kind == ListingKind.movies, page: page)
          : await repo.listing(source, page);
      if (!ref.mounted || generation != _generation) return;
      final known = state.items.map((m) => m.link).toSet();
      final fresh = next.where((m) => known.add(m.link)).toList();
      state = state.copyWith(
        items: [...state.items, ...fresh],
        page: state.page + 1,
        // The site serves the last page again past the end — stop when nothing new.
        hasMore: fresh.isNotEmpty,
        loading: false,
      );
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(loading: false, error: () => 'Could not load ${source.title}.');
      }
    }
  }
}

/// One paginator per listing, discarded when its screen closes.
final listingViewModelProvider = NotifierProvider.autoDispose.family<ListingViewModel, ListingState, ListingSource>(
  ListingViewModel.new,
);
