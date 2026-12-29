import 'package:http/http.dart' as http;

/// نسخهٔ پیش‌فرض (fallback) — همان رفتار قبلی: کلاینت ساده.
/// پلتفرم‌های واقعی (اندروید/iOS از net_client_io.dart و وب از
/// net_client_web.dart) این را override می‌کنند.
http.Client createNetClient() => http.Client();