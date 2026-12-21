import 'dart:io';
import 'package:flutter/material.dart';

/// نمایش تمام‌صفحهٔ عکس پروفایل با بزرگ‌نمایی انگشتی
///
/// نکته: ترکیب InteractiveViewer + Image.file روی این نسخه از فلاتر
/// تصویر را رندر نمی‌کرد (صفحه سیاه می‌ماند)؛ بنابراین بزرگ‌نمایی با
/// GestureDetector + Transform.scale پیاده شده است.
class PhotoViewerScreen extends StatefulWidget {
  final String path;
  final String title;
  const PhotoViewerScreen({super.key, required this.path, this.title = 'عکس پروفایل'});

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  double _scale = 1.0;
  double _baseScale = 1.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
      ),
      body: Center(
        child: GestureDetector(
          onScaleStart: (_) => _baseScale = _scale,
          onScaleUpdate: (d) {
            setState(() {
              _scale = (_baseScale * d.scale).clamp(1.0, 6.0);
            });
          },
          onScaleEnd: (_) {},
          child: Transform.scale(
            scale: _scale,
            child: Image.file(
              File(widget.path),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => const Padding(
                padding: EdgeInsets.all(24),
                child: Text('عکس در دسترس نیست',
                    style: TextStyle(color: Colors.white70)),
              ),
            ),
          ),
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
