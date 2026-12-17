import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/ios_style.dart';
import '../common/movie_widgets.dart';
import '../common/navigation.dart';
import 'continue_watching_view_model.dart';

/// "Continue Watching" dashboard row (hidden when empty).
class ContinueWatchingRow extends ConsumerWidget {
  const ContinueWatchingRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(continueWatchingProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final w = Ios.cardWidth(context);
    final h = Ios.cardHeight(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Continue Watching'),
        const SizedBox(height: 8),
        SizedBox(
          height: h + 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(width: Ios.isRegular(context) ? 16 : 12),
            itemBuilder: (_, i) => ContinueWatchingCard(item: items[i], width: w, height: h),
          ),
        ),
      ],
    );
  }
}

class ContinueWatchingCard extends ConsumerStatefulWidget {
  final ContinueWatchingItem item;
  final double width;
  final double height;
  const ContinueWatchingCard({super.key, required this.item, required this.width, required this.height});

  @override
  ConsumerState<ContinueWatchingCard> createState() => _ContinueWatchingCardState();
}

class _ContinueWatchingCardState extends ConsumerState<ContinueWatchingCard> {
  bool _hover = false;

  ContinueWatchingItem get item => widget.item;

  void _play() => switch (item) {
        ShowItem s => AppRoutes.watchEpisode(context, title: s.title, episodes: s.episodes, index: s.targetIndex),
        MovieItemInProgress m => AppRoutes.watch(context, title: m.title, url: m.id, thumbnail: m.thumbnail),
      };

  /// iOS context menu: Open TV Show / Open Movie, Remove from Continue Watching.
  void _showMenu() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(item.title),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              AppRoutes.details(context, item.id);
            },
            child: Text(item is ShowItem ? 'Open TV Show' : 'Open Movie'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(continueWatchingProvider.notifier).remove(item);
            },
            child: const Text('Remove from Continue Watching'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
  }

  String get _subtitle {
    final it = item;
    if (it is! ShowItem) return 'Resume movie';
    final parts = [it.episode.number, it.episode.name].where((p) => p.isNotEmpty);
    if (parts.isEmpty) return it.isResume ? 'Resume' : 'Up next';
    return '${it.isResume ? 'Resume: ' : 'Next: '}${parts.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final it = item;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _play,
        onLongPress: _showMenu,
        onSecondaryTap: _showMenu,
        child: SizedBox(
          width: widget.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: widget.height,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _hover ? Colors.white : Colors.transparent, width: 3),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(it.thumbnail),
                      if (_hover) const ColoredBox(color: Color(0x26FFFFFF)),
                      Center(
                        child: Icon(
                          CupertinoIcons.play_circle_fill,
                          size: 40,
                          color: Colors.white.withValues(alpha: 0.9),
                          shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
                        ),
                      ),
                      if (it is ShowItem && it.remaining > 0)
                        Positioned(
                          left: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text('${it.remaining} left',
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(it.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Ios.caption.copyWith(fontWeight: FontWeight.w600)),
              Text(_subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Ios.caption2.copyWith(color: Colors.white.withValues(alpha: 0.7))),
            ],
          ),
        ),
      ),
    );
  }
}
