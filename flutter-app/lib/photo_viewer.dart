import 'dart:io';
import 'i18n.dart';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'media_download.dart';

/// نمایش تمام‌صفحهٔ عکس پروفایل با بزرگ‌نمایی روان (InteractiveViewer)
/// سازگار با هر دو نسخه اندروید و وب (کش فوری حافظه، شبکه و فایل محلی).
class PhotoViewerScreen extends StatefulWidget {
  final String path;
  final Uint8List? bytes;
  final String title;
        PhotoViewerScreen({
    super.key,
    required this.path,
    this.bytes,
    String? title,
  }) : title = title ?? tr('عکس پروفایل');

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  int _retry = 0;

  Widget _buildError() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_rounded,
              color: Colors.white54, size: 48),
          const SizedBox(height: 12),
                Text(
            tr('بارگذاری تصویر کامل انجام نشد'),
            style: TextStyle(color: Colors.white70, fontSize: 13.5),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white54),
            ),
            onPressed: () => setState(() => _retry++),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label:       Text(tr('تلاش دوباره')),
          ),
        ],
      ),
    );
  }

  Widget _buildImage() {
    if (widget.bytes != null && widget.bytes!.isNotEmpty) {
      return Image.memory(
        widget.bytes!,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _buildError(),
      );
    }
    final p = widget.path.trim();
    if (p.isEmpty) return _buildError();
    final isNet = kIsWeb ||
        p.startsWith('http://') ||
        p.startsWith('https://') ||
        p.startsWith('blob:') ||
        p.startsWith('data:');
    if (isNet) {
      return Image.network(
        p,
        key: ValueKey('net_${p}_$_retry'),
        fit: BoxFit.contain,
        loadingBuilder: (ctx, child, progress) {
          if (progress == null) return child;
          final total = progress.expectedTotalBytes;
          final val = total != null && total > 0
              ? progress.cumulativeBytesLoaded / total
              : null;
          return Center(
            child: CircularProgressIndicator(
              value: val,
              color: Colors.white70,
            ),
          );
        },
        errorBuilder: (_, __, ___) => _buildError(),
      );
    }
    final file = File(p);
    if (!file.existsSync()) return _buildError();
    return Image.file(
      file,
      key: ValueKey('file_${p}_$_retry'),
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => _buildError(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLocalFile = !kIsWeb &&
        widget.path.isNotEmpty &&
        !widget.path.startsWith('http://') &&
        !widget.path.startsWith('https://');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
        actions: [
          if (widget.path.isNotEmpty)
            IconButton(
              tooltip: tr('دانلود تصویر'),
              icon: const Icon(Icons.download_rounded),
              onPressed: () async {
                final raw = widget.path.split('/').last.split('?').first;
                final name = raw.contains('.')
                    ? raw
                    : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
                final res = await saveMediaFile(
                    pathOrUrl: widget.path, fileName: name);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res.message)),
                  );
                }
              },
            ),
          if (isLocalFile)
            IconButton(
              tooltip: tr('اشتراک‌گذاری'),
              icon: const Icon(Icons.share_rounded),
              onPressed: () async {
                await SharePlus.instance.share(
                  ShareParams(files: [XFile(widget.path)]),
                );
              },
            ),
        ],
      ),
      body: InteractiveViewer(
        minScale: 1.0,
        maxScale: 6.0,
        panEnabled: true,
        scaleEnabled: true,
        child: SizedBox.expand(
          child: Center(child: _buildImage()),
        ),
      ),
      bottomNavigationBar:       SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Center(
            child: Text(
              tr('برای بزرگ‌نمایی دو انگشت بگذارید'),
              style: TextStyle(color: Colors.white54, fontSize: 11.5),
            ),
          ),
        ),
      ),
    );
  }
}
