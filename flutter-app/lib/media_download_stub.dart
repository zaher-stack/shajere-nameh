/// نتیجهٔ دانلود رسانه (تصویر، ویدیو، سند یا صدا)
class MediaDownloadResult {
  final bool ok;
  final String message;
  const MediaDownloadResult(this.ok, this.message);
}

Future<MediaDownloadResult> saveMediaFile({
  required String pathOrUrl,
  required String fileName,
}) async {
  return const MediaDownloadResult(false, 'دانلود در این پلتفرم پشتیبانی نمی‌شود.');
}
