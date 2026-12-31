import 'dart:io';
import 'i18n.dart';
import 'net_client.dart';
import 'package:path_provider/path_provider.dart';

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

/// ساخت blob URL واقعی از bytes برای پردازش صوت/رسانه در مرورگر (وب).
/// در پلتفرم‌های غیروب همیشه null برمی‌گردد.
String? blobUrlForBytes(List<int> bytes, {String mime = 'application/octet-stream'}) {
  return null;
}

Future<MediaDownloadResult> saveMediaFile({
  required String pathOrUrl,
  required String fileName,
}) async {
  final safe = _safeName(fileName);
  try {
    List<int>? bytes;
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      final resp = await Net.client.get(Uri.parse(pathOrUrl)).timeout(const Duration(seconds: 60));
      if (resp.statusCode == 200) bytes = resp.bodyBytes;
    } else {
      final src = File(pathOrUrl);
      if (await src.exists()) bytes = await src.readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) {
      return       MediaDownloadResult(false, tr('فایل در دسترس نیست.'));
    }

    Directory? targetDir;
    if (Platform.isAndroid) {
      final publicDl = Directory('/storage/emulated/0/Download/Bagzadeh');
      try {
        if (!await publicDl.exists()) await publicDl.create(recursive: true);
        final probe = File('${publicDl.path}/.probe');
        await probe.writeAsString('ok');
        await probe.delete();
        targetDir = publicDl;
      } catch (_) {
        final fallbackDl = Directory('/storage/emulated/0/Download');
        try {
          if (await fallbackDl.exists()) {
            targetDir = fallbackDl;
          }
        } catch (_) {}
      }
    }
    targetDir ??= await getDownloadsDirectory();
    targetDir ??= await getApplicationDocumentsDirectory();

    var outFile = File('${targetDir.path}/$safe');
    if (await outFile.exists()) {
      final dot = safe.lastIndexOf('.');
      final stem = dot > 0 ? safe.substring(0, dot) : safe;
      final ext = dot > 0 ? safe.substring(dot) : '';
      outFile = File('${targetDir.path}/${stem}_${DateTime.now().millisecondsSinceEpoch}$ext');
    }
    await outFile.writeAsBytes(bytes, flush: true);
    final displayFolder = Platform.isAndroid && outFile.path.contains('/Download')
        ? tr('پوشهٔ دانلودها')
        : tr('حافظهٔ برنامه');
    return MediaDownloadResult(true, trf('در {0} ذخیره شد ✓', [displayFolder]));
  } catch (_) {
    return       MediaDownloadResult(false, tr('ذخیرهٔ فایل ناموفق بود — از دکمهٔ اشتراک استفاده کنید.'));
  }
}
