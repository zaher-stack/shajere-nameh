import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

Timer? _ringTimer;

void _beepOnce() {
  try {
    final ctxCtor = globalContext.getProperty<JSAny?>('AudioContext'.toJS) ??
        globalContext.getProperty<JSAny?>('webkitAudioContext'.toJS);
    if (ctxCtor == null || ctxCtor.isUndefinedOrNull) return;
    final ctx = (ctxCtor as JSFunction).callAsConstructor<JSObject>();
    try {
      final state = ctx.getProperty<JSString?>('state'.toJS)?.toDart;
      if (state == 'suspended') {
        ctx.callMethod<JSAny?>('resume'.toJS);
      }
    } catch (_) {}
    final now = (ctx.getProperty<JSNumber>('currentTime'.toJS)).toDartDouble;

    void tone(double freq, double start, double dur) {
      final osc = ctx.callMethod<JSObject>('createOscillator'.toJS);
      final gain = ctx.callMethod<JSObject>('createGain'.toJS);
      osc['type'] = 'sine'.toJS;
      final fParam = osc.getProperty<JSObject>('frequency'.toJS);
      fParam['value'] = freq.toJS;
      final gParam = gain.getProperty<JSObject>('gain'.toJS);
      gParam['value'] = 0.22.toJS;
      osc.callMethod<JSAny?>('connect'.toJS, gain);
      final dest = ctx.getProperty<JSObject>('destination'.toJS);
      gain.callMethod<JSAny?>('connect'.toJS, dest);
      osc.callMethod<JSAny?>('start'.toJS, (now + start).toJS);
      osc.callMethod<JSAny?>('stop'.toJS, (now + start + dur).toJS);
    }

    // زنگ تلفن دوگانهٔ ملایم
    tone(440, 0.0, 0.45);
    tone(480, 0.0, 0.45);
    tone(440, 0.55, 0.45);
    tone(480, 0.55, 0.45);
    Timer(const Duration(milliseconds: 1400), () {
      try {
        ctx.callMethod<JSAny?>('close'.toJS);
      } catch (_) {}
    });
  } catch (_) {}
}

void startRingtone() {
  stopRingtone();
  _beepOnce();
  _ringTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
    _beepOnce();
  });
}

void stopRingtone() {
  _ringTimer?.cancel();
  _ringTimer = null;
}
