import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the display on while a video plays (macOS power assertion, Windows
/// `SetThreadExecutionState`, Android/iOS screen-on flag).
///
/// The player drives this itself instead of media_kit's `Video(wakelock:)`:
/// that one follows only the player it was built with and keeps a global
/// counter that drifts as players are recreated (server retries, episodes) and
/// the video view is swapped (PiP, mini window), so the screen went to sleep
/// mid-film.
class KeepAwakeService {
  bool _on = false;

  Future<void> set(bool on) async {
    if (on == _on) return;
    _on = on;
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (e) {
      debugPrint('[keepAwake] $e');
    }
  }
}
