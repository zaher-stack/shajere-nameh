import 'dart:async';
import 'i18n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'theme.dart';
import 'web_cache_stub.dart'
    if (dart.library.js_interop) 'web_cache_web.dart';

/// بارگذار تنبل (Deferred Loading) برای صفحاتی که در شروع اولیه نیاز نیستند.
/// در وب اگر کش قدیمی Service Worker باعث عدم تطابق chunk یا معطلی شود،
/// پس از تایم‌اوت/خطا گزینه‌ی به‌روزرسانی به آخرین نسخه و رفرش امن را نشان می‌دهد.
class DeferredPage extends StatefulWidget {
  final Future<void> Function() load;
  final WidgetBuilder builder;
  final String label;
  final bool fullScreen;

        DeferredPage({
    super.key,
    required this.load,
    required this.builder,
    String? label,
    this.fullScreen = false,
  }) : label = label ?? tr('در حال بارگذاری…');

  @override
  State<DeferredPage> createState() => _DeferredPageState();
}

class _DeferredPageState extends State<DeferredPage> {
  Future<void>? _future;
  bool _timedOut = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timedOut = false;
    final f = widget.load().timeout(const Duration(seconds: 15));
    _future = f;
    f.then((_) {
      _timer?.cancel();
    }).catchError((e) {
      _timer?.cancel();
      if (kIsWeb && mounted) {
        final msg = '$e'.toLowerCase();
        if (msg.contains('loading') ||
            msg.contains('chunk') ||
            msg.contains('deferred') ||
            msg.contains('timeout') ||
            msg.contains('failed')) {
          clearWebCachesAndReload(once: true);
        }
      }
    });
    _timer = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _timedOut = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _retry() {
    setState(() {
      _start();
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
        if (snap.hasError || _timedOut) {
          return Scaffold(
            backgroundColor: Brand.bg,
            appBar: AppBar(title:       Text(tr('خطا در بارگذاری'))),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        size: 48, color: Brand.coral),
                    const SizedBox(height: 12),
                    Text(
                      kIsWeb
                          ? tr('بارگذاری این بخش انجام نشد. ممکن است نسخه‌ی قدیمی در کش مرورگر مانده باشد.')
                          : tr('بارگذاری این بخش انجام نشد. اتصال اینترنت را بررسی کنید.'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: _retry,
                          icon: const Icon(Icons.refresh_rounded),
                          label:       Text(tr('تلاش مجدد')),
                        ),
                        if (kIsWeb)
                          OutlinedButton.icon(
                            onPressed: () => clearWebCachesAndReload(once: false),
                            icon: const Icon(Icons.system_update_rounded),
                            label:       Text(tr('به‌روزرسانی به آخرین نسخه')),
                          ),
                      ],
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
