import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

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
