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
/// اولویت فرمت: `audio/mp4` (سازگار با آیفون، اندروید و دسکتاپ)، سپس `audio/ogg` و `audio/webm`.
class WebVoiceRecorder {
  JSObject? _recorder;
  JSObject? _stream;
  final List<JSAny?> _chunks = [];
  String _mime = '';
  String _ext = 'webm';
  bool _recording = false;

  bool get isRecording => _recording;

  static (String mime, String ext) _pickMime() {
    final mr = globalContext.getProperty<JSAny?>('MediaRecorder'.toJS);
    if (mr == null || mr.isUndefinedOrNull) {
      return ('', 'webm');
    }
    final mrObj = mr as JSObject;
    final candidates = <(String, String)>[
      ('audio/mp4', 'm4a'),
      ('audio/mp4;codecs=mp4a.40.2', 'm4a'),
      ('audio/ogg;codecs=opus', 'ogg'),
      ('audio/webm;codecs=opus', 'webm'),
      ('audio/webm', 'webm'),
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

  Future<bool> start() async {
    if (_recording) return true;
    try {
      final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
      if (nav == null) return false;
      final md = nav.getProperty<JSObject?>('mediaDevices'.toJS);
      if (md == null) return false;
      final constraints = JSObject();
      constraints.setProperty('audio'.toJS, true.toJS);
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
      if (_mime.isNotEmpty) {
        final opts = JSObject();
        opts.setProperty('mimeType'.toJS, _mime.toJS);
        rec = mrCtor.callAsConstructor<JSObject>(stream, opts);
      } else {
        rec = mrCtor.callAsConstructor<JSObject>(stream);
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
      return true;
    } catch (_) {
      _stopTracks();
      _recorder = null;
      _recording = false;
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
  }

  void dispose() {
    if (_recording || _stream != null || _recorder != null) {
      unawaited(cancel());
    }
  }
}
