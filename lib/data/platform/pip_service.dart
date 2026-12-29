import 'dart:async';

import 'dart:ui' show PlatformDispatcher, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart' as wm;

class PipSource {
  final String url;
  final Map<String, String> headers;
  final Duration position;
  final double rate;
  const PipSource({required this.url, required this.headers, required this.position, this.rate = 1});
}

class PipHandBack {
  final Duration position;
  final bool playing;
  const PipHandBack(this.position, this.playing);
}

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
            final args = Map<String, dynamic>.from(call.arguments as Map);
            final seconds = (args['position'] as num?)?.toDouble() ?? 0;
            await onRestoring?.call(Duration(milliseconds: (seconds * 1000).round()));
        }
      });
    }
  }

  static const _channel = MethodChannel('onehd/pip');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get isMiniWindow => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  ({Rect bounds, bool maximized, bool fullScreen, Size minimumSize})? _savedWindow;

  static bool get isHandOff =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  final _changes = StreamController<bool>.broadcast();
  final _handBacks = StreamController<PipHandBack>.broadcast();
  bool _inPip = false;
  bool? _supported;

  bool get inPip => _inPip;
  Stream<bool> get changes => _changes.stream;

  Stream<PipHandBack> get handBacks => _handBacks.stream;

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

  Future<void> setAutoEnter(bool enabled, {int? width, int? height}) async {
    if (!_android || !await isSupported()) return;
    await _channel.invokeMethod('setAutoEnter', {'enabled': enabled, 'width': width, 'height': height});
  }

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

  Future<void> syncStarted(Duration position, {required bool playing}) async {
    if (!isHandOff) return;
    await _channel.invokeMethod('sync', {'position': position.inMilliseconds / 1000, 'playing': playing});
  }

  Future<void> exit() async {
    if (isMiniWindow) return _exitMiniWindow();
    if (isHandOff) await _channel.invokeMethod('stop');
  }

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
