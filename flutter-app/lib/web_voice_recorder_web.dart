import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

class WebRecordedAudio {
  final Uint8List bytes;
  final String ext;
  final String mimeType;
  const WebRecordedAudio(this.bytes, this.ext, this.mimeType);
}

/// ضبط صوت واقعی روی وب با `MediaRecorder` + `getUserMedia` (بدون نیاز به پکیج اضافه).
/// اولویت فرمت: `audio/webm;codecs=opus` (کروم و فایرفاکس — مسیر پایدار و کم‌حجم)، سپس
/// `audio/ogg;codecs=opus` و در پایان `audio/mp4` (سافاری/آیفون که webm ضبط نمی‌کند).
/// قبلاً mp4 اول بود ولی خروجی mp4 در کروم اندروید بی‌صدا ضبط می‌شد (فایل‌های واقعی روی
/// سرور فقط سکوت انکودشده بودند)؛ برای همین ترتیب عوض شد و با AnalyserNode سکوت مطلق
/// میکروفون هم تشخیص داده می‌شود تا فایل بی‌صدا هرگز ارسال نشود.
class WebVoiceRecorder {
  JSObject? _recorder;
  JSObject? _stream;
  final List<JSAny?> _chunks = [];
  String _mime = '';
  String _ext = 'webm';
  bool _recording = false;

  /// آخرین ضبط به‌علت سکوت مطلق میکروفون رد شد (برای پیام درست به کاربر).
  bool lastWasSilent = false;
  DateTime? _startedAt;
  // سنجش سطح صدا با AnalyserNode؛ اگر روی کار گذاشته نشد _meterOk=false می‌ماند و
  // گارد سکوت غیرفعال است (هرگز ضبط سالم را رد نمی‌کنیم).
  bool _meterOk = false;
  double _peak = 0;
  JSObject? _audioCtx;
  JSObject? _analyser;
  Timer? _meterTimer;

  bool get isRecording => _recording;

  static (String mime, String ext) _pickMime() {
    final mr = globalContext.getProperty<JSAny?>('MediaRecorder'.toJS);
    if (mr == null || mr.isUndefinedOrNull) {
      return ('', 'webm');
    }
    final mrObj = mr as JSObject;
    final candidates = <(String, String)>[
      ('audio/webm;codecs=opus', 'webm'),
      ('audio/ogg;codecs=opus', 'ogg'),
      ('audio/webm', 'webm'),
      ('audio/mp4', 'm4a'),
      ('audio/mp4;codecs=mp4a.40.2', 'm4a'),
    ];
    for (final c in candidates) {
      try {
        final ok = mrObj.callMethod<JSBoolean>('isTypeSupported'.toJS, c.$1.toJS);
        if (ok.toDart) return c;
      } catch (_) {}
    }
    return ('', 'webm');
  }

  void _stopTracks() {
    final s = _stream;
    _stream = null;
    if (s == null) return;
    try {
      final tracks = s.callMethod<JSArray<JSAny?>>('getTracks'.toJS).toDart;
      for (final t in tracks) {
        if (t != null && !t.isUndefinedOrNull) {
          (t as JSObject).callMethod<JSAny?>('stop'.toJS);
        }
      }
    } catch (_) {}
  }

  /// شروع سنجش سطح صدا روی همان استریم ضبط (برای تشخیص سکوت مطلق میکروفون).
  void _startMeter(JSObject stream) {
    try {
      var ctor = globalContext.getProperty<JSFunction?>('AudioContext'.toJS);
      ctor ??= globalContext.getProperty<JSFunction?>('webkitAudioContext'.toJS);
      if (ctor == null) return;
      final ctx = ctor.callAsConstructor<JSObject>();
      _audioCtx = ctx;
      try {
        ctx.callMethod<JSAny?>('resume'.toJS);
      } catch (_) {}
      final src = ctx.callMethod<JSObject>('createMediaStreamSource'.toJS, stream);
      final an = ctx.callMethod<JSObject>('createAnalyser'.toJS);
      an.setProperty('fftSize'.toJS, 2048.toJS);
      src.callMethod<JSAny?>('connect'.toJS, an);
      _analyser = an;
      final f32Ctor = globalContext.getProperty<JSFunction?>('Float32Array'.toJS);
      if (f32Ctor == null) return;
      final buf = f32Ctor.callAsConstructor<JSFloat32Array>(2048.toJS);
      _peak = 0;
      _meterOk = true;
      _meterTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        try {
          an.callMethod<JSAny?>('getFloatTimeDomainData'.toJS, buf);
          final arr = buf.toDart;
          var p = 0.0;
          for (final v in arr) {
            final a = v.abs().toDouble();
            if (a > p) p = a;
          }
          if (p > _peak) _peak = p;
        } catch (_) {}
      });
    } catch (_) {
      _meterOk = false;
    }
  }

  void _stopMeter() {
    _meterTimer?.cancel();
    _meterTimer = null;
    _meterOk = false;
    _peak = 0;
    final ctx = _audioCtx;
    _audioCtx = null;
    _analyser = null;
    if (ctx != null) {
      try {
        ctx.callMethod<JSAny?>('close'.toJS);
      } catch (_) {}
    }
  }

  /// آیا ضبط فعلی سکوت مطلق بوده؟ (حداقل ۲ ثانیه ضبط و پیک سطح صدا زیر آستانه)
  bool get _isSilentRecording {
    if (!_meterOk) return false;
    final started = _startedAt;
    if (started == null) return false;
    if (DateTime.now().difference(started) < const Duration(seconds: 2)) {
      return false;
    }
    return _peak < 0.01;
  }

  Future<bool> start() async {
    if (_recording) return true;
    lastWasSilent = false;
    try {
      final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
      if (nav == null) return false;
      final md = nav.getProperty<JSObject?>('mediaDevices'.toJS);
      if (md == null) return false;
      final constraints = JSObject();
      final audioCons = JSObject();
      audioCons.setProperty('echoCancellation'.toJS, true.toJS);
      audioCons.setProperty('noiseSuppression'.toJS, true.toJS);
      audioCons.setProperty('autoGainControl'.toJS, true.toJS);
      audioCons.setProperty('channelCount'.toJS, 1.toJS);
      constraints.setProperty('audio'.toJS, audioCons);
      final streamPromise = md.callMethod<JSPromise<JSObject>>(
        'getUserMedia'.toJS,
        constraints,
      );
      final stream = await streamPromise.toDart;
      _stream = stream;
      _chunks.clear();

      final picked = _pickMime();
      _mime = picked.$1;
      _ext = picked.$2;

      final mrCtor = globalContext.getProperty<JSFunction>('MediaRecorder'.toJS);
      final JSObject rec;
      // بیت‌ریت پایین ثابت: گفتار در ~۲۰kbps اوپوس عملاً بدون افت محسوس کیفیت شنیداری
      // ضبط می‌شود و حجم پیام صوتی حدود یک‌هشتم پیش‌فرض مرورگر (۱۲۸kbps) است.
      final opts = JSObject();
      opts.setProperty('audioBitsPerSecond'.toJS, 20000.toJS);
      if (_mime.isNotEmpty) {
        opts.setProperty('mimeType'.toJS, _mime.toJS);
        rec = mrCtor.callAsConstructor<JSObject>(stream, opts);
      } else {
        rec = mrCtor.callAsConstructor<JSObject>(stream, opts);
      }
      _recorder = rec;

      rec.setProperty(
        'ondataavailable'.toJS,
        ((JSObject ev) {
          final data = ev.getProperty<JSAny?>('data'.toJS);
          if (data != null && !data.isUndefinedOrNull) {
            final size = (data as JSObject).getProperty<JSNumber?>('size'.toJS);
            if ((size?.toDartDouble ?? 0) > 0) {
              _chunks.add(data);
            }
          }
        }).toJS,
      );

      rec.callMethod<JSAny?>('start'.toJS, 250.toJS);
      _recording = true;
      _startedAt = DateTime.now();
      _startMeter(stream);
      return true;
    } catch (_) {
      _stopTracks();
      _recorder = null;
      _recording = false;
      _stopMeter();
      _startedAt = null;
      return false;
    }
  }

  Future<WebRecordedAudio?> stop() async {
    final rec = _recorder;
    if (!_recording || rec == null) {
      _stopTracks();
      return null;
    }
    _recording = false;
    final completer = Completer<void>();
    rec.setProperty(
      'onstop'.toJS,
      ((JSAny? _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS,
    );
    rec.setProperty(
      'onerror'.toJS,
      ((JSAny? _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS,
    );
    try {
      rec.callMethod<JSAny?>('stop'.toJS);
    } catch (_) {
      if (!completer.isCompleted) completer.complete();
    }
    await completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {},
    );
    _stopTracks();
    _recorder = null;
    // گارد سکوت مطلق: اگر با وجود حداقل ۲ ثانیه ضبط، پیک سطح صدا زیر آستانه ماند یعنی
    // میکروفون/ورودی صدا بی‌صداست و فایل فقط سکوت انکودشده می‌شود — ارسال نکن.
    final silent = _isSilentRecording;
    _stopMeter();
    _startedAt = null;
    if (silent) {
      lastWasSilent = true;
      _chunks.clear();
      return null;
    }

    if (_chunks.isEmpty) return null;
    try {
      final actualMime = _mime.isNotEmpty
          ? _mime
          : (rec.getProperty<JSString?>('mimeType'.toJS)?.toDart ?? 'audio/webm');
      final blobCtor = globalContext.getProperty<JSFunction>('Blob'.toJS);
      final opts = JSObject();
      opts.setProperty('type'.toJS, actualMime.toJS);
      final blob = blobCtor.callAsConstructor<JSObject>(_chunks.toJS, opts);
      _chunks.clear();
      final ab = await blob.callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS).toDart;
      final bytes = Uint8List.fromList(ab.toDart.asUint8List());
      if (bytes.isEmpty) return null;
      var ext = _ext;
      final low = actualMime.toLowerCase();
      if (low.contains('mp4') || low.contains('m4a') || low.contains('aac')) {
        ext = 'm4a';
      } else if (low.contains('ogg') || low.contains('opus')) {
        ext = 'ogg';
      } else {
        ext = 'webm';
      }
      return WebRecordedAudio(bytes, ext, actualMime);
    } catch (_) {
      _chunks.clear();
      return null;
    }
  }

  Future<void> cancel() async {
    final rec = _recorder;
    _recording = false;
    _recorder = null;
    if (rec != null) {
      try {
        rec.setProperty('ondataavailable'.toJS, null);
        rec.setProperty('onstop'.toJS, null);
        rec.callMethod<JSAny?>('stop'.toJS);
      } catch (_) {}
    }
    _chunks.clear();
    _stopTracks();
    _stopMeter();
    _startedAt = null;
  }

  void dispose() {
    if (_recording || _stream != null || _recorder != null) {
      unawaited(cancel());
    }
  }
}
