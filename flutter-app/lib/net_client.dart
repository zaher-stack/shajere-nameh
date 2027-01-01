import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'net_client_stub.dart'
    if (dart.library.io) 'net_client_io.dart'
    if (dart.library.js_interop) 'net_client_web.dart';

/// یک کلاینت HTTP مشترک برای همهٔ درخواست‌های API.
///
/// روی اندروید (IOClient) اتصال‌ها keep-alive و pool می‌شوند و برای هر
/// درخواست TCP+TLS جدید ساخته نمی‌شود — روی VPN با RTT بالا هر handshake
/// جدا چند ثانیه طول می‌کشید. روی وب package:http روی fetch مرورگر است و
/// pooling را خود مرورگر انجام می‌دهد؛ این کلاینت مشترک آنجا هم یکدست است.
///
/// ارتقای پایداری (نسخه ۱.۱۷.۲۴):
/// - IOClient اندروید با HTTP/2 و persistent connection و maxConnections=8.
/// - [apiGet] / [apiPost]: retry خودکار با backoff نمایی و jitter فقط برای
///   خطاهای شبکه و 5xx/408/429 — fail-fast با timeout کوتاه (پیش‌فرض ۱۰
///   ثانیه) تا کاربر کمترین معطلی را داشته باشد؛ در صورت شکست، retry سریع
///   جبران می‌کند نه timeout بلند.
class Net {
  static http.Client? _client;

  /// کلاینت اشتراکی همهٔ فراخوانی‌های API.
  static http.Client get client => _client ??= createNetClient();

  /// بستن اجباری کلاینت فعلی و ساخت کلاینت تازه در درخواست بعدی.
  /// وقتی روی یک تونل/VPN بیمار، درخواست‌های timeout‌شده با Future.timeout
  /// لغو نمی‌شوند و سوکت‌هایشان در pool می‌مانند (حداکثر ۸ تا برای هر
  /// میزبان)؛ بعد از چند دور شکست، pool با اتصال‌های زامبی پر می‌شود و
  /// هیچ درخواست تازه‌ای به شبکه نمی‌رسد. این ریست، راه خودترمیمی است.
  static void resetClient() {
    try {
      _client?.close();
    } catch (_) {}
    _client = null;
  }

  // ===== Retry با fail-fast =====

  /// timeout پیش‌فرض هر درخواست API: کوتاه تا کاربر معطل نماند؛ در صورت
  /// شکست، retry سریع‌تر از انتظار طولانیِ کاربر جبران می‌کند.
  static const Duration defaultTimeout = Duration(seconds: 10);

  /// تلاش‌های مجدد (بعد از تلاش اول): ۲ تلاش اضافه.
  static const int defaultRetries = 2;

  /// آیا این کد وضعیت باید دوباره تلاش شود؟ (5xx، 408 و 429 بله)
  static bool retryableStatus(int status) =>
      status >= 500 || status == 408 || status == 429;

  /// تلاش مجدد با backoff نمایی + jitter (۵۰۰ms پایه، سقف ۳ ثانیه).
  /// فقط برای خطاهای شبکه و وضعیت‌های retryable — 4xx فوری برمی‌گردد.
  static Future<http.Response> withRetry(
    Future<http.Response> Function() once, {
    Duration timeout = defaultTimeout,
    int retries = defaultRetries,
  }) async {
    for (var attempt = 0;; attempt++) {
      try {
        final resp = await once().timeout(timeout);
        if (!retryableStatus(resp.statusCode) || attempt >= retries) {
          return resp;
        }
      } catch (_) {
        if (attempt >= retries) rethrow;
      }
      final backoffMs = min(3000, 500 * (1 << attempt)) + Random().nextInt(250);
      await Future<void>.delayed(Duration(milliseconds: backoffMs));
    }
  }

  /// GET با retry و timeout پیش‌فرض (برای همهٔ فراخوانی‌های API).
  static Future<http.Response> apiGet(Uri url, {
    Map<String, String>? headers,
    Duration timeout = defaultTimeout,
    int retries = defaultRetries,
  }) {
    return withRetry(
      () => client.get(url, headers: headers),
      timeout: timeout,
      retries: retries,
    );
  }

  /// POST با retry و timeout پیش‌فرض (بدنه JSON یا فیلدها).
  static Future<http.Response> apiPost(Uri url, {
    Object? body,
    Map<String, String>? headers,
    Duration timeout = defaultTimeout,
    int retries = defaultRetries,
  }) {
    return withRetry(
      () => client.post(url, body: body, headers: headers),
      timeout: timeout,
      retries: retries,
    );
  }
}