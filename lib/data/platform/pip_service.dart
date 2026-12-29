import 'dart:async';

import 'dart:ui' show PlatformDispatcher, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart' as wm;

/// What iOS / macOS need to continue playback natively in PiP.
class PipSource {
  final String url;
  final Map<String, String> headers;
  final Duration position;
  final double rate;
  const PipSource({required this.url, required this.headers, required this.position, this.rate = 1});
}

/// Where playback stood when an iOS / macOS PiP window closed.
class PipHandBack {
  final Duration position;
  final bool playing;
  const PipHandBack(this.position, this.playing);
}

/// Picture in Picture, per platform behind one interface (channel "onehd/pip").
/// - Android: the whole activity enters the system PiP window (`MainActivity`),
///   automatically when leaving the app while a video plays.
/// - iOS / macOS: AVKit's PiP needs AVPlayer, so playback is handed off to a
///   native player (`PipBridge`) and handed back when PiP ends.
/// - Windows (no system PiP): the app window itself becomes a small
///   borderless always-on-top mini player in the bottom-right corner, and is
///   restored exactly afterwards.
class PipService {
  PipService() {
    if (_android || isHandOff) {
      _channel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'pipChanged':
            _setInPip(call.arguments == true);
          case 'pipStopped':
            final args = Map<String, dynamic>.from(call.arguments as Map);
            final seconds = (args['position'] as num?)?.toDouble() ?? 0;
            _handBacks.add(PipHandBack(Duration(milliseconds: (seconds * 1000).round()), args['playing'] == true));
          case 'pipRestoring':
            // The PiP window is about to animate back into the app: the native
            // player keeps going until this returns (see [onRestoring]).
            final args = Map<String, dynamic>.from(call.arguments as Map);
            final seconds = (args['position'] as num?)?.toDouble() ?? 0;
            await onRestoring?.call(Duration(milliseconds: (seconds * 1000).round()));
        }
      });
    }
  }

  static const _channel = MethodChannel('onehd/pip');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Windows: PiP is the app window turned into a mini player (no hand-off).
  static bool get isMiniWindow => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// The window as it was before the mini player, to restore it exactly.
  ({Rect bounds, bool maximized, bool fullScreen, Size minimumSize})? _savedWindow;

  /// iOS / macOS: PiP continues in a native player, not in the app window.
  static bool get isHandOff =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  final _changes = StreamController<bool>.broadcast();
  final _handBacks = StreamController<PipHandBack>.broadcast();
  bool _inPip = false;
  bool? _supported;

  /// Whether a PiP window is showing right now.
  bool get inPip => _inPip;
  Stream<bool> get changes => _changes.stream;

  /// iOS / macOS: the native PiP player stopped — resume from here.
  Stream<PipHandBack> get handBacks => _handBacks.stream;

  /// iOS / macOS: called with the native player's position when PiP is about
  /// to hand back to the app (expand button, app reopened). The native player
  /// keeps playing — and the PiP window stays — until the returned future
  /// completes (native side gives up after a few seconds), so the in-app
  /// player can buffer first instead of showing a stale frame. The final
  /// position still arrives on [handBacks].
  Future<void> Function(Duration position)? onRestoring;

  void _setInPip(bool v) {
    if (v == _inPip) return;
    _inPip = v;
    _changes.add(v);
  }

  Future<bool> isSupported() async {
    if (isMiniWindow) return wm.WindowManager.instance.getCurrent() != null;
    if (!_android && !isHandOff) return false;
    return _supported ??= await _channel.invokeMethod<bool>('isSupported').catchError((_) => false) ?? false;
  }

  /// Android: while a video plays, leaving the app enters PiP automatically.
  Future<void> setAutoEnter(bool enabled, {int? width, int? height}) async {
    if (!_android || !await isSupported()) return;
    await _channel.invokeMethod('setAutoEnter', {'enabled': enabled, 'width': width, 'height': height});
  }

  /// The player's PiP button. iOS / macOS need [source] to continue natively.
  Future<bool> enter({int? width, int? height, PipSource? source}) async {
    if (!await isSupported()) return false;
    if (isMiniWindow) return _enterMiniWindow(width, height);
    if (_android) return await _channel.invokeMethod<bool>('enter', {'width': width, 'height': height}) ?? false;
    if (source == null) return false;
    return await _channel.invokeMethod<bool>('start', {
          'url': source.url,
          'headers': source.headers,
          'position': source.position.inMilliseconds / 1000,
          'rate': source.rate,
        }) ??
        false;
  }

  /// iOS / macOS, right after PiP started: the in-app player kept playing while
  /// the native one loaded (muted), so move the native one to where the in-app
  /// one is now and let it be heard.
  Future<void> syncStarted(Duration position, {required bool playing}) async {
    if (!isHandOff) return;
    await _channel.invokeMethod('sync', {'position': position.inMilliseconds / 1000, 'playing': playing});
  }

  /// Leaves PiP: restores the Windows window, or stops the iOS / macOS one.
  Future<void> exit() async {
    if (isMiniWindow) return _exitMiniWindow();
    if (isHandOff) await _channel.invokeMethod('stop');
  }

  // ------------------------------------------------------ Windows mini player

  static const _miniWidth = 480.0;
  static const _margin = 24.0;

  Future<bool> _enterMiniWindow(int? videoWidth, int? videoHeight) async {
    final window = wm.WindowManager.instance.getCurrent();
    if (window == null || _inPip) return false;
    final minSize = window.minimumSize;
    _savedWindow = (
      bounds: window.bounds.toRect(),
      maximized: window.isMaximized,
      fullScreen: window.isFullScreen,
      minimumSize: Size(minSize.width, minSize.height),
    );
    if (window.isFullScreen) window.isFullScreen = false;
    if (window.isMaximized) window.unmaximize();

    final aspect = (videoWidth != null && videoHeight != null && videoWidth > 0 && videoHeight > 0)
        ? (videoWidth / videoHeight).clamp(0.5, 2.4)
        : 16 / 9;
    final size = Size(_miniWidth, _miniWidth / aspect);
    // Bottom-right of the primary display, above the taskbar.
    final display = PlatformDispatcher.instance.displays.first;
    final screen = display.size / display.devicePixelRatio;
    final bounds = Rect.fromLTWH(
      screen.width - size.width - _margin,
      screen.height - size.height - _margin * 3,
      size.width,
      size.height,
    );

    window
      ..titleBarStyle = wm.TitleBarStyle.hidden
      ..isWindowControlButtonsVisible = false
      ..minimumSize = const Size(240, 135).toNative()
      ..bounds = bounds.toNative()
      ..isAlwaysOnTop = true;
    _setInPip(true);
    return true;
  }

  Future<void> _exitMiniWindow() async {
    final window = wm.WindowManager.instance.getCurrent();
    final saved = _savedWindow;
    _savedWindow = null;
    if (window != null) {
      window
        ..isAlwaysOnTop = false
        ..titleBarStyle = wm.TitleBarStyle.normal
        ..isWindowControlButtonsVisible = true;
      if (saved != null) {
        window.minimumSize = saved.minimumSize.toNative();
        window.bounds = saved.bounds.toNative();
        if (saved.maximized) window.maximize();
        if (saved.fullScreen) window.isFullScreen = true;
      }
      window.focus();
    }
    _setInPip(false);
  }
}
