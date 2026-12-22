import 'dart:io';
import 'package:flutter/material.dart';

/// نمایش تمام‌صفحهٔ عکس پروفایل با بزرگ‌نمایی انگشتی
///
/// نکته: روی این نسخه از فلاتر `Image.file` در این صفحه رندر نمی‌شد
/// (صفحه سیاه می‌ماند)؛ بنابراین از مکانیزم `DecorationImage` استفاده
/// می‌شود — همان روشی که آواتار صفحهٔ خانه با آن عکس را نشان می‌دهد.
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
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
      ),
      body: LayoutBuilder(
        builder: (ctx, c) => Center(
          child: GestureDetector(
            onScaleStart: (_) => _baseScale = _scale,
            onScaleUpdate: (d) {
              setState(() {
                _scale = (_baseScale * d.scale).clamp(1.0, 6.0);
              });
            },
            child: Transform.scale(
              scale: _scale,
              child: _failed
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('عکس در دسترس نیست',
                          style: TextStyle(color: Colors.white70)),
                    )
                  : Container(
                      width: c.maxWidth,
                      height: c.maxHeight,
                      decoration: BoxDecoration(
                        image: DecorationImage(
                          image: FileImage(File(widget.path)),
                          fit: BoxFit.contain,
                          onError: (_, __) {
                            if (mounted && !_failed) {
                              setState(() => _failed = true);
                            }
                          },
                        ),
                      ),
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
