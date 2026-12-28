import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A media key press (F7 / F8 / F9 or a keyboard's ⏮ ⏯ ⏭).
enum MediaKey { togglePlayPause, play, pause, previous, next }

/// Mac media keys for the player (channel "onehd/media_keys", `MediaKeysBridge`
/// in `macos/Runner/MainFlutterWindow.swift`) — same as the native app's
/// `setupMediaKeys`: `MPRemoteCommandCenter` + Now Playing info, which macOS
/// needs before it routes media keys to an app. ⏯ works even when the app
/// isn't focused; while the video is in PiP the native side toggles the PiP
/// player itself, ⏮ / ⏭ still come here.
class MediaKeysService {
  MediaKeysService() {
    if (supported) {
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'command') return;
        final key = MediaKey.values.where((k) => k.name == call.arguments).firstOrNull;
        if (key != null) _keys.add(key);
      });
    }
  }

  static const _channel = MethodChannel('onehd/media_keys');
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  final _keys = StreamController<MediaKey>.broadcast();
  Stream<MediaKey> get keys => _keys.stream;

  /// Registers the commands (the player opened). ⏮ / ⏭ are disabled for movies
  /// and at either end of the episode list.
  Future<void> activate({required bool hasPrevious, required bool hasNext}) =>
      _invoke('activate', {'hasPrevious': hasPrevious, 'hasNext': hasNext});

  /// Now Playing info; the system extrapolates the position from the rate.
  Future<void> update({
    required String title,
    required Duration position,
    required Duration duration,
    required bool playing,
    required double rate,
    required bool hasPrevious,
    required bool hasNext,
  }) =>
      _invoke('update', {
        'title': title,
        'position': position.inMilliseconds / 1000,
        'duration': duration.inMilliseconds / 1000,
        'playing': playing,
        'rate': rate,
        'hasPrevious': hasPrevious,
        'hasNext': hasNext,
      });

  /// Removes the commands and the Now Playing info (the player closed).
  Future<void> deactivate() => _invoke('deactivate');

  Future<void> _invoke(String method, [Object? args]) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod(method, args);
    } catch (e) {
      debugPrint('[media keys] $method failed: $e');
    }
  }
}
