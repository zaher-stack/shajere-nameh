// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// پاک‌سازی کش قدیمی Service Worker و بارگذاری اجباری آخرین نسخه وب.
/// اگر `once=true` باشد، در هر تب فقط یک بار خودکار ریلود می‌کند تا حلقه ایجاد نشود.
Future<void> clearWebCachesAndReload({bool once = false}) async {
  try {
    if (once) {
      if (html.window.sessionStorage['bgb_sw_reloaded'] == '1') return;
      html.window.sessionStorage['bgb_sw_reloaded'] = '1';
    }
    final sw = html.window.navigator.serviceWorker;
    if (sw != null) {
      final regs = await sw.getRegistrations();
      for (final r in regs) {
        try {
          await r.unregister();
        } catch (_) {}
      }
    }
    final caches = html.window.caches;
    if (caches != null) {
      final keys = await caches.keys();
      for (final k in keys) {
        try {
          await caches.delete(k);
        } catch (_) {}
      }
    }
  } catch (_) {}
  try {
    final sep = html.window.location.href.contains('?') ? '&' : '?';
    html.window.location
        .replace('${html.window.location.href.split('#').first}${sep}_r=${DateTime.now().millisecondsSinceEpoch}');
  } catch (_) {
    html.window.location.reload();
  }
}
