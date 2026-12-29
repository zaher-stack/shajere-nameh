import 'package:http/http.dart' as http;

/// وب: package:http روی fetch مرورگر است و pooling/keep-alive را خود
/// مرورگر انجام می‌دهد؛ کلاینت ساده یکدست است.
http.Client createNetClient() => http.Client();