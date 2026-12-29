import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// اندروید/iOS: IOClient با connection pool و connectionTimeout کوتاه.
/// - connectionTimeout=10s: fail-fast؛ retry سمت [Net.withRetry] جبران می‌کند.
/// - maxConnectionsPerHost=8: درخواست‌های موازی بدون صف شدن.
/// (setters قدیمی مثل autoUncompress/persistentConnection/http2Enabled در
/// نسخهٔ جدید Dart حذف/تغییر نام شده‌اند؛ فقط propertyهای پشتیبانی‌شده استفاده می‌شود.)
http.Client createNetClient() {
  try {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 8;
    return IOClient(io);
  } catch (_) {
    return http.Client();
  }
}