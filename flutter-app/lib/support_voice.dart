/// ضبط پیام صوتی برای «ارتباط با مدیر» — پیاده‌سازی متناسب با پلتفرم:
/// موبایل: بستهٔ record (m4a) — وب: MediaRecorder مرورگر (webm).
export 'support_voice_io.dart'
    if (dart.library.js_interop) 'support_voice_web.dart';
