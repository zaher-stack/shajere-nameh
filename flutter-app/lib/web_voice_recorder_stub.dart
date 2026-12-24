import 'dart:typed_data';

class WebRecordedAudio {
  final Uint8List bytes;
  final String ext;
  final String mimeType;
  const WebRecordedAudio(this.bytes, this.ext, this.mimeType);
}

class WebVoiceRecorder {
  bool get isRecording => false;
  Future<bool> start() async => false;
  Future<WebRecordedAudio?> stop() async => null;
  Future<void> cancel() async {}
  void dispose() {}
}
