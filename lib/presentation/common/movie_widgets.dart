import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import 'ios_style.dart';
import 'navigation.dart';

/// SwiftUI `AsyncImage`: spinner while loading, gray box on failure.
class NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final failed = ColoredBox(color: Ios.grayA(0.3));
    if (url.isEmpty) return failed;
    return Image.network(
      url,
      fit: fit,
      errorBuilder: (_, _, _) => failed,
      loadingBuilder: (_, child, progress) => progress == null
          ? child
          : ColoredBox(color: Ios.grayA(0.2), child: const Center(child: Spinner(radius: 9))),
    );
  }
}

/// Poster card (`MovieCardView`): 8pt corners, red quality badge, two-line
/// caption title and gray year / "SS 2 / EPS 8" line. White ring on hover.
class MovieCard extends StatefulWidget {
  final MovieItem movie;
  final double? width;
  final double height;
  final VoidCallback? onTap;
  const MovieCard({super.key, required this.movie, required this.height, this.width, this.onTap});

  @override
  State<MovieCard> createState() => _MovieCardState();
}

class _MovieCardState extends State<MovieCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.movie;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap ?? () => AppRoutes.details(context, m.link),
        child: SizedBox(
          width: widget.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: widget.height,
                width: double.infinity,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _hover ? Colors.white : Colors.transparent, width: 2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (m.thumbnail.isEmpty)
                        ColoredBox(
                          color: Ios.grayA(0.3),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(m.name, style: Ios.caption, textAlign: TextAlign.center),
                            ),
                          ),
                        )
                      else
                        NetImage(m.thumbnail),
                      if (m.quality.isNotEmpty) Positioned(top: 6, left: 6, child: QualityBadge(m.quality)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(m.name, style: Ios.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (m.info.isNotEmpty)
                Text(m.info,
                    style: Ios.caption2.copyWith(color: Ios.gray), maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

class QualityBadge extends StatelessWidget {
  final String text;
  final bool large;
  const QualityBadge(this.text, {super.key, this.large = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: large
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: Ios.red, borderRadius: BorderRadius.circular(4)),
      child: Text(text, style: (large ? Ios.caption : Ios.caption2).copyWith(fontWeight: FontWeight.bold)),
    );
  }
}

/// Header + horizontally scrolling cards (dashboard `movieRow`).
class MovieRow extends StatelessWidget {
  final String title;
  final List<MovieItem> movies;
  final VoidCallback? onSeeAll;
  const MovieRow({super.key, required this.title, required this.movies, this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    if (movies.isEmpty) return const SizedBox.shrink();
    final w = Ios.cardWidth(context);
    final h = Ios.cardHeight(context);
    final gap = Ios.isRegular(context) ? 16.0 : 12.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title, onSeeAll: onSeeAll),
        const SizedBox(height: 8),
        SizedBox(
          height: h + Ios.cardTextHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: movies.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (_, i) => MovieCard(movie: movies[i], width: w, height: h),
          ),
        ),
      ],
    );
  }
}

/// 3-column (6 on wide screens) poster grid used by listings, search, favorites.
class PosterGrid extends StatelessWidget {
  final List<MovieItem> movies;
  final ScrollController? controller;
  final Widget? footer;
  final void Function(MovieItem)? onOpen;
  const PosterGrid({super.key, required this.movies, this.controller, this.footer, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final w = Ios.gridCardWidth(context);
    final h = Ios.gridCardHeight(context);
    final gap = Ios.gridSpacing(context);
    return LayoutBuilder(builder: (context, constraints) {
      // As many fixed-width columns as fit; the leftover goes to the right edge
      // so cards keep their size (and left alignment) while the window resizes.
      const side = 16.0;
      final columns = ((constraints.maxWidth - 2 * side + gap) / (w + gap)).floor().clamp(1, 100);
      final rightPad = constraints.maxWidth - side - (columns * w + (columns - 1) * gap);
      return _grid(context, columns: columns, height: h, gap: gap, padding: EdgeInsets.fromLTRB(side, 16, rightPad.clamp(side, double.infinity), 16));
    });
  }

  Widget _grid(BuildContext context, {required int columns, required double height, required double gap, required EdgeInsets padding}) {
    final h = height;
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 16,
              mainAxisExtent: h + Ios.cardTextHeight(context),
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => MovieCard(
                movie: movies[i],
                height: h,
                onTap: onOpen == null
                    ? null
                    : () {
                        onOpen!(movies[i]);
                        AppRoutes.details(context, movies[i].link);
                      },
              ),
              childCount: movies.length,
            ),
          ),
        ),
        if (footer != null) SliverToBoxAdapter(child: footer),
      ],
    );
  }
}

class ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 50, color: Ios.gray),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: Ios.body.copyWith(color: Ios.gray)),
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Retry', style: TextStyle(color: Ios.blue))),
          ],
        ),
      ),
    );
  }
}
