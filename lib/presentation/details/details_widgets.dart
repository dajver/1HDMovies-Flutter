import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../common/ios_style.dart';
import '../common/movie_widgets.dart';

/// Horizontal chip strip that scrolls the selected chip to the center on
/// first layout (the iOS season strip's `scrollTo(anchor: .center)`).
class CenteredStrip extends StatefulWidget {
  final int selected;
  final List<Widget> children;
  const CenteredStrip({super.key, required this.selected, required this.children});

  @override
  State<CenteredStrip> createState() => _CenteredStripState();
}

class _CenteredStripState extends State<CenteredStrip> {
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
class EpisodeChip extends StatefulWidget {
  final String number;
  final String name;
  final bool watched;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const EpisodeChip({
    super.key,
    required this.number,
    required this.name,
    required this.watched,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<EpisodeChip> createState() => _EpisodeChipState();
}

class _EpisodeChipState extends State<EpisodeChip> {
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
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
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
class FullScreenImage extends StatelessWidget {
  final String url;
  const FullScreenImage({super.key, required this.url});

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
