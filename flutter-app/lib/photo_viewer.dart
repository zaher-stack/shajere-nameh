import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'media_download.dart';

/// نمایش تمام‌صفحهٔ عکس پروفایل با بزرگ‌نمایی انگشتی
///
/// resolve تصویر با listener زنده نگه داشته می‌شود تا هم خطا دیده شود
/// و هم image بعد از اولین فریم dispose نشود (ریشهٔ صفحهٔ سیاه).
class PhotoViewerScreen extends StatefulWidget {
  final String path;
  final String title;
  const PhotoViewerScreen(
      {super.key, required this.path, this.title = 'عکس پروفایل'});

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  double _scale = 1.0;
  double _baseScale = 1.0;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    try {
      // بدون ternary (LUB به Object می‌رسد) — هر شاخه جداگانه resolve شود
      final isNet = kIsWeb ||
          widget.path.startsWith('http://') ||
          widget.path.startsWith('https://');
      if (isNet) {
        _stream =
            NetworkImage(widget.path).resolve(const ImageConfiguration());
      } else {
        _stream =
            FileImage(File(widget.path)).resolve(const ImageConfiguration());
      }
      _listener = ImageStreamListener(
        (info, _) {
          if (mounted) setState(() => _image = info.image);
        },
        onError: (_, __) {
          if (mounted) setState(() => _failed = true);
        },
      );
      _stream!.addListener(_listener!);
    } catch (_) {
      _failed = true;
    }
  }

  @override
  void dispose() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_failed || (_image == null && _stream == null)) {
      content = const Padding(
        padding: EdgeInsets.all(24),
        child: Text('عکس در دسترس نیست',
            style: TextStyle(color: Colors.white70)),
      );
    } else if (_image == null) {
      content = const CircularProgressIndicator(color: Colors.white54);
    } else {
      content = LayoutBuilder(
        builder: (ctx, c) => RawImage(
          image: _image,
          fit: BoxFit.contain,
          width: c.maxWidth,
          height: c.maxHeight,
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            tooltip: 'دانلود تصویر',
            icon: const Icon(Icons.download_rounded),
            onPressed: () async {
              final raw = widget.path.split('/').last.split('?').first;
              final name = raw.contains('.') ? raw : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
              final res = await saveMediaFile(pathOrUrl: widget.path, fileName: name);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(res.message)),
                );
              }
            },
          ),
          if (!kIsWeb && !widget.path.startsWith('http://') && !widget.path.startsWith('https://'))
            IconButton(
              tooltip: 'اشتراک‌گذاری',
              icon: const Icon(Icons.share_rounded),
              onPressed: () async {
                await SharePlus.instance.share(
                  ShareParams(files: [XFile(widget.path)]),
                );
              },
            ),
        ],
      ),
      body: Center(
        child: GestureDetector(
          onScaleStart: (_) => _baseScale = _scale,
          onScaleUpdate: (d) {
            setState(() {
              _scale = (_baseScale * d.scale).clamp(1.0, 6.0);
            });
          },
          child: Transform.scale(scale: _scale, child: content),
        ),
      ),
      bottomNavigationBar: const SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Center(
            child: Text('برای بزرگ‌نمایی دو انگشت بگذارید',
                style: TextStyle(color: Colors.white54, fontSize: 11.5)),
          ),
        ),
      ),
    );
  }
}
