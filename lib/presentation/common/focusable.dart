import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Keys that "press" the focused item: the remote's OK, Enter, Space, gamepad A.
bool isActivateKey(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.space ||
    k == LogicalKeyboardKey.gameButtonA;

/// Decides when focus highlights show: after a remote / keyboard navigation
/// key (key navigation), not after touch or a mouse click.
///
/// Flutter's automatic highlight mode doesn't switch on Android TV D-pad
/// presses (it stays "touch"), so this watches input itself and sets
/// [FocusManager.highlightStrategy]; everything reading
/// [FocusManager.highlightMode] then follows. Call [ensureInitialized] once.
abstract final class InputModeTracker {
  static bool _installed = false;

  static final _navigationKeys = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.gameButtonA,
  };

  static void ensureInitialized() {
    if (_installed) return;
    _installed = true;
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent && _navigationKeys.contains(event.logicalKey)) {
        _set(FocusHighlightStrategy.alwaysTraditional);
      }
      return false; // observe only
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) _set(FocusHighlightStrategy.alwaysTouch);
    });
  }

  static void _set(FocusHighlightStrategy s) {
    if (FocusManager.instance.highlightStrategy != s) FocusManager.instance.highlightStrategy = s;
  }
}

/// The iOS app's `Focusable…` views for Flutter: anything you can tap can also
/// be reached with a TV remote / keyboard / gamepad and shows it.
///
/// - [builder] gets `highlighted` = focused (in key navigation) or hovered
///   (mouse). Touch never shows it, so phones look unchanged.
/// - OK / Enter / Space taps; holding OK for ~½ s is a long-press (so the
///   long-press menus work with a remote too).
/// - Focus moving onto it scrolls it into view (Flutter's default).
class IosFocusable extends StatefulWidget {
  final Widget Function(BuildContext context, bool highlighted) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final FocusNode? focusNode;

  const IosFocusable({
    super.key,
    required this.builder,
    this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.focusNode,
  });

  static const longPressAfter = Duration(milliseconds: 500);

  @override
  State<IosFocusable> createState() => _IosFocusableState();
}

class _IosFocusableState extends State<IosFocusable> {
  bool _focused = false;
  bool _hovered = false;
  Timer? _hold;
  bool _longPressed = false;

  bool get _keyNav => FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onModeChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onModeChange);
    _hold?.cancel();
    super.dispose();
  }

  void _onModeChange(FocusHighlightMode _) {
    if (mounted && _focused) setState(() {});
  }

  /// Keeps the focused item fully on screen. Arrow navigation already scrolls
  /// to it, but initial focus (autofocus) and programmatic focus don't.
  void _revealAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focused) return;
      const d = Duration(milliseconds: 200);
      // Each is a no-op when already visible on that side.
      Scrollable.ensureVisible(context, duration: d, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(context, duration: d, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!isActivateKey(e.logicalKey) || !_enabled) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _longPressed = false;
      _hold?.cancel();
      if (widget.onLongPress != null) {
        _hold = Timer(IosFocusable.longPressAfter, () {
          _longPressed = true;
          widget.onLongPress!();
        });
      }
    } else if (e is KeyUpEvent) {
      _hold?.cancel();
      if (!_longPressed) widget.onTap?.call();
      _longPressed = false;
    }
    return KeyEventResult.handled; // also swallows key repeats while held
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      canRequestFocus: _enabled,
      onFocusChange: (v) {
        setState(() => _focused = v);
        if (v && _keyNav) _revealAfterLayout();
      },
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onLongPress,
          child: widget.builder(context, (_focused && _keyNav) || _hovered),
        ),
      ),
    );
  }
}

/// A white focus ring around [child] while highlighted (toolbar icons, round
/// buttons, player controls).
class FocusRing extends StatelessWidget {
  final bool highlighted;
  final Widget child;
  final BorderRadius? radius;
  final bool circle;
  const FocusRing({super.key, required this.highlighted, required this.child, this.radius, this.circle = false});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : (radius ?? BorderRadius.circular(10)),
        color: highlighted ? Colors.white.withValues(alpha: 0.18) : Colors.transparent,
        border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 2),
      ),
      child: child,
    );
  }
}
