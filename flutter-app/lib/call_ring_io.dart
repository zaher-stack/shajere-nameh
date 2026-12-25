import 'dart:async';
import 'package:flutter/services.dart';

const MethodChannel _ringChannel = MethodChannel('bagzadeh/ringtone');
Timer? _fallbackTimer;
bool _ringing = false;

void startRingtone() {
  stopRingtone();
  _ringing = true;
  _ringChannel.invokeMethod<void>('start').catchError((_) {
    // Fallback if native channel isn't available (e.g. desktop test runner).
    if (!_ringing) return;
    try {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    } catch (_) {}
    _fallbackTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) {
      if (!_ringing) return;
      try {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
      } catch (_) {}
    });
  });
}

void stopRingtone() {
  _ringing = false;
  _fallbackTimer?.cancel();
  _fallbackTimer = null;
  _ringChannel.invokeMethod<void>('stop').catchError((_) {});
}
