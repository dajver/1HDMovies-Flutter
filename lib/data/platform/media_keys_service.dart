import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum MediaKey { togglePlayPause, play, pause, previous, next }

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

  Future<void> activate({required bool hasPrevious, required bool hasNext}) =>
      _invoke('activate', {'hasPrevious': hasPrevious, 'hasNext': hasNext});

  Future<void> update({
    required String title,
    required Duration position,
    required Duration duration,
    required bool playing,
    required double rate,
    required bool hasPrevious,
    required bool hasNext,
  }) => _invoke('update', {
    'title': title,
    'position': position.inMilliseconds / 1000,
    'duration': duration.inMilliseconds / 1000,
    'playing': playing,
    'rate': rate,
    'hasPrevious': hasPrevious,
    'hasNext': hasNext,
  });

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
