import 'i18n.dart';
/// نتیجهٔ دانلود رسانه (تصویر، ویدیو، سند یا صدا)
class MediaDownloadResult {
  final bool ok;
  final String message;
  const MediaDownloadResult(this.ok, this.message);
}

/// ساخت blob URL واقعی از bytes برای پردازش صوت/رسانه در مرورگر (وب).
/// در پلتفرم‌های غیروب همیشه null برمی‌گردد.
String? blobUrlForBytes(List<int> bytes, {String mime = 'application/octet-stream'}) {
  return null;
}

Future<MediaDownloadResult> saveMediaFile({
  required String pathOrUrl,
  required String fileName,
}) async {
  return       MediaDownloadResult(false, tr('دانلود در این پلتفرم پشتیبانی نمی‌شود.'));
}
