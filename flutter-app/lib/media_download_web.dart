import 'dart:js_interop';
import 'i18n.dart';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'net_client.dart';

class MediaDownloadResult {
  final bool ok;
  final String message;
  const MediaDownloadResult(this.ok, this.message);
}

String _safeName(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_');
  if (cleaned.isEmpty) return 'media_${DateTime.now().millisecondsSinceEpoch}';
  return cleaned;
}

String _guessMime(String name) {
  final low = name.toLowerCase();
  if (low.endsWith('.jpg') || low.endsWith('.jpeg')) return 'image/jpeg';
  if (low.endsWith('.png')) return 'image/png';
  if (low.endsWith('.webp')) return 'image/webp';
  if (low.endsWith('.gif')) return 'image/gif';
  if (low.endsWith('.mp4')) return 'video/mp4';
  if (low.endsWith('.webm')) return 'video/webm';
  if (low.endsWith('.mov')) return 'video/quicktime';
  if (low.endsWith('.m4a')) return 'audio/mp4';
  if (low.endsWith('.mp3')) return 'audio/mpeg';
  if (low.endsWith('.ogg') || low.endsWith('.opus')) return 'audio/ogg';
  if (low.endsWith('.pdf')) return 'application/pdf';
  return 'application/octet-stream';
}

void _triggerAnchorDownload(String href, String fileName) {
  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final a = doc.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  a.setProperty('href'.toJS, href.toJS);
  a.setProperty('download'.toJS, fileName.toJS);
  a.setProperty('rel'.toJS, 'noopener'.toJS);
  final style = a.getProperty<JSObject>('style'.toJS);
  style.setProperty('display'.toJS, 'none'.toJS);
  final body = doc.getProperty<JSObject>('body'.toJS);
  body.callMethod<JSAny?>('appendChild'.toJS, a);
  a.callMethod<JSAny?>('click'.toJS);
  body.callMethod<JSAny?>('removeChild'.toJS, a);
}

/// ساخت blob URL واقعی از bytes برای پردازش صوت/رسانه در مرورگر (وب).
/// در پلتفرم‌های غیروب همیشه null برمی‌گردد.
String? blobUrlForBytes(List<int> bytes, {String mime = 'application/octet-stream'}) {
  if (bytes.isEmpty) return null;
  try {
    final jsParts = <JSAny>[Uint8List.fromList(bytes).toJS].toJS;
    final opts = JSObject()..setProperty('type'.toJS, mime.toJS);
    final blobCtor = globalContext.getProperty<JSFunction>('Blob'.toJS);
    final blob = blobCtor.callAsConstructor<JSObject>(jsParts, opts);
    final urlObj = globalContext.getProperty<JSObject>('URL'.toJS);
    return urlObj.callMethod<JSString>('createObjectURL'.toJS, blob).toDart;
  } catch (_) {
    return null;
  }
}

Future<MediaDownloadResult> saveMediaFile({
  required String pathOrUrl,
  required String fileName,
}) async {
  final safe = _safeName(fileName);
  try {
    final uri = Uri.parse(pathOrUrl);
    final resp = await Net.client.get(uri).timeout(const Duration(seconds: 60));
    if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
      final bytes = Uint8List.fromList(resp.bodyBytes);
      final jsParts = <JSAny>[bytes.toJS].toJS;
      final opts = JSObject()..setProperty('type'.toJS, _guessMime(safe).toJS);
      final blobCtor = globalContext.getProperty<JSFunction>('Blob'.toJS);
      final blob = blobCtor.callAsConstructor<JSObject>(jsParts, opts);
      final urlObj = globalContext.getProperty<JSObject>('URL'.toJS);
      final blobUrl = urlObj.callMethod<JSString>('createObjectURL'.toJS, blob).toDart;
      _triggerAnchorDownload(blobUrl, safe);
      Future<void>.delayed(const Duration(seconds: 10), () {
        try {
          urlObj.callMethod<JSAny?>('revokeObjectURL'.toJS, blobUrl.toJS);
        } catch (_) {}
      });
      return MediaDownloadResult(true, trf('دانلود «{0}» آغاز شد ✓', [safe]));
    }
  } catch (_) {}
  try {
    _triggerAnchorDownload(pathOrUrl, safe);
    return MediaDownloadResult(true, trf('درخواست دانلود «{0}» ارسال شد ✓', [safe]));
  } catch (_) {
    return       MediaDownloadResult(false, tr('دانلود فایل ناموفق بود.'));
  }
}
