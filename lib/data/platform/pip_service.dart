import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
        }
      });
    }
  }

  static const _channel = MethodChannel('onehd/pip');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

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

  void _setInPip(bool v) {
    if (v == _inPip) return;
    _inPip = v;
    _changes.add(v);
  }

  Future<bool> isSupported() async {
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
}
