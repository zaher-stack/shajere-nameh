// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// پاک‌سازی کش قدیمی Service Worker و بارگذاری اجباری آخرین نسخه وب.
/// (مصرف‌کننده‌های فعلی: مسیر دستی «به‌روزرسانی برنامه» و نسخهٔ مینیمال وب)
/// اگر `once=true` باشد، در هر تب فقط یک بار خودکار ریلود می‌کند تا حلقه ایجاد نشود.
/// پیاده‌سازی با package:web تا روی هر دو هدف JS و Wasm کار کند.
Future<void> clearWebCachesAndReload({bool once = false}) async {
  try {
    if (once) {
      if (web.window.sessionStorage.getItem('bgb_sw_reloaded') == '1') return;
      web.window.sessionStorage.setItem('bgb_sw_reloaded', '1');
    }
    final sw = web.window.navigator.serviceWorker;
    if (sw != null) {
      final regs = await sw.getRegistrations().toDart;
      for (var i = 0; i < regs.length; i++) {
        try {
          await regs[i].unregister().toDart;
        } catch (_) {}
      }
    }
    final caches = web.window.caches;
    final keys = await caches.keys().toDart;
    for (var i = 0; i < keys.length; i++) {
      try {
        await caches.delete(keys[i].toDart).toDart;
      } catch (_) {}
    }
  } catch (_) {}
  try {
    final href = web.window.location.href;
    final sep = href.contains('?') ? '&' : '?';
    web.window.location
        .replace('${href.split('#').first}${sep}_r=${DateTime.now().millisecondsSinceEpoch}');
  } catch (_) {
    web.window.location.reload();
  }
}
