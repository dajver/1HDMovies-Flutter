import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../common/focusable.dart';
import '../common/ios_style.dart';
import '../common/movie_widgets.dart';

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

  /// Remote / keyboard: the carousel is one focus stop — ← / → flip slides,
  /// OK plays the current one, ↑ / ↓ leave it. It takes the dashboard's
  /// first focus.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onMode);
    _controller.dispose();
    super.dispose();
  }

  void _onMode(FocusHighlightMode _) {
    if (mounted && _focused) setState(() {});
  }

  bool get _highlighted => _focused && FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowLeft && _index > 0) {
      _go(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight && _index < widget.items.length - 1) {
      _go(1);
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent && isActivateKey(k)) {
      widget.onTap(widget.items[_index]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
    return Focus(
      autofocus: true,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: _onKey,
      child: Column(
        children: [
          SizedBox(
            height: height,
            child: Stack(
              children: [
                PageView.builder(
                  controller: _controller,
                  itemCount: widget.items.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) =>
                      _slide(widget.items[i], regular, highlighted: _highlighted && i == _index),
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
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i == _index ? Colors.white : Ios.grayA(0.5)),
                ),
            ],
          ),
        ],
      ),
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

  Widget _slide(FeaturedItem item, bool regular, {required bool highlighted}) {
    final radius = BorderRadius.circular(regular ? 16 : 12);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 3),
        ),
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
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: (regular ? Ios.title2 : Ios.title3).copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.info.replaceAll(' · ', ', '),
                          style: (regular ? Ios.body : Ios.caption).copyWith(color: Ios.gray),
                        ),
                        if (item.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.description,
                            maxLines: regular ? 3 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: (regular ? Ios.body : Ios.caption).copyWith(
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
