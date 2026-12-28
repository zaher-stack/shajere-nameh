import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'session_cookie.dart';
import 'web_blob_store.dart';

class Session {
  static String myId = '';
  static bool isAdmin = false;

  static String sessionId = '';
  static String authToken = '';

  /// اعتبارنامهٔ ماندگار دستگاه: اثبات بازیابی نشست پس از انقضای توکن کوتاه‌مدت.
  static String deviceCredential = '';

  /// وقتی نشست از بک‌آپ IndexedDB برگردانده شد true می‌شود (وب/iOS).
  static bool restoredFromBackup = false;

  static const String _backupKey = 'session_backup_v1';

  static Map<String, String> authHeaders({bool jsonContent = false}) => {
        if (jsonContent) 'Content-Type': 'application/json',
        if (myId.isNotEmpty) 'X-User-Id': myId,
        if (authToken.isNotEmpty) 'X-Session-Token': authToken,
      };

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    myId = prefs.getString('my_id') ?? '';
    isAdmin = kAdminPersonIds.contains(myId);
    sessionId = prefs.getString('session_id') ?? '';
    authToken = prefs.getString('user_session_token') ?? '';
    deviceCredential = prefs.getString('device_credential') ?? '';
    if (myId.isEmpty && kIsWeb) {
      // روی وب (به‌خصوص آیفون/PWA) ممکن است localStorage پاک شود؛ بک‌آپ نشست
      // در IndexedDB آن را برمی‌گرداند تا کاربر بی‌خودی به صفحهٔ ورود برنگردد.
      try {
        final raw = await WebBlobStore.getBytes(_backupKey);
        if (raw != null && raw.isNotEmpty) {
          final m = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
          final mid = (m['my_id'] as String? ?? '').trim();
          if (mid.isNotEmpty) {
            myId = mid;
            isAdmin = kAdminPersonIds.contains(myId);
            sessionId = (m['session_id'] as String? ?? '').trim();
            authToken = (m['token'] as String? ?? '').trim();
            restoredFromBackup = true;
            await prefs.setString('my_id', myId);
            if (sessionId.isNotEmpty) {
              await prefs.setString('session_id', sessionId);
            }
            if (authToken.isNotEmpty) {
              await prefs.setString('user_session_token', authToken);
            }
            await prefs.setBool('unlocked', true);
          }
        }
      } catch (_) {}
    }
    if (myId.isEmpty && kIsWeb) {
      // لایهٔ سوم ماندگاری نشست: کوکی. سرور آن را ست می‌کند؛ در آیفون هنگام
      // «افزودن به صفحه اصلی» از سافاری به PWA کپی می‌شود و پاک‌سازی
      // localStorage/IndexedDB (قانون هفت‌روزهٔ سافاری یا فشار حافظه) آن را
      // لمس نمی‌کند — پس ورود کاربر آیفون بی‌خودی از دست نمی‌رود.
      try {
        final parsed = parseSessionCookie(await readSessionCookieRaw());
        if (parsed != null) {
          myId = parsed.uid;
          isAdmin = kAdminPersonIds.contains(myId);
          authToken = parsed.token;
          restoredFromBackup = true;
          await prefs.setString('my_id', myId);
          await prefs.setString('user_session_token', authToken);
          await prefs.setBool('unlocked', true);
        }
      } catch (_) {}
    }
    if (myId.isNotEmpty && kIsWeb) {
      await _saveWebBackup(prefs);
      // آینهٔ کوکی (تمدید کشویی عمر) + درخواست «ذخیرهٔ پایدار» از مرورگر تا
      // iOS این origin را در شرایط فشار حافظه پاک نکند.
      if (authToken.isNotEmpty) {
        try {
          await writeSessionCookieRaw(formatSessionCookie(myId, authToken));
        } catch (_) {}
      }
      await requestPersistentStorage();
    }
  }

  static Future<void> _saveWebBackup(SharedPreferences prefs) async {
    if (!kIsWeb || myId.isEmpty) return;
    try {
      final payload = jsonEncode({
        'my_id': myId,
        'session_id': sessionId,
        'token': authToken,
        'unlocked': prefs.getBool('unlocked') ?? false,
      });
      await WebBlobStore.putBytes(
          _backupKey, Uint8List.fromList(utf8.encode(payload)));
    } catch (_) {}
  }

  /// حذف بک‌آپ وب؛ فقط هنگام خروج صریح کاربر صدا زده می‌شود.
  static Future<void> clearWebBackup() async {
    if (!kIsWeb) return;
    try {
      await WebBlobStore.deleteKey(_backupKey);
    } catch (_) {}
    try {
      await clearSessionCookieRaw();
    } catch (_) {}
  }

  /// خواندن دوبارهٔ توکن از ذخیره‌سازی وقتی نسخهٔ حافظه‌ای خالی است
  /// (ایزولهٔ پس‌زمینه یا مسیری که load کامل را ندیده). بدون اثر جانبی.
  static Future<void> refreshTokenFromPrefs() async {
    if (authToken.isNotEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final t = (prefs.getString('user_session_token') ?? '').trim();
      if (t.isNotEmpty) authToken = t;
      if (deviceCredential.isEmpty) {
        final dc = (prefs.getString('device_credential') ?? '').trim();
        if (dc.isNotEmpty) deviceCredential = dc;
      }
      if (myId.isEmpty) {
        myId = (prefs.getString('my_id') ?? '').trim();
      }
    } catch (_) {}
  }

  static Future<void> setAuthToken(String token) async {
    authToken = token.trim();
    final prefs = await SharedPreferences.getInstance();
    if (authToken.isEmpty) {
      await prefs.remove('user_session_token');
    } else {
      await prefs.setString('user_session_token', authToken);
    }
    if (authToken.isNotEmpty) {
      await _saveWebBackup(prefs);
      // آینهٔ کوکی + درخواست ذخیرهٔ پایدار؛ لحظهٔ ورود بهترین زمان تعامل
      // کاربر برای اعطای حالت پایدار در WebKit است.
      final cookieUid =
          myId.isNotEmpty ? myId : (prefs.getString('my_id') ?? '').trim();
      if (cookieUid.isNotEmpty) {
        try {
          await writeSessionCookieRaw(
              formatSessionCookie(cookieUid, authToken));
        } catch (_) {}
      }
      await requestPersistentStorage();
    }
  }

  static Future<void> setDeviceCredential(String cred) async {
    deviceCredential = cred.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (deviceCredential.isEmpty) {
        await prefs.remove('device_credential');
      } else {
        await prefs.setString('device_credential', deviceCredential);
      }
    } catch (_) {}
  }

  static void reset() {
    myId = '';
    isAdmin = false;
    sessionId = '';
    authToken = '';
    deviceCredential = '';
    restoredFromBackup = false;
  }
}
