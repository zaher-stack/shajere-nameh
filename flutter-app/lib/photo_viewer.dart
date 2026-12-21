import 'dart:io';
import 'package:flutter/material.dart';

/// نمایش تمام‌صفحهٔ عکس پروفایل با بزرگ‌نمایی انگشتی
class PhotoViewerScreen extends StatelessWidget {
  final String path;
  final String title;
  const PhotoViewerScreen({super.key, required this.path, this.title = 'عکس پروفایل'});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontSize: 15)),
      ),
      body: GestureDetector(
        onDoubleTap: () {},
        child: Center(
          child: InteractiveViewer(
            maxScale: 6,
            minScale: 1,
            child: Image.file(
              File(path),
              fit: BoxFit.contain,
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
