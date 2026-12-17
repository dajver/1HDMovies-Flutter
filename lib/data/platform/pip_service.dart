import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Picture in Picture, per platform behind one interface. Android: the native
/// activity enters the system PiP window (`MainActivity`, channel
/// "onehd/pip"). Other platforms report unsupported until implemented.
class PipService {
  PipService() {
    if (_android) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'pipChanged') _setInPip(call.arguments == true);
      });
    }
  }

  static const _channel = MethodChannel('onehd/pip');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _changes = StreamController<bool>.broadcast();
  bool _inPip = false;
  bool? _supported;

  /// Whether the app is currently shown in the PiP window.
  bool get inPip => _inPip;
  Stream<bool> get changes => _changes.stream;

  void _setInPip(bool v) {
    if (v == _inPip) return;
    _inPip = v;
    _changes.add(v);
  }

  Future<bool> isSupported() async {
    if (!_android) return false;
    return _supported ??= await _channel.invokeMethod<bool>('isSupported').catchError((_) => false) ?? false;
  }

  /// While a video plays, leaving the app enters PiP automatically.
  Future<void> setAutoEnter(bool enabled, {int? width, int? height}) async {
    if (!await isSupported()) return;
    await _channel.invokeMethod('setAutoEnter', {'enabled': enabled, 'width': width, 'height': height});
  }

  /// The player's PiP button.
  Future<bool> enter({int? width, int? height}) async {
    if (!await isSupported()) return false;
    return await _channel.invokeMethod<bool>('enter', {'width': width, 'height': height}) ?? false;
  }
}
