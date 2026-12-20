import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'notif.dart';
import 'notify_admin.dart';

class UserSession {
  String id;
  String uid;
  String name;
  String device;
  String ip;
  String city;
  int t;

  /// شناسهٔ پایدار دستگاه (برای گروه‌بندی یک گوشی = یک ردیف)
  String du;
  UserSession({
    required this.id,
    required this.uid,
    this.name = '',
    this.device = '',
    this.ip = '',
    this.city = '',
    this.t = 0,
    this.du = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'uid': uid,
        'n': name,
        'dv': device,
        'ip': ip,
        'ct': city,
        't': t,
        if (du.isNotEmpty) 'du': du,
      };

  static UserSession fromJson(Map<String, dynamic> j) => UserSession(
        id: '${j['id'] ?? ''}',
        uid: '${j['uid'] ?? ''}',
        name: '${j['n'] ?? ''}',
        device: '${j['dv'] ?? ''}',
        ip: '${j['ip'] ?? ''}',
        city: '${j['ct'] ?? ''}',
        t: ((j['t'] ?? 0) as num).toInt(),
        du: '${j['du'] ?? ''}',
      );
}

class Sessions {
  static String? currentId;

  static String deviceLabel() {
    try {
      return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (_) {
      return 'نامشخص';
    }
  }

  static Future<Map<String, String>> _geo() async {
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client
          .getUrl(Uri.parse('https://ipapi.co/json/'));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await resp.transform(utf8.decoder).join();
      client.close();
      final j = jsonDecode(body) as Map<String, dynamic>;
      return {
        'ip': '${j['ip'] ?? ''}',
        'city': '${j['city'] ?? ''}',
      };
    } catch (_) {
      return {'ip': '', 'city': ''};
    }
  }

  static String? _deviceId;

  /// شناسهٔ پایدار و یکتای همین دستگاه — یکبار ساخته می‌شود و با
  /// نصب مجدد/تعویض حساب عوض نمی‌شود (هر گوشی یک ردیف در سشن‌ها)
  static Future<String> deviceId() async {
    if (_deviceId != null && _deviceId!.isNotEmpty) return _deviceId!;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('device_uid') ?? '';
    if (id.isEmpty) {
      id = 'du${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
      await prefs.setString('device_uid', id);
    }
    _deviceId = id;
    return id;
  }

  static Future<bool> deviceBlocked() async {
    try {
      await Blocklist.load();
      if (Blocklist.isBlocked(deviceLabel())) return true;
      final du = await deviceId();
      return Blocklist.isBlocked(du);
    } catch (_) {
      return false;
    }
  }

  /// ثبت نشست جدید هنگام ورود + هشدار چنددستگاهی به مدیر
  static Future<bool> recordLogin(
      {required String uid, required String name}) async {
    if (await deviceBlocked()) return false;
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString('session_id');
    final oldUid = prefs.getString('session_uid');
    if (old != null && old.isNotEmpty && oldUid == uid) {
      currentId = old;
      await checkMultiDevice(uid: uid, name: name);
      return true;
    }
    final geo = await _geo();
    final du = await deviceId();
    final id = 'sn${DateTime.now().millisecondsSinceEpoch}';
    currentId = id;
    await prefs.setString('session_id', id);
    await prefs.setString('session_uid', uid);
    final s = UserSession(
      id: id,
      uid: uid,
      name: name,
      device: deviceLabel(),
      ip: geo['ip'] ?? '',
      city: geo['city'] ?? '',
      t: DateTime.now().millisecondsSinceEpoch,
      du: du,
    );
    await ChatService.post('sessions', {'ty': 'sess', ...s.toJson()});
    await checkMultiDevice(uid: uid, name: name);
    return true;
  }

  static Future<List<UserSession>> all() async {
    final list = await ChatService.syncLatest('sessions', 'sessions_cache', 'id');
    return list
        .where((m) => '${m['ty'] ?? ''}' == 'sess')
        .map(UserSession.fromJson)
        .toList();
  }

  static Future<List<UserSession>> of(String uid) async {
    final list = await Sessions.all();
    return list.where((s) => s.uid == uid).toList()
      ..sort((a, b) => b.t.compareTo(a.t));
  }

  /// هشدار به مدیر اگر کاربر با بیش از یک دستگاه وارد شده باشد
  static Future<void> checkMultiDevice(
      {required String uid, required String name}) async {
    try {
      final list = await of(uid);
      final weekAgo =
          DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      final recent = list.where((s) => s.t > weekAgo).toList();
      // اسم دستگاه = هویت دستگاه (ردیف‌های قدیمی و جدیدِ یک گوشی یکی شمرده شوند)
      final devices = recent.map((s) => s.device).toSet();
      if (devices.length <= 1) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'md_alert_${uid}_${DateTime.now().day}';
      if (prefs.getBool(key) == true) return;
      await prefs.setBool(key, true);
      final detail = recent
          .take(4)
          .map((s) =>
              '• ${s.device} — ${s.city.isEmpty ? s.ip : s.city} (${_fmt(s.t)})')
          .join('\n');
      await sendToAdmin(
        '⚠️ هشدار امنیتی: ورود چند دستگاهی',
        'کاربر «$name» در ۷ روز اخیر با ${devices.length} دستگاه وارد شده است:\n$detail\n\nلطفاً بررسی کنید آیا خودش بوده است.',
        uid: uid,
      );
    } catch (_) {}
  }

  static String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return '${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
