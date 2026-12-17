import 'package:material_ui/material_ui.dart';

import '../data/scraper.dart';
import '../models/models.dart';
import '../ui/ios_style.dart';
import '../widgets/movie_widgets.dart';

/// Infinite-scrolling grid for any paginated catalogue page
/// (`AllMoviesView` / `AllTvShowsView` / `GenreMoviesView`).
class ListingScreen extends StatefulWidget {
  final ListingSource source;
  const ListingScreen({super.key, required this.source});

  @override
  State<ListingScreen> createState() => _ListingScreenState();
}

class _ListingScreenState extends State<ListingScreen> {
  final _items = <MovieItem>[];
  final _seen = <String>{};
  final _scroll = ScrollController();
  int _page = 0;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) _loadMore();
    });
    _loadMore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = await Scraper.listing(widget.source, _page + 1);
      final fresh = next.where((m) => _seen.add(m.link)).toList();
      if (!mounted) return;
      setState(() {
        _page++;
        _items.addAll(fresh);
        // The site serves the last page again past the end — stop when nothing new.
        _hasMore = fresh.isNotEmpty;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load ${widget.source.title}.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    // Fill tall (desktop) windows that don't scroll yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.position.maxScrollExtent == 0) _loadMore();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: iosNavBar(context, title: widget.source.title),
      body: _items.isEmpty && _error != null
          ? ErrorRetry(message: _error!, onRetry: _loadMore)
          : PosterGrid(
              movies: _items,
              controller: _scroll,
              footer: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Center(
                  child: _loading
                      ? const Spinner()
                      : _error != null
                          ? TextButton(
                              onPressed: _loadMore, child: const Text('Retry', style: TextStyle(color: Ios.blue)))
                          : const SizedBox.shrink(),
                ),
              ),
            ),
    );
  }
}
