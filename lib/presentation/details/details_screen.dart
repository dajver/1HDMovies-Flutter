import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/deep_link.dart';
import '../../domain/models.dart';
import '../common/focusable.dart';
import '../common/ios_style.dart';
import '../common/library_notifiers.dart';
import '../common/movie_widgets.dart';
import '../common/navigation.dart';
import 'details_view_model.dart';
import 'details_widgets.dart';

/// `MovieDetailsView`: iPhone = vertical layout, iPad / desktop = poster beside
/// info. UI only — state lives in [detailsViewModelProvider].
class DetailsScreen extends ConsumerWidget {
  final String url;
  const DetailsScreen({super.key, required this.url});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = detailsViewModelProvider(url);
    final s = ref.watch(provider);
    final vm = ref.read(provider.notifier);
    final d = s.details;

    return Scaffold(
      appBar: iosNavBar(context, title: d?.name ?? '', actions: [
        if (d != null && DeepLink.shareUrl(url) != null) _ShareButton(details: d, url: DeepLink.shareUrl(url)!),
        if (d != null) _WatchedButton(link: d.link, onTap: vm.toggleWatched),
        if (d != null) _FavoriteButton(link: d.link, onTap: vm.toggleFavorite),
      ]),
      body: switch (s) {
        DetailsState(error: final error?) => ErrorRetry(message: error, onRetry: vm.load),
        DetailsState(details: final details?) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: _DetailsBody(details: details, state: s, vm: vm),
          ),
        _ => const Padding(
            padding: EdgeInsets.only(top: 100),
            child: Align(alignment: Alignment.topCenter, child: Spinner()),
          ),
      },
    );
  }
}

/// Shares our hosted link (opens the app when installed, else the website) —
/// never the 1hd URL itself, which can't open the app.
class _ShareButton extends StatelessWidget {
  final MovieDetails details;
  final Uri url;
  const _ShareButton({required this.details, required this.url});

  String get _message {
    final year = RegExp(r'\b(19|20)\d{2}\b').firstMatch(details.release)?.group(0) ?? '';
    final kind = details.type == MediaType.tvShow ? 'TV show' : 'movie';
    return year.isEmpty ? 'Check out this $kind: ${details.name}' : 'Check out this $kind: ${details.name} ($year)';
  }

  @override
  Widget build(BuildContext context) {
    return BarIcon(
      icon: CupertinoIcons.share,
      tooltip: 'Share',
      onTap: () {
        // iPad / Mac anchor the share sheet to the button.
        final box = context.findRenderObject() as RenderBox?;
        final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
        SharePlus.instance.share(ShareParams(
          text: '$_message\n$url',
          subject: details.name,
          title: details.name,
          sharePositionOrigin: origin,
        ));
      },
    );
  }
}

class _FavoriteButton extends ConsumerWidget {
  final String link;
  final VoidCallback onTap;
  const _FavoriteButton({required this.link, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fav = ref.watch(isFavoriteProvider(link));
    return BarIcon(
      icon: fav ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
      color: fav ? Ios.red : Colors.white,
      tooltip: fav ? 'Remove from Favorites' : 'Add to Favorites',
      onTap: onTap,
    );
  }
}

/// Show-level watched toggle (iOS toolbar eye).
class _WatchedButton extends ConsumerWidget {
  final String link;
  final VoidCallback onTap;
  const _WatchedButton({required this.link, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watched = ref.watch(isShowWatchedProvider(link));
    return BarIcon(
      icon: watched ? CupertinoIcons.eye_fill : CupertinoIcons.eye_slash,
      color: watched ? Ios.green : Colors.white,
      tooltip: watched ? 'Mark as Unwatched' : 'Mark as Watched',
      onTap: onTap,
    );
  }
}

class _DetailsBody extends ConsumerWidget {
  final MovieDetails details;
  final DetailsState state;
  final DetailsViewModel vm;
  const _DetailsBody({required this.details, required this.state, required this.vm});

  MovieDetails get d => details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watched = ref.watch(watchedProvider);
    return Ios.isRegular(context) ? _regular(context, watched) : _compact(context, watched);
  }

  // ---------------------------------------------------------------- layouts

  Widget _compact(BuildContext context, Set<String> watched) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(16, [
        Center(child: _poster(context, height: 200, width: 140, radius: 12)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _gap(8, _info(context, Ios.title2))),
        ),
        if (d.seasons.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _watchButton(context, expanded: true)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _trailerButton(expanded: true)),
        if (d.seasons.isNotEmpty) _seasonsSection(context, watched),
        if (d.related.isNotEmpty) MovieRow(title: 'You May Also Like', movies: d.related),
      ]),
    );
  }

  Widget _regular(BuildContext context, Set<String> watched) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(24, [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _poster(context, height: 400, width: 280, radius: 16),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _gap(12, [
                    ..._info(context, Ios.title),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 12, runSpacing: 12, children: [
                        if (d.seasons.isEmpty) _watchButton(context, expanded: false),
                        _trailerButton(expanded: false),
                      ]),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (d.seasons.isNotEmpty) _seasonsSection(context, watched),
        if (d.related.isNotEmpty) MovieRow(title: 'You May Also Like', movies: d.related),
      ]),
    );
  }

  // --------------------------------------------------------------- sections

  Widget _poster(BuildContext context, {required double height, required double width, required double radius}) {
    return IosFocusable(
      onTap: d.thumbnail.isEmpty
          ? null
          : () => Navigator.of(context).push(PageRouteBuilder(
                opaque: false,
                pageBuilder: (_, _, _) => FullScreenImage(url: d.thumbnail),
                transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
              )),
      builder: (_, highlighted) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 3),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(height: height, width: width, child: NetImage(d.thumbnail)),
        ),
      ),
    );
  }

  List<Widget> _info(BuildContext context, TextStyle titleStyle) => [
        Text(d.name, style: titleStyle),
        if (d.quality.isNotEmpty) QualityBadge(d.quality, large: true),
        if (d.description.isNotEmpty)
          Text(d.description, style: Ios.body.copyWith(color: Colors.white.withValues(alpha: 0.8))),
        _detailsSection(context),
      ];

  Widget _detailsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(6, [
        if (d.casts.isNotEmpty) _tagRow(context, 'Cast', d.casts),
        if (d.genres.isNotEmpty) _tagRow(context, 'Genre', d.genres),
        if (d.duration.isNotEmpty && d.duration != 'n/a') _detailRow('Duration', d.duration),
        if (d.countries.isNotEmpty) _tagRow(context, 'Country', d.countries),
        if (d.imdb.isNotEmpty) _detailRow('IMDB', d.imdb),
        if (d.years.isNotEmpty) _tagRow(context, 'Year', d.years),
        if (d.years.isEmpty && d.release.isNotEmpty) _detailRow('Release', d.release),
        if (d.productions.isNotEmpty) _tagRow(context, 'Production', d.productions),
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
  Widget _tagRow(BuildContext context, String label, List<TagRef> tags) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in tags)
                  IosFocusable(
                    onTap: () => AppRoutes.tag(context, t),
                    builder: (_, highlighted) => AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: highlighted ? 0.3 : 0.12),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 1.5),
                      ),
                      child: Text(t.name, style: Ios.caption),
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
    bool autofocus = false,
  }) {
    return IosFocusable(
      autofocus: autofocus,
      onTap: onTap,
      builder: (_, highlighted) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: highlighted ? Color.lerp(color, Colors.white, 0.15) : color,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 3),
        ),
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

  Widget _watchButton(BuildContext context, {required bool expanded}) => _bigButton(
        icon: CupertinoIcons.play_fill,
        text: 'Watch Now',
        color: Ios.red,
        expanded: expanded,
        autofocus: true, // remote: start on the main action
        onTap: () => AppRoutes.watch(context, title: d.name, url: d.link, thumbnail: d.thumbnail),
      );

  Widget _trailerButton({required bool expanded}) => _bigButton(
        icon: CupertinoIcons.play_rectangle_fill,
        text: 'Trailer',
        color: Colors.white.withValues(alpha: 0.15),
        expanded: expanded,
        onTap: () {
          final uri = vm.trailerUri();
          if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
        },
      );

  Widget _seasonsSection(BuildContext context, Set<String> watched) {
    final season = state.season!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _gap(8, [
        const SectionHeader(title: 'Seasons'),
        CenteredStrip(
          selected: state.selectedSeason,
          children: [
            for (var i = 0; i < d.seasons.length; i++)
              SeasonChip(
                text: d.seasons[i].title,
                selected: i == state.selectedSeason,
                autofocus: i == state.selectedSeason, // remote: start on the current season
                onTap: () => vm.selectSeason(i),
                onLongPress: () => _seasonMenu(context, d.seasons[i], watched),
              ),
          ],
        ),
        if (season.episodes.isNotEmpty) ...[
          const SectionHeader(title: 'Episodes'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < season.episodes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  EpisodeChip(
                    number: season.episodes[i].number,
                    name: season.episodes[i].name,
                    watched: watched.contains(season.episodes[i].link),
                    onTap: () => AppRoutes.watchEpisode(context, title: d.name, episodes: season.episodes, index: i),
                    onLongPress: () => _episodeMenu(context, season.episodes[i], watched),
                  ),
                ],
              ],
            ),
          ),
        ],
      ]),
    );
  }

  void _episodeMenu(BuildContext context, Episode e, Set<String> watched) {
    final isWatched = watched.contains(e.link);
    showIosActions(context, title: e.label, actions: [
      isWatched
          ? IosAction('Mark as Unwatched', () => vm.markEpisode(e, watched: false), destructive: true)
          : IosAction('Mark as Watched', () => vm.markEpisode(e, watched: true)),
    ]);
  }

  /// A partially watched season offers both.
  void _seasonMenu(BuildContext context, Season s, Set<String> watched) {
    final links = s.episodes.map((e) => e.link);
    showIosActions(context, title: s.title, actions: [
      if (links.any((l) => !watched.contains(l)))
        IosAction('Mark Season as Watched', () => vm.markSeason(s, watched: true)),
      if (links.any(watched.contains))
        IosAction('Mark Season as Unwatched', () => vm.markSeason(s, watched: false), destructive: true),
    ]);
  }

  List<Widget> _gap(double space, List<Widget> children) => [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: space),
          children[i],
        ],
      ];
}
