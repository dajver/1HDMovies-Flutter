import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../data/scraper.dart';
import '../models/models.dart';
import '../ui/ios_style.dart';
import '../widgets/movie_widgets.dart';
import 'favorites_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';

/// The dashboard (`DashboardView`).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<FeaturedItem> _featured = [];
  List<MovieItem> _top = [];
  List<MovieItem> _movies = [];
  List<MovieItem> _tvShows = [];
  final Map<String, List<MovieItem>> _genreRows = {};
  bool _homeLoading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _homeLoading = true;
      _failed = false;
    });
    // Every section loads independently so one broken page doesn't blank the rest.
    await Future.wait<void>([
      Scraper.home().then((h) {
        final seen = <String>{};
        _set(() {
          _featured = h.featured;
          _top = [
            for (final (_, items) in h.sections)
              for (final m in items)
                if (seen.add(m.link)) m,
          ];
        });
      }).catchError((_) {
        _set(() => _failed = true);
      }).whenComplete(() => _set(() => _homeLoading = false)),
      Scraper.listing(Scraper.movies, 1).then((v) => _set(() => _movies = v)).catchError((_) {}),
      Scraper.listing(Scraper.tvShows, 1).then((v) => _set(() => _tvShows = v)).catchError((_) {}),
      for (final g in Scraper.genres)
        Scraper.listing(Scraper.tag(g), 1).then((v) => _set(() => _genreRows[g.name] = v)).catchError((_) {}),
    ]);
  }

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final regular = Ios.isRegular(context);
    // Same content as the carousel, as poster cards that open details.
    final newReleases = [
      for (final f in _featured)
        MovieItem(
          name: f.name,
          thumbnail: f.backdrop,
          link: f.link,
          type: f.link.contains('/movie/') ? MediaType.movie : MediaType.tvShow,
          quality: f.info.split(' · ').first,
        ),
    ];

    Widget body;
    if (_failed && _featured.isEmpty && _movies.isEmpty) {
      body = ErrorRetry(message: 'Could not reach the site.', onRetry: _load);
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        color: Colors.white,
        backgroundColor: Ios.glass,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: _spaced([
            if (_homeLoading && _featured.isEmpty)
              SizedBox(height: regular ? 380 : 220, child: const Center(child: Spinner()))
            else
              FeaturedCarousel(
                items: _featured,
                onTap: (f) => pushIos(context, PlayerScreen(title: f.name, watchUrl: f.link)),
              ),
            MovieRow(title: 'New Releases', movies: newReleases),
            if (_homeLoading && _top.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Center(child: Spinner()))
            else ...[
              MovieRow(title: 'Top Movies', movies: _top.where((m) => m.type == MediaType.movie).toList()),
              MovieRow(title: 'Top TV Shows', movies: _top.where((m) => m.type == MediaType.tvShow).toList()),
            ],
            MovieRow(title: 'Movies', movies: _movies, onSeeAll: () => openListing(context, Scraper.movies)),
            MovieRow(title: 'TV Shows', movies: _tvShows, onSeeAll: () => openListing(context, Scraper.tvShows)),
            for (final g in Scraper.genres)
              MovieRow(
                title: g.name,
                movies: _genreRows[g.name] ?? const [],
                onSeeAll: () => openListing(context, Scraper.tag(g)),
              ),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: iosNavBar(context, title: '1HD Movies', actions: [
        BarIcon(
          icon: CupertinoIcons.search,
          tooltip: 'Search',
          onTap: () => pushIos(context, const SearchScreen()),
        ),
        BarIcon(
          icon: CupertinoIcons.heart_fill,
          color: Ios.red,
          tooltip: 'Favorites',
          onTap: () => pushIos(context, const FavoritesScreen()),
        ),
      ]),
      body: body,
    );
  }

  /// `LazyVStack(spacing: 16)` — skips empty rows so gaps don't stack up.
  List<Widget> _spaced(List<Widget> children) {
    final visible = children.where((w) => !(w is MovieRow && w.movies.isEmpty)).toList();
    return [
      for (var i = 0; i < visible.length; i++) ...[
        if (i > 0) const SizedBox(height: 16),
        visible[i],
      ],
    ];
  }
}

/// Paged backdrop carousel (`MostPopularCarouselView`) with dots underneath.
class FeaturedCarousel extends StatefulWidget {
  final List<FeaturedItem> items;
  final void Function(FeaturedItem) onTap;
  const FeaturedCarousel({super.key, required this.items, required this.onTap});

  @override
  State<FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<FeaturedCarousel> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final next = (_index + delta).clamp(0, widget.items.length - 1);
    _controller.animateToPage(next, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final regular = Ios.isRegular(context);
    final height = regular ? 380.0 : 220.0;
    return Column(
      children: [
        SizedBox(
          height: height,
          child: Stack(
            children: [
              PageView.builder(
                controller: _controller,
                itemCount: widget.items.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => _slide(widget.items[i], regular),
              ),
              // Desktop has no swipe — add arrows on wide layouts.
              if (regular) ...[
                if (_index > 0) _arrow(CupertinoIcons.chevron_left, Alignment.centerLeft, () => _go(-1)),
                if (_index < widget.items.length - 1)
                  _arrow(CupertinoIcons.chevron_right, Alignment.centerRight, () => _go(1)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.items.length; i++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _index ? Colors.white : Ios.grayA(0.5),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _arrow(IconData icon, Alignment alignment, VoidCallback onTap) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: GlassCircleButton(icon: icon, onTap: onTap),
      ),
    );
  }

  Widget _slide(FeaturedItem item, bool regular) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => widget.onTap(item),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(regular ? 16 : 12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(item.backdrop),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black.withValues(alpha: 0.8)],
                    ),
                  ),
                ),
                Positioned(
                  left: regular ? 24 : 16,
                  right: regular ? 24 : 16,
                  bottom: regular ? 24 : 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: (regular ? Ios.title2 : Ios.title3).copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(item.info.replaceAll(' · ', ', '),
                          style: (regular ? Ios.body : Ios.caption).copyWith(color: Ios.gray)),
                      if (item.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(item.description,
                            maxLines: regular ? 3 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: (regular ? Ios.body : Ios.caption)
                                .copyWith(color: Colors.white.withValues(alpha: 0.8))),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
