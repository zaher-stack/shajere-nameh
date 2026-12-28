import 'package:http/http.dart' as http;

/// یک کلاینت HTTP مشترک برای همهٔ درخواست‌های API.
///
/// روی اندروید (IOClient) اتصال‌ها keep-alive و pool می‌شوند و برای هر
/// درخواست TCP+TLS جدید ساخته نمی‌شود — روی VPN با RTT بالا هر handshake
/// جدا چند ثانیه طول می‌کشید. روی وب package:http روی fetch مرورگر است و
/// pooling را خود مرورگر انجام می‌دهد؛ این کلاینت مشترک آنجا هم یکدست است.
class Net {
  static final http.Client _client = http.Client();

  /// کلاینت اشتراکی همهٔ فراخوانی‌های API.
  static http.Client get client => _client;
}
