import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/catalog.dart';
import '../../domain/models.dart';

class ListingState {
  final List<MovieItem> items;
  final int page;
  final bool loading;
  final bool hasMore;
  final String? error;

  const ListingState({
    this.items = const [],
    this.page = 0,
    this.loading = false,
    this.hasMore = true,
    this.error,
  });

  ListingState copyWith({List<MovieItem>? items, int? page, bool? loading, bool? hasMore, String? Function()? error}) =>
      ListingState(
        items: items ?? this.items,
        page: page ?? this.page,
        loading: loading ?? this.loading,
        hasMore: hasMore ?? this.hasMore,
        error: error != null ? error() : this.error,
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

  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;
    state = state.copyWith(loading: true, error: () => null);
    try {
      final next = await ref.read(catalogRepositoryProvider).listing(source, state.page + 1);
      if (!ref.mounted) return;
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
      if (ref.mounted) state = state.copyWith(loading: false, error: () => 'Could not load ${source.title}.');
    }
  }
}

/// One paginator per listing, discarded when its screen closes.
final listingViewModelProvider =
    NotifierProvider.autoDispose.family<ListingViewModel, ListingState, ListingSource>(ListingViewModel.new);
