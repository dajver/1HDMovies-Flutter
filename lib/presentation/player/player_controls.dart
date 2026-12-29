import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show Player;

import '../common/ios_style.dart';
import '../common/focusable.dart';
import 'player_view_model.dart';

/// One row of a picker panel (Subtitles / Speed / Server / Audio).
class _PickerItem {
  final String title;
  final bool selected;
  final VoidCallback onTap;
  const _PickerItem(this.title, this.selected, this.onTap);
}

/// The iOS app's custom player controls (`CustomPlayerViewController`):
/// ✕ + title on top; ⏮ ⏯ ⏭ in the centre (spinner while buffering); ↺10 / ↻10
/// pinned to the screen edges; seek bar + Subtitles / Speed / Server / Audio at
/// the bottom, each opening a picker panel. Double-tap the left / right 40% to
/// seek ±10 s. Auto-hides after 4 s while playing; hover reveals on desktop.
/// Keys: Space, ← / →, Esc. Everything is 1.6× on wide screens (iPad sizing).
class IosPlayerControls extends StatefulWidget {
  final PlayerState state;
  final PlayerViewModel vm;
  final VoidCallback onClose;
  const IosPlayerControls({super.key, required this.state, required this.vm, required this.onClose});

  @override
  State<IosPlayerControls> createState() => _IosPlayerControlsState();
}

class _IosPlayerControlsState extends State<IosPlayerControls> {
  static const _hideAfter = Duration(seconds: 4);

  /// The controls' root: has focus while the controls are hidden (← / → seek).
  final _focus = FocusNode();

  /// Play / pause — focused when the controls appear from the remote.
  final _playFocus = FocusNode();
  final List<StreamSubscription> _subs = [];
  Player? _player;

  bool _visible = true;
  Timer? _hideTimer;
  bool _playing = false;
  bool _buffering = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  /// The seek bar has remote focus.
  bool _seekFocused = false;

  /// Slider value while the user drags (seconds); null otherwise.
  double? _dragging;

  ({String title, List<_PickerItem> items})? _panel;

  /// "−10s" / "+10s" bubble: which side, and a key to restart its animation.
  ({bool forward, int key})? _seekBubble;
  int _bubbleKey = 0;
  Offset? _doubleTapAt;

  PlayerViewModel get vm => widget.vm;
  PlayerState get s => widget.state;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(IosPlayerControls old) {
    super.didUpdateWidget(old);
    if (vm.player != _player) _attach();
  }

  /// (Re)subscribes when the view model swaps players (audio / server switch).
  void _attach() {
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    _player = vm.player;
    final p = _player;
    if (p == null) return;
    _playing = p.state.playing;
    _buffering = p.state.buffering || p.state.duration == Duration.zero;
    _position = p.state.position;
    _duration = p.state.duration;
    _subs.addAll([
      p.stream.playing.listen((v) {
        setState(() => _playing = v);
        if (v) _scheduleHide();
      }),
      p.stream.buffering.listen((v) => setState(() => _buffering = v)),
      p.stream.position.listen((v) {
        if (_dragging == null) setState(() => _position = v);
      }),
      p.stream.duration.listen(
        (v) => setState(() {
          _duration = v;
          if (v > Duration.zero) _buffering = p.state.buffering;
        }),
      ),
    ]);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    _focus.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  // --------------------------------------------------------------- visibility

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideAfter, () {
      if (!mounted || _dragging != null || _panel != null || !_playing) return;
      // Keep the PiP spinner in view until the floating window shows.
      if (vm.pipStarting) return _scheduleHide();
      setState(() => _visible = false);
      // Buttons are invisible now: the root takes focus so ← / → seek again.
      if (_focus.hasFocus && !_focus.hasPrimaryFocus) _focus.requestFocus();
    });
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _toggleVisible() {
    setState(() => _visible = !_visible);
    if (_visible) _scheduleHide();
  }

  // ------------------------------------------------------------------ actions

  void _seek(int seconds) {
    vm.seekBy(Duration(seconds: seconds));
    _show();
  }

  void _onDoubleTap(double width) {
    final at = _doubleTapAt;
    if (at == null || _panel != null || width <= 0) return;
    final forward = at.dx > width * 0.6;
    if (!forward && at.dx >= width * 0.4) return; // middle reserved
    vm.seekBy(Duration(seconds: forward ? 10 : -10));
    setState(() => _seekBubble = (forward: forward, key: ++_bubbleKey));
  }

  void _openPanel(String title, List<_PickerItem> items) {
    // Release the button that opened it, so the panel's current choice can
    // take focus (autofocus only applies when nothing in the scope has it).
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _panel = (title: title, items: items));
  }

  void _closePanel() {
    setState(() => _panel = null);
    _scheduleHide();
  }

  /// Remote / keyboard:
  /// - controls hidden: ← / → seek ±10 s; OK / ↑ / ↓ show them (focus on
  ///   play / pause);
  /// - controls visible: arrows move between buttons (Flutter's directional
  ///   focus), OK presses the highlighted one;
  /// - Space plays / pauses, Esc closes a panel or the player (Back does the
  ///   same through [PopScope]).
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (e is KeyDownEvent) _panel != null ? _closePanel() : widget.onClose();
      return KeyEventResult.handled;
    }
    if (_panel != null) return KeyEventResult.ignored; // the panel's rows take the arrows
    if (k == LogicalKeyboardKey.space && e is KeyDownEvent && !_playFocus.hasFocus) {
      vm.togglePlay();
      _show();
      return KeyEventResult.handled;
    }
    if (!_visible) {
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
        _seek(k == LogicalKeyboardKey.arrowLeft ? -10 : 10);
        setState(() => _visible = false); // seeking with the remote keeps the picture clear
        return KeyEventResult.handled;
      }
      if (e is KeyDownEvent &&
          (isActivateKey(k) || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown)) {
        _show();
        WidgetsBinding.instance.addPostFrameCallback((_) => _playFocus.requestFocus());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // Visible: keep them up while navigating; arrows / OK reach the buttons.
    _scheduleHide();
    if (_focus.hasPrimaryFocus && e is KeyDownEvent) {
      // Nothing inside focused yet: start on play / pause.
      _playFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // --------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final scale = Ios.isRegular(context) ? 1.6 : 1.0;
    double sc(double v) => v * scale;

    return PopScope(
      canPop: _panel == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePanel();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: LayoutBuilder(
          builder: (context, box) => MouseRegion(
            onHover: (_) => _show(),
            // The pointer hides with the controls (desktop) so it doesn't sit on
            // the picture; moving the mouse brings both back.
            cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleVisible,
              onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
              onDoubleTap: () => _onDoubleTap(box.maxWidth),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: !_visible,
                      child: AnimatedOpacity(
                        opacity: _visible ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: _controls(context, sc, landscape: box.maxWidth > box.maxHeight),
                      ),
                    ),
                  ),
                  // Spinner stays visible even when the controls are hidden.
                  if (_buffering && !_visible) const Center(child: Spinner(radius: 18)),
                  if (_seekBubble != null) _bubble(sc),
                  if (_panel != null) _panelView(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, double Function(double) sc, {required bool landscape}) {
    final hasEpisodes = vm.isShow && vm.episodesCount > 1;
    return SafeArea(
      child: Stack(
        children: [
          // Top bar: ✕ · title
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 44,
            child: Stack(
              children: [
                Positioned(
                  left: 8,
                  top: 0,
                  bottom: 0,
                  child: _icon(CupertinoIcons.xmark, 18, widget.onClose, tooltip: 'Close'),
                ),
                // PiP on the trailing side, like iOS.
                if (vm.pipSupported)
                  Positioned(
                    right: 8,
                    top: 0,
                    bottom: 0,
                    child: vm.pipStarting
                        // Opening the floating window takes a moment: show it's on its way.
                        ? const SizedBox(width: 46, height: 46, child: Center(child: Spinner(radius: 10)))
                        : _icon(Icons.picture_in_picture_alt_rounded, 20, vm.enterPip, tooltip: 'Picture in Picture'),
                  ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 60),
                    child: Text(
                      vm.barTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Centre: ⏮ ⏯ ⏭
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasEpisodes)
                  _icon(CupertinoIcons.backward_end_fill, sc(24), vm.hasPrevious ? vm.previousEpisode : null),
                if (hasEpisodes) SizedBox(width: sc(56)),
                SizedBox(
                  width: sc(64),
                  height: sc(64),
                  // One focusable slot: the spinner sits in it while buffering, so
                  // remote focus on play / pause isn't lost.
                  child: IosFocusable(
                    focusNode: _playFocus,
                    onTap: () {
                      vm.togglePlay();
                      _show();
                    },
                    builder: (_, highlighted) => FocusRing(
                      highlighted: highlighted,
                      circle: true,
                      child: Center(
                        child: _buffering
                            ? Spinner(radius: sc(14))
                            : Icon(
                                _playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                                size: sc(38),
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ),
                if (hasEpisodes) SizedBox(width: sc(56)),
                if (hasEpisodes) _icon(CupertinoIcons.forward_end_fill, sc(24), vm.hasNext ? vm.nextEpisode : null),
              ],
            ),
          ),
          // ↺10 / ↻10 pinned to the edges
          Positioned(
            left: sc(28),
            top: 0,
            bottom: 0,
            child: Center(
              child: SizedBox.square(
                dimension: sc(64),
                child: _icon(CupertinoIcons.gobackward_10, sc(30), () => _seek(-10)),
              ),
            ),
          ),
          Positioned(
            right: sc(28),
            top: 0,
            bottom: 0,
            child: Center(
              child: SizedBox.square(
                dimension: sc(64),
                child: _icon(CupertinoIcons.goforward_10, sc(30), () => _seek(10)),
              ),
            ),
          ),
          // Seek bar + options
          Positioned(
            left: 16,
            right: 16,
            bottom: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [_seekRow(), const SizedBox(height: 4), _optionsRows(landscape)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _seekRow() {
    final total = _duration.inMilliseconds / 1000;
    final value = (_dragging ?? _position.inMilliseconds / 1000).clamp(0.0, total > 0 ? total : 0.0);
    const timeStyle = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontWeight: FontWeight.w500,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(width: 52, child: Text(_format(value), style: timeStyle)),
          Expanded(
            // Remote: the bar is one focus stop; ← / → seek ±10 s (a focused
            // Slider would jump 5% of the movie). Focused: thicker track and a
            // bigger thumb with a glow.
            child: Focus(
              onFocusChange: (v) => setState(() => _seekFocused = v),
              onKeyEvent: (node, e) {
                if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
                if (e.logicalKey == LogicalKeyboardKey.arrowLeft || e.logicalKey == LogicalKeyboardKey.arrowRight) {
                  _seek(e.logicalKey == LogicalKeyboardKey.arrowLeft ? -10 : 10);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: ExcludeFocus(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: _seekFocused ? 6 : 3,
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.3),
                    thumbColor: Colors.white,
                    overlayShape: _seekFocused
                        ? const RoundSliderOverlayShape(overlayRadius: 18)
                        : SliderComponentShape.noOverlay,
                    overlayColor: Colors.white.withValues(alpha: 0.35),
                    thumbShape: RoundSliderThumbShape(enabledThumbRadius: _seekFocused ? 11 : 7),
                  ),
                  child: Slider(
                    value: value.toDouble(),
                    max: total > 0 ? total : 1,
                    onChangeStart: total > 0 ? (v) => setState(() => _dragging = v) : null,
                    onChanged: total > 0
                        ? (v) {
                            setState(() => _dragging = v);
                            vm.seekTo(Duration(milliseconds: (v * 1000).round()));
                          }
                        : null,
                    onChangeEnd: (v) {
                      setState(() {
                        _position = Duration(milliseconds: (v * 1000).round());
                        _dragging = null;
                      });
                      _scheduleHide();
                    },
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(_format(total), textAlign: TextAlign.right, style: timeStyle),
          ),
        ],
      ),
    );
  }

  Widget _optionsRows(bool landscape) {
    final buttons = <Widget>[
      if (s.subtitles.isNotEmpty)
        _textButton(
          CupertinoIcons.captions_bubble_fill,
          'Subtitles',
          () => _openPanel('Subtitles', [
            _PickerItem('Off', s.activeSubtitle == null, () => vm.selectSubtitle(null)),
            for (final t in s.subtitles) _PickerItem(t.label, s.activeSubtitle == t, () => vm.selectSubtitle(t)),
          ]),
        ),
      _textButton(
        CupertinoIcons.speedometer,
        'Speed (${_rate(vm.speed)})',
        () => _openPanel('Speed', [
          for (final r in PlayerViewModel.speeds)
            _PickerItem(r == 1.0 ? 'Normal' : _rate(r), r == vm.speed, () {
              vm.setSpeed(r);
              setState(() {}); // relabel "Speed (…)"
            }),
        ]),
      ),
      if (s.servers.length > 1 && s.selectedDub == null)
        _textButton(
          CupertinoIcons.rectangle_stack_fill,
          s.server?.name ?? 'Server',
          () => _openPanel('Server', [
            for (var i = 0; i < s.servers.length; i++)
              _PickerItem(s.servers[i].name, i == s.serverIndex, () => vm.selectServer(i)),
          ]),
        ),
      if (s.hasAudioChoice)
        _textButton(CupertinoIcons.waveform, _audioTitle(), () => _openPanel('Audio', _audioItems())),
    ];
    // One line in landscape or with ≤ 2 buttons; otherwise two rows (iOS).
    final oneLine = landscape || buttons.length <= 2;
    Widget row(List<Widget> items) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[if (i > 0) const SizedBox(width: 24), Flexible(child: items[i])],
      ],
    );
    return oneLine
        ? row(buttons)
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [row(buttons.take(2).toList()), row(buttons.skip(2).toList())],
          );
  }

  String _audioTitle() {
    if (s.selectedDub != null) return s.selectedDub!.name;
    final id = s.activeStreamAudioId;
    if (s.streamAudioTracks.length > 1 && id != null) {
      final t = s.streamAudioTracks.where((t) => t.id == id).firstOrNull;
      final label = [t?.title, t?.language].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
      if (label.isNotEmpty) return label;
    }
    return 'Original';
  }

  List<_PickerItem> _audioItems() {
    final onOriginal = s.selectedDub == null;
    return [
      if (onOriginal && s.streamAudioTracks.length > 1)
        for (var i = 0; i < s.streamAudioTracks.length; i++)
          _PickerItem(
            [
              s.streamAudioTracks[i].title,
              s.streamAudioTracks[i].language,
            ].whereType<String>().where((x) => x.isNotEmpty).join(' · ').ifEmpty('Track ${i + 1}'),
            s.streamAudioTracks[i].id == s.activeStreamAudioId,
            () => vm.selectStreamAudio(s.streamAudioTracks[i]),
          )
      else
        _PickerItem('Original', onOriginal, () => vm.selectAudio(null)),
      for (final d in s.dubs) _PickerItem(d.name, d == s.selectedDub, () => vm.selectAudio(d)),
    ];
  }

  Widget _icon(IconData icon, double size, VoidCallback? onTap, {String? tooltip, FocusNode? focusNode}) {
    final button = IosFocusable(
      focusNode: focusNode,
      onTap: onTap == null
          ? null
          : () {
              onTap();
              _scheduleHide();
            },
      builder: (_, highlighted) => FocusRing(
        highlighted: highlighted,
        circle: true,
        child: SizedBox(
          width: size + 26,
          height: size + 26,
          child: Center(
            child: Opacity(
              opacity: onTap == null ? 0.3 : 1,
              child: Icon(icon, size: size, color: Colors.white),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  Widget _textButton(IconData icon, String title, VoidCallback onTap) => IosFocusable(
    onTap: onTap,
    builder: (_, highlighted) => FocusRing(
      highlighted: highlighted,
      radius: BorderRadius.circular(16),
      child: SizedBox(
        height: 32,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// "−10s" / "+10s" pill beside the tapped side; fades in, holds, fades out.
  Widget _bubble(double Function(double) sc) {
    final b = _seekBubble!;
    return Positioned(
      top: 0,
      bottom: 0,
      left: b.forward ? null : sc(56),
      right: b.forward ? sc(56) : null,
      child: Center(
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(b.key),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 770),
            onEnd: () {
              if (mounted && _seekBubble?.key == b.key) setState(() => _seekBubble = null);
            },
            builder: (_, t, child) {
              // 0.12 s in, 0.3 s hold, 0.35 s out — the iOS timings.
              final opacity = t < 0.156 ? t / 0.156 : (t < 0.545 ? 1.0 : 1 - (t - 0.545) / 0.455);
              return Opacity(opacity: opacity.clamp(0, 1), child: child);
            },
            child: Container(
              width: sc(92),
              height: sc(44),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(sc(22)),
              ),
              child: Text(
                b.forward ? '+10s' : '−10s',
                style: TextStyle(color: Colors.white, fontSize: sc(16), fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Dimmed overlay with a 280pt panel (iOS `PickerPanel`); tap outside closes.
  Widget _panelView() {
    final p = _panel!;
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _closePanel,
        onDoubleTap: () {},
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.6),
          child: Center(
            child: GestureDetector(
              onTap: () {}, // taps inside the panel don't close it
              child: Container(
                width: 280,
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 40),
                decoration: BoxDecoration(color: const Color(0xFF262626), borderRadius: BorderRadius.circular(12)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 16),
                    Text(
                      p.title,
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 8),
                        children: [
                          for (final item in p.items)
                            // Remote: the current choice is focused when the panel opens.
                            IosFocusable(
                              autofocus: item.selected,
                              onTap: () {
                                _closePanel();
                                item.onTap();
                              },
                              builder: (_, highlighted) => FocusRing(
                                highlighted: highlighted,
                                radius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.title,
                                          style: const TextStyle(color: Colors.white, fontSize: 15),
                                        ),
                                      ),
                                      if (item.selected)
                                        const Icon(CupertinoIcons.checkmark, size: 16, color: Ios.blue),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _rate(double r) => '${r == r.roundToDouble() ? r.toStringAsFixed(0) : r}x';

  static String _format(num seconds) {
    final s = seconds.isFinite ? seconds.floor() : 0;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
