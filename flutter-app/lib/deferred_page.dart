import 'package:flutter/material.dart';
import 'theme.dart';

/// بارگذار تنبل (Deferred Loading) برای صفحاتی که در شروع اولیه نیاز نیستند.
/// فایل جاوااسکریپت هر صفحه در وب فقط هنگام بازکردن همان صفحه دانلود می‌شود.
class DeferredPage extends StatefulWidget {
  final Future<void> Function() load;
  final WidgetBuilder builder;
  final String label;
  final bool fullScreen;

  const DeferredPage({
    super.key,
    required this.load,
    required this.builder,
    this.label = 'در حال بارگذاری…',
    this.fullScreen = false,
  });

  @override
  State<DeferredPage> createState() => _DeferredPageState();
}

class _DeferredPageState extends State<DeferredPage> {
  Future<void>? _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  void _retry() {
    setState(() {
      _future = widget.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _future,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.done && !snap.hasError) {
          return widget.builder(ctx);
        }
        if (snap.hasError) {
          return Scaffold(
            backgroundColor: Brand.bg,
            appBar: AppBar(title: const Text('خطا در بارگذاری')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        size: 48, color: Brand.coral),
                    const SizedBox(height: 12),
                    const Text(
                      'بارگذاری این بخش انجام نشد. اتصال اینترنت را بررسی کنید.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('تلاش مجدد'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return Scaffold(
          backgroundColor: Brand.bg,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.label,
                  style: const TextStyle(color: Brand.navy, fontSize: 13.5),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
