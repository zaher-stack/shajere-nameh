import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

class VoiceClip {
  final List<int> bytes;
  final String ext;
  const VoiceClip(this.bytes, this.ext);
}

@JS('navigator.mediaDevices.getUserMedia')
external JSPromise<JSAny> _getUserMedia(JSObject constraints);

@JS('MediaRecorder')
extension type _MediaRecorder._(JSObject _) implements JSObject {
  external _MediaRecorder(JSObject stream);
  external void start();
  external void stop();
  external String get mimeType;
  external set ondataavailable(JSFunction cb);
  external set onstop(JSFunction cb);
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external _Blob(JSArray<JSObject> parts);
  external JSPromise<JSAny> arrayBuffer();
}

@JS('BlobEvent')
extension type _BlobEvent._(JSObject _) implements JSObject {
  external _Blob get data;
}

extension type _MediaStream._(JSObject _) implements JSObject {
  external JSArray<JSObject> getTracks();
}

extension type _Track._(JSObject _) implements JSObject {
  external void stop();
}

class VoiceRecorder {
  bool recording = false;
  JSObject? _stream;
  _MediaRecorder? _mr;
  final List<_Blob> _chunks = <_Blob>[];
  Future<void>? _stopDone;

  Future<bool> start() async {
    try {
      final constraints = JSObject();
      constraints.setProperty('audio'.toJS, true.toJS);
      final stream = await _getUserMedia(constraints).toDart;
      _stream = stream as JSObject;
      _chunks.clear();
      // بیت‌ریت پایین ثابت (~۲۰kbps) برای حجم خیلی کم پیام صوتی گفتاری
      final opts = JSObject();
      opts.setProperty('audioBitsPerSecond'.toJS, 20000.toJS);
      final mrCtor = globalContext.getProperty<JSFunction>('MediaRecorder'.toJS);
      final mr = _MediaRecorder(mrCtor.callAsConstructor<JSObject>(_stream!, opts));
      mr.ondataavailable = ((JSAny? e) {
        if (e != null) _chunks.add((e as _BlobEvent).data);
      }).toJS;
      final completer = Completer<void>();
      mr.onstop = ((JSAny? _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS;
      _mr = mr;
      mr.start();
      _stopDone = completer.future;
      recording = true;
      return true;
    } catch (_) {
      recording = false;
      return false;
    }
  }

  Future<VoiceClip?> stop() async {
    try {
      final mr = _mr;
      if (mr == null || !recording) return null;
      mr.stop();
      recording = false;
      final done = _stopDone;
      if (done != null) {
        await done.timeout(const Duration(seconds: 5));
      }
      if (_chunks.isEmpty) return null;
      final blob = _Blob(_chunks.toJS);
      final buf = await blob.arrayBuffer().toDart;
      final bytes = (buf as JSArrayBuffer).toDart.asUint8List();
      // پسوند واقعی از روی mimeType مذاکره‌شده (سافاری: mp4 ← m4a)
      final mt = mr.mimeType.toLowerCase();
      final ext = mt.contains('mp4') ? 'm4a' : (mt.contains('ogg') ? 'ogg' : 'webm');
      final clip = VoiceClip(Uint8List.fromList(bytes), ext);
      _release();
      if (clip.bytes.isEmpty) return null;
      return clip;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancel() async {
    try {
      _mr?.stop();
    } catch (_) {}
    _release();
  }

  void _release() {
    recording = false;
    try {
      final s = _stream;
      if (s != null) {
        final tracks = (s as _MediaStream).getTracks().toDart;
        for (final t in tracks) {
          (t as _Track).stop();
        }
      }
    } catch (_) {}
    _chunks.clear();
    _mr = null;
    _stream = null;
    _stopDone = null;
  }
}
