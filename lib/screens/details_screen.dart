import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/scraper.dart';
import '../data/storage.dart';
import '../models/models.dart';
import '../ui/ios_style.dart';
import '../widgets/movie_widgets.dart';
import 'player_screen.dart';

/// Movie / TV show details (`MovieDetailsView`): iPhone = vertical layout,
/// iPad / desktop = poster beside info.
class DetailsScreen extends StatefulWidget {
  final String url;
  const DetailsScreen({super.key, required this.url});

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  MovieDetails? _details;
  String? _error;
  int _season = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await Scraper.details(widget.url);
      if (!mounted) return;
      setState(() {
        _details = d;
        _season = _landingSeason(d.seasons);
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load details.');
    }
  }

  /// No episodes watched → first season; furthest-watched season still has
  /// unwatched episodes → that season; it's fully watched → the next one.
  int _landingSeason(List<Season> seasons) {
    final watched = WatchedStore.instance;
    for (var s = seasons.length - 1; s >= 0; s--) {
      final eps = seasons[s].episodes;
      if (!eps.any((e) => watched.isWatched(e.link))) continue;
      final finished = eps.every((e) => watched.isWatched(e.link));
      return finished && s < seasons.length - 1 ? s + 1 : s;
    }
    return 0;
  }

  void _play({List<Episode> episodes = const [], int index = 0}) {
    final d = _details!;
    pushIos(
      context,
      PlayerScreen(
        title: d.name,
        watchUrl: episodes.isEmpty ? d.link : episodes[index].link,
        episodes: episodes,
        episodeIndex: index,
      ),
    );
  }

  /// The site has no trailers — open a YouTube search instead (like iOS).
  void _openTrailer(MovieDetails d) {
    final year = d.years.isNotEmpty ? d.years.first.name : d.release;
    final query = '${d.name} $year trailer'.trim();
    launchUrl(Uri.https('www.youtube.com', '/results', {'search_query': query}),
        mode: LaunchMode.externalApplication);
  }

  void _showPoster(String url) {
    Navigator.of(context).push(PageRouteBuilder(
      opaque: false,
      pageBuilder: (_, _, _) => _FullScreenImage(url: url),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final d = _details;
    return Scaffold(
      appBar: iosNavBar(context, title: d?.name ?? '', actions: [
        if (d != null)
          ListenableBuilder(
            listenable: FavoritesStore.instance,
            builder: (_, _) {
              final fav = FavoritesStore.instance.contains(d.link);
              return BarIcon(
                icon: fav ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                color: fav ? Ios.red : Colors.white,
                tooltip: fav ? 'Remove from Favorites' : 'Add to Favorites',
                onTap: () => FavoritesStore.instance.toggle(d.toItem()),
              );
            },
          ),
      ]),
      body: d == null
          ? (_error != null
              ? ErrorRetry(message: _error!, onRetry: _load)
              : const Padding(padding: EdgeInsets.only(top: 100), child: Align(alignment: Alignment.topCenter, child: Spinner())))
          : ListenableBuilder(
              listenable: WatchedStore.instance,
              builder: (context, _) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Ios.isRegular(context) ? _regularLayout(d) : _compactLayout(d),
              ),
            ),
    );
  }

  // ---------------------------------------------------------------- layouts

  Widget _compactLayout(MovieDetails d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(16, [
        Center(child: _poster(d, height: 200, width: 140, radius: 12)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _gap(8, _info(d, Ios.title2)),
          ),
        ),
        if (d.seasons.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _watchButton(d, expanded: true)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _trailerButton(d, expanded: true)),
        if (d.seasons.isNotEmpty) _seasonsSection(d),
        if (d.related.isNotEmpty) MovieRow(title: 'You May Also Like', movies: d.related),
      ]),
    );
  }

  Widget _regularLayout(MovieDetails d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(24, [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _poster(d, height: 400, width: 280, radius: 16),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _gap(12, [
                    ..._info(d, Ios.title),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 12, runSpacing: 12, children: [
                        if (d.seasons.isEmpty) _watchButton(d, expanded: false),
                        _trailerButton(d, expanded: false),
                      ]),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (d.seasons.isNotEmpty) _seasonsSection(d),
        if (d.related.isNotEmpty) MovieRow(title: 'You May Also Like', movies: d.related),
      ]),
    );
  }

  // --------------------------------------------------------------- sections

  Widget _poster(MovieDetails d, {required double height, required double width, required double radius}) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: d.thumbnail.isEmpty ? null : () => _showPoster(d.thumbnail),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(height: height, width: width, child: NetImage(d.thumbnail)),
        ),
      ),
    );
  }

  List<Widget> _info(MovieDetails d, TextStyle titleStyle) => [
        Text(d.name, style: titleStyle),
        if (d.quality.isNotEmpty) QualityBadge(d.quality, large: true),
        if (d.description.isNotEmpty)
          Text(d.description, style: Ios.body.copyWith(color: Colors.white.withValues(alpha: 0.8))),
        _detailsSection(d),
      ];

  Widget _detailsSection(MovieDetails d) {
    final yearLine = d.years.isEmpty && d.release.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(6, [
        if (d.casts.isNotEmpty) _tagRow('Cast', d.casts),
        if (d.genres.isNotEmpty) _tagRow('Genre', d.genres),
        if (d.duration.isNotEmpty && d.duration != 'n/a') _detailRow('Duration', d.duration),
        if (d.countries.isNotEmpty) _tagRow('Country', d.countries),
        if (d.imdb.isNotEmpty) _detailRow('IMDB', d.imdb),
        if (d.years.isNotEmpty) _tagRow('Year', d.years),
        if (yearLine) _detailRow('Release', d.release),
        if (d.productions.isNotEmpty) _tagRow('Production', d.productions),
      ]),
    );
  }

  Widget _label(String label) => SizedBox(
        width: 80,
        child: Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Text('$label:', style: Ios.caption.copyWith(color: Ios.gray)),
        ),
      );

  Widget _detailRow(String label, String value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_label(label), Expanded(child: Text(value, style: Ios.caption))],
      );

  /// Clickable capsule chips; each opens its listing.
  Widget _tagRow(String label, List<TagRef> tags) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in tags)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => openListing(context, Scraper.tag(t)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(t.name, style: Ios.caption),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );

  Widget _bigButton({
    required IconData icon,
    required String text,
    required Color color,
    required bool expanded,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: expanded ? double.infinity : null,
          padding: expanded
              ? const EdgeInsets.symmetric(vertical: 16)
              : const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
          child: Row(
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Text(text, style: Ios.headline),
            ],
          ),
        ),
      ),
    );
  }

  Widget _watchButton(MovieDetails d, {required bool expanded}) => _bigButton(
        icon: CupertinoIcons.play_fill,
        text: 'Watch Now',
        color: Ios.red,
        expanded: expanded,
        onTap: () => _play(),
      );

  Widget _trailerButton(MovieDetails d, {required bool expanded}) => _bigButton(
        icon: CupertinoIcons.play_rectangle_fill,
        text: 'Trailer',
        color: Colors.white.withValues(alpha: 0.15),
        expanded: expanded,
        onTap: () => _openTrailer(d),
      );

  Widget _seasonsSection(MovieDetails d) {
    final season = d.seasons[_season];
    final watched = WatchedStore.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(8, [
        const SectionHeader(title: 'Seasons'),
        _CenteredStrip(
          selected: _season,
          children: [
            for (var i = 0; i < d.seasons.length; i++)
              SeasonChip(
                text: d.seasons[i].title,
                selected: i == _season,
                onTap: () => setState(() => _season = i),
              ),
          ],
        ),
        if (season.episodes.isNotEmpty) ...[
          const SectionHeader(title: 'Episodes'),
          // Chips size themselves (number + optional name line).
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < season.episodes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _EpisodeChip(
                    number: season.episodes[i].number,
                    name: season.episodes[i].name,
                    watched: watched.isWatched(season.episodes[i].link),
                    onTap: () => _play(episodes: season.episodes, index: i),
                  ),
                ],
              ],
            ),
          ),
        ],
      ]),
    );
  }

  List<Widget> _gap(double space, List<Widget> children) => [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: space),
          children[i],
        ],
      ];
}

/// Horizontal chip strip that scrolls the selected chip to the center on
/// first layout (the iOS season strip's `scrollTo(anchor: .center)`).
class _CenteredStrip extends StatefulWidget {
  final int selected;
  final List<Widget> children;
  const _CenteredStrip({required this.selected, required this.children});

  @override
  State<_CenteredStrip> createState() => _CenteredStripState();
}

class _CenteredStripState extends State<_CenteredStrip> {
  late final List<GlobalKey> _keys = List.generate(widget.children.length, (_) => GlobalKey());
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Scroll only this strip (Scrollable.ensureVisible would also move the page).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _keys[widget.selected].currentContext?.findRenderObject() as RenderBox?;
      final strip = context.findRenderObject() as RenderBox?;
      if (chip == null || strip == null || !_scroll.hasClients) return;
      final chipCenter = chip.localToGlobal(chip.size.center(Offset.zero), ancestor: strip).dx + _scroll.offset;
      final target = (chipCenter - strip.size.width / 2).clamp(0.0, _scroll.position.maxScrollExtent);
      _scroll.jumpTo(target);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (var i = 0; i < widget.children.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            KeyedSubtree(key: _keys[i], child: widget.children[i]),
          ],
        ],
      ),
    );
  }
}

/// `FocusableEpisodeChip`: number + name, green check and dimmed when watched.
class _EpisodeChip extends StatefulWidget {
  final String number;
  final String name;
  final bool watched;
  final VoidCallback onTap;
  const _EpisodeChip({required this.number, required this.name, required this.watched, required this.onTap});

  @override
  State<_EpisodeChip> createState() => _EpisodeChipState();
}

class _EpisodeChipState extends State<_EpisodeChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = _hover ? Ios.grayA(0.8) : (widget.watched ? Ios.green.withValues(alpha: 0.18) : Ios.grayA(0.5));
    final border = _hover ? Colors.white : (widget.watched ? Ios.green.withValues(alpha: 0.6) : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border, width: 2),
          ),
          child: Opacity(
            opacity: widget.watched && !_hover ? 0.6 : 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.watched) ...[
                      const Icon(CupertinoIcons.checkmark_circle_fill, color: Ios.green, size: 12),
                      const SizedBox(width: 4),
                    ],
                    Text(widget.number, style: Ios.subheadline.copyWith(fontWeight: FontWeight.bold)),
                  ],
                ),
                if (widget.name.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(widget.name, style: Ios.caption2, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap-to-dismiss, pinch-to-zoom poster (`FullScreenImageView`).
class _FullScreenImage extends StatelessWidget {
  final String url;
  const _FullScreenImage({required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: InteractiveViewer(
                maxScale: 4,
                child: Center(child: NetImage(url.replaceAll('/w185/', '/original/'), fit: BoxFit.contain)),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: GlassCircleButton(icon: CupertinoIcons.xmark, onTap: () => Navigator.of(context).pop()),
            ),
          ),
        ],
      ),
    );
  }
}
