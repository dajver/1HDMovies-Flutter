import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/catalog.dart';
import '../common/ios_style.dart';
import '../common/movie_widgets.dart';
import 'filter_bar.dart';
import 'listing_view_model.dart';

/// `AllMoviesView` / `AllTvShowsView` / `GenreMoviesView`.
class ListingScreen extends ConsumerStatefulWidget {
  final ListingSource source;
  const ListingScreen({super.key, required this.source});

  @override
  ConsumerState<ListingScreen> createState() => _ListingScreenState();
}

class _ListingScreenState extends ConsumerState<ListingScreen> {
  final _scroll = ScrollController();

  ListingViewModel get _vm => ref.read(listingViewModelProvider(widget.source).notifier);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) _vm.loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(listingViewModelProvider(widget.source));

    // New filters → back to the top of the grid.
    ref.listen(listingViewModelProvider(widget.source).select((s) => s.filters), (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });

    // Tall (desktop) windows may not scroll yet after a page — keep filling.
    ref.listen(listingViewModelProvider(widget.source), (_, next) {
      if (next.loading || !next.hasMore || next.error != null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients && _scroll.position.maxScrollExtent == 0) _vm.loadMore();
      });
    });

    return Scaffold(
      appBar: iosNavBar(context, title: widget.source.title),
      body: Column(
        children: [
          if (_vm.supportsFilters)
            Align(
              alignment: Alignment.centerLeft,
              child: FilterBar(filters: s.filters, onChanged: _vm.setFilters),
            ),
          Expanded(
            child: s.items.isEmpty && s.error != null
                ? ErrorRetry(message: s.error!, onRetry: _vm.loadMore)
                : s.isEmptyResult
                ? Center(
                    child: Text('No results found', style: Ios.body.copyWith(color: Ios.gray)),
                  )
                : PosterGrid(
                    movies: s.items,
                    controller: _scroll,
                    footer: Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Center(
                        child: s.loading
                            ? const Spinner()
                            : s.error != null
                            ? TextButton(
                                onPressed: _vm.loadMore,
                                child: const Text('Retry', style: TextStyle(color: Ios.blue)),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
