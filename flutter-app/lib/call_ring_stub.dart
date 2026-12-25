import 'dart:async';
import 'package:flutter/services.dart';

Timer? _ringTimer;

void startRingtone() {
  stopRingtone();
  try {
    SystemSound.play(SystemSoundType.alert);
    HapticFeedback.heavyImpact();
  } catch (_) {}
  _ringTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) {
    try {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    } catch (_) {}
  });
}

void stopRingtone() {
  _ringTimer?.cancel();
  _ringTimer = null;
}
