import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// اندروید/iOS: IOClient با HTTP/2، persistent connection و connection pool.
/// - connectionTimeout=10s: fail-fast؛ retry سمت [Net.withRetry] جبران می‌کند.
/// - maxConnectionsPerHost=8: درخواست‌های موازی بدون صف شدن.
http.Client createNetClient() {
  try {
    final io = HttpClient(autoUncompress: true)
      ..connectionTimeout = const Duration(seconds: 10)
      ..persistentConnection = true
      ..maxConnectionsPerHost = 8;
    io.http2Enabled = true;
    return IOClient(io);
  } catch (_) {
    return http.Client();
  }
}