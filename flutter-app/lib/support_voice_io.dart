import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class VoiceClip {
  final List<int> bytes;
  final String ext;
  const VoiceClip(this.bytes, this.ext);
}

class VoiceRecorder {
  final AudioRecorder _r = AudioRecorder();
  String? _path;
  bool recording = false;

  Future<bool> start() async {
    try {
      if (!await _r.hasPermission()) return false;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final dir = await getTemporaryDirectory();
      _path = '${dir.path}/sup_$ts.m4a';
      await _r.start(const RecordConfig(), path: _path!);
      recording = true;
      return true;
    } catch (_) {
      recording = false;
      return false;
    }
  }

  Future<VoiceClip?> stop() async {
    try {
      final p = await _r.stop();
      recording = false;
      if (p == null) return null;
      final bytes = await File(p).readAsBytes();
      if (bytes.isEmpty) return null;
      return VoiceClip(bytes, 'm4a');
    } catch (_) {
      return null;
    }
  }

  Future<void> cancel() async {
    try {
      await _r.stop();
    } catch (_) {}
    recording = false;
    try {
      if (_path != null) {
        final f = File(_path!);
        if (f.existsSync()) f.deleteSync();
      }
    } catch (_) {}
  }
}
