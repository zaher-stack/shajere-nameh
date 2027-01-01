import 'dart:convert';
import 'i18n.dart';
import 'package:flutter/foundation.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'data.dart';
import 'chat_transport.dart';
import 'device_ua.dart';
import 'net_client.dart';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'notif.dart';
import 'notify_admin.dart';
import 'funds.dart';
import 'session.dart';
import 'channels.dart';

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

  /// شناسهٔ دعوت‌کننده و نحوهٔ ورود این دستگاه (برای بررسی امنیتی)
  String inv;
  String em;

  /// کلید هویت دستگاه (سریال‌محور یا مدل‌محور) و سریال دستگاه
  String dk;
  String ds;

  UserSession({
    required this.id,
    required this.uid,
    this.name = '',
    this.device = '',
    this.ip = '',
    this.city = '',
    this.t = 0,
    this.du = '',
    this.inv = '',
    this.em = '',
    this.dk = '',
    this.ds = '',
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
        if (inv.isNotEmpty) 'inv': inv,
        if (em.isNotEmpty) 'em': em,
        if (dk.isNotEmpty) 'dk': dk,
        if (ds.isNotEmpty) 'ds': ds,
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
        inv: '${j['inv'] ?? ''}',
        em: '${j['em'] ?? ''}',
        dk: '${j['dk'] ?? ''}',
        ds: '${j['ds'] ?? ''}',
      );
}

class Sessions {
  static String? currentId;

  static String deviceLabel() {
    if (kIsWeb) return tr('مرورگر وب');
    try {
      final os = Platform.operatingSystem.toLowerCase();
      final raw = Platform.operatingSystemVersion.trim();
      if (os == 'android') {
        final clean = raw.replaceAll(RegExp(r'\s*\(.*\)$'), '').trim();
        return clean.isNotEmpty ? trf('گوشی اندروید · {0}', [clean]) : tr('گوشی اندروید');
      }
      if (os == 'ios') return tr('آیفون (iOS)');
      return '$os ${raw.split(' ').first}';
    } catch (_) {
      return tr('نامشخص');
    }
  }

  /// مدل دقیق دستگاه برای نمایش در پنل مدیریت (مثل «SM-G991B»).
  /// از device_info_plus می‌گیرد؛ در وب یا در صورت عدم دسترسی،
  /// به deviceLabel م پسرفت می‌کند.
  static Future<String> deviceModel() async {
    if (kIsWeb) return tr('مرورگر وب');
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.operatingSystem.toLowerCase() == 'android') {
        final ai = await plugin.androidInfo;
        final model = ai.model.toString().trim();
        if (model.isNotEmpty) return model;
      } else if (Platform.operatingSystem.toLowerCase() == 'ios') {
        final ii = await plugin.iosInfo;
        final model = ii.model.toString().trim();
        if (model.isNotEmpty) return model;
      }
    } catch (_) {}
    return deviceLabel();
  }

  static String webModelFromUA(String ua) {
    final str = ua.trim();
    if (str.isEmpty) return '';
    if (str.contains('iPhone')) return 'iPhone';
    if (str.contains('iPad')) return 'iPad';
    final m = RegExp(r'Android [^;]+;\s*([^;)]+?)(?:\s+Build/|\))').firstMatch(str);
    if (m != null) {
      var model = (m.group(1) ?? '').trim();
      model = model.replaceAll(RegExp(r'\s+Build/.*$'), '').trim();
      if (model.isNotEmpty) return model;
    }
    return '';
  }

  /// هویت دقیق دستگاه: مدل + سریال/شناسهٔ سخت‌افزاری (key)؛
  /// تا همان گوشی با برنامهٔ نصبی و با وب یک دستگاه شناخته شود.
  static Future<Map<String, String>> deviceIdentity() async {
    try {
      if (kIsWeb) {
        final model = webModelFromUA(webUserAgent());
        final du = await deviceId();
        return {
          'model': model,
          'serial': '',
          'key': model.isNotEmpty ? 'model:${model.toLowerCase()}' : 'du:$du',
        };
      }
      final plugin = DeviceInfoPlugin();
      final os = Platform.operatingSystem.toLowerCase();
      if (os == 'android') {
        final ai = await plugin.androidInfo;
        final model = ai.model.toString().trim();
        var serial = '';
        try {
          final v = (ai as dynamic).androidId;
          if (v != null) serial = '$v'.trim();
        } catch (_) {}
        final du = await deviceId();
        final key = serial.isNotEmpty && serial != 'unknown'
            ? 'sn:$serial'
            : (model.isNotEmpty ? 'model:${model.toLowerCase()}' : 'du:$du');
        return {'model': model, 'serial': serial, 'key': key};
      } else if (os == 'ios') {
        final ii = await plugin.iosInfo;
        final model = ii.model.toString().trim();
        var serial = '';
        try {
          final v = (ii as dynamic).identifierForVendor;
          if (v != null) serial = '$v'.trim();
        } catch (_) {}
        final du = await deviceId();
        final key = serial.isNotEmpty
            ? 'sn:$serial'
            : (model.isNotEmpty ? 'model:${model.toLowerCase()}' : 'du:$du');
        return {'model': model, 'serial': serial, 'key': key};
      }
    } catch (_) {}
    final du = await deviceId();
    return {'model': deviceLabel(), 'serial': '', 'key': 'du:$du'};
  }

  static String deviceKeyOf(UserSession s) {
    if (s.dk.startsWith('sn:') || s.dk.startsWith('model:')) return s.dk;
    if (s.dk.isNotEmpty) return s.dk;
    if (s.ds.isNotEmpty) return 'sn:${s.ds}';
    if (s.du.isNotEmpty) {
      final dev = s.device.trim();
      if (dev.isNotEmpty && dev != tr('مرورگر وب') && !dev.contains('اندروید')) {
        return 'model:${dev.toLowerCase()}';
      }
      return s.du;
    }
    if (s.device.isNotEmpty) return 'model:${s.device.trim().toLowerCase()}';
    return s.id;
  }

  static String entryMethodLabel(String em) {
    final v = em.trim();
    switch (v) {
      case 'telegram_bot':
      case 'telegram':
        return tr('تلگرام');
      case 'invite_code':
        return tr('کد دعوت');
      case 'verified_identity':
        return tr('احراز هویت پله‌ای');
      case 'wizard':
        return tr('ورود قدم‌به‌قدم');
      case 'device_credential':
        return tr('ورود با اعتبار دستگاه');
      case 'session_rotation':
        return tr('تمدید نشست');
      default:
        return v;
    }
  }

  static Future<Map<String, String>> _geo() async {
    try {
      final resp = await Net.client.get(Uri.parse('https://ipapi.co/json/'))
          .timeout(const Duration(seconds: 8));
      final body = resp.body;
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
      final dl = deviceLabel();
      if (!kIsWeb && dl != 'نامشخص' && dl != tr('نامشخص') && Blocklist.isBlocked(dl)) return true;
      final du = await deviceId();
      if (Blocklist.isBlocked(du)) return true;
      final ident = await deviceIdentity();
      final k = (ident['key'] ?? '').trim();
      if (k.isNotEmpty && Blocklist.isBlocked(k)) return true;
      final ser = (ident['serial'] ?? '').trim();
      if (ser.isNotEmpty && Blocklist.isBlocked(ser)) return true;
      final model = (ident['model'] ?? '').trim();
      if (!kIsWeb && model.isNotEmpty && Blocklist.isBlocked(model)) return true;
      return false;
    } catch (_) {
      return false;
    }
  }

  /// ثبت نشست جدید هنگام ورود + هشدار چنددستگاهی به مدیر
  static Future<bool> recordLogin(
      {required String uid, required String name}) async {
    // شناسهٔ خالی یعنی هنوز وارد نشده — ردیف بی‌هویت نساز (منشأ ردیف‌های uid خالی)
    if (uid.isEmpty) return false;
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
    final inv = (prefs.getString('inviter') ?? '').trim();
    final em = entryMethodLabel(
        (prefs.getString('entry_method') ?? '').trim().isNotEmpty
            ? prefs.getString('entry_method')!
            : (inv.isNotEmpty ? 'invite_code' : 'ورود مستقیم'));
    final id = 'sn${DateTime.now().millisecondsSinceEpoch}';
    currentId = id;
    await prefs.setString('session_id', id);
    await prefs.setString('session_uid', uid);
    final ident = await deviceIdentity();
    final deviceLabel = (ident['model'] ?? '').trim().isNotEmpty
        ? ident['model']!
        : await deviceModel();
    final s = UserSession(
      id: id,
      uid: uid,
      name: name,
      device: deviceLabel,
      dk: ident['key'] ?? '',
      ds: ident['serial'] ?? '',
      ip: geo['ip'] ?? '',
      city: geo['city'] ?? '',
      t: DateTime.now().millisecondsSinceEpoch,
      du: du,
      inv: inv,
      em: em,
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

  static Future<Set<String>> trustedDeviceKeys(String uid) async {
    final out = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('trusted_device_keys_$uid') ?? '';
      if (raw.isNotEmpty) {
        out.addAll(raw.split('|').where((e) => e.isNotEmpty));
      }
    } catch (_) {}
    try {
      final list =
          await ChatService.syncLatest('sessions', 'sessions_cache', 'id');
      for (final m in list) {
        if ('${m['ty'] ?? ''}' == 'trust' && '${m['uid'] ?? ''}' == uid) {
          final dv = '${m['dv'] ?? ''}'.trim();
          if (dv.isNotEmpty) out.add(dv);
        }
      }
    } catch (_) {}
    return out;
  }

  static Future<void> _saveTrustedLocal(String uid, String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cur = (prefs.getString('trusted_device_keys_$uid') ?? '')
          .split('|')
          .where((e) => e.isNotEmpty)
          .toSet();
      cur.add(key);
      await prefs.setString('trusted_device_keys_$uid', cur.join('|'));
    } catch (_) {}
  }

  /// «خودم هستم»: دستگاه به فهرست مورد اعتماد کاربر اضافه می‌شود.
  static Future<bool> trustDevice(
      {required String uid,
      required String deviceKey,
      String model = '',
      String serial = ''}) async {
    final key = deviceKey.trim();
    if (key.isEmpty) return false;
    await _saveTrustedLocal(uid, key);
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase != null) {
        await Net.client
            .post(Uri.parse('$apiBase/me/devices/trust'),
                headers: Session.authHeaders(jsonContent: true),
                body: jsonEncode(
                    {'device_key': key, 'model': model, 'serial': serial}))
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {}
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await ChatService.post('sessions', {
        'ty': 'trust',
        'id': 'trust_${uid}_${key.hashCode}',
        'uid': uid,
        'dv': key,
        't': now,
      });
    } catch (_) {}
    return true;
  }

  /// «من نبودم»: بلاک سروری دستگاه + خروج فوری نشست‌هایش + گزارش به مدیر.
  static Future<bool> reportSuspectDevice(
      {required String uid,
      required String deviceKey,
      String model = '',
      String serial = '',
      String du = ''}) async {
    final key = deviceKey.trim();
    if (key.isEmpty) return false;
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase != null) {
        await Net.client
            .post(Uri.parse('$apiBase/me/devices/report-suspect'),
                headers: Session.authHeaders(jsonContent: true),
                body: jsonEncode({
                  'device_key': key,
                  'model': model,
                  'serial': serial,
                  'du': du,
                }))
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {}
    try {
      await Blocklist.block(model.trim().isNotEmpty ? model.trim() : key,
          Session.myId,
          du: du);
    } catch (_) {}
    try {
      await Blocklist.block(key, Session.myId);
    } catch (_) {}
    try {
      final userName = AppData.instance.byId(uid)?.displayName ?? uid;
      final when = FundRegistry.faJalaliDateTime(DateTime.now());
      final serialTxt =
          serial.trim().isNotEmpty ? serial.trim() : tr('نامشخص');
      await sendToAdmin(
        tr('🚫 گزارش دستگاه مشکوک'),
        trf(
            'کاربر «{0}» ({1}) گزارش داده است که ورود از دستگاه زیر متعلق به او نیست؛ دستگاه فوراً مسدود و نشست‌های آن از حساب خارج شد.\n\nمدل دستگاه: {2}\nسریال دستگاه: {3}\nشناسهٔ دستگاه: {4}\nزمان گزارش: {5}\n\nاین دستگاه در فهرست مسدودشده‌های مدیر قرار گرفت و با هیچ شماره‌ای امکان ورود ندارد.',
            [
              userName,
              uid,
              model.trim().isNotEmpty ? model.trim() : tr('نامشخص'),
              serialTxt,
              key,
              when,
            ]),
        uid: uid,
      );
    } catch (_) {}
    return true;
  }

  /// هشدار ورود چند‌دستگاهی: یک دستگاه ناشناس و اعتماد‌نشده در ۷ روز اخیر
  static Future<void> checkMultiDevice(
      {required String uid, required String name}) async {
    try {
      final list = await of(uid);
      final weekAgo =
          DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      final recent = list.where((s) => s.t > weekAgo).toList();
      final trusted = await trustedDeviceKeys(uid);
      final byKey = <String, List<UserSession>>{};
      for (final sess in recent) {
        byKey.putIfAbsent(deviceKeyOf(sess), () => []).add(sess);
      }
      if (byKey.length <= 1) return;
      final ident = await deviceIdentity();
      final currentKey = (ident['key'] ?? '').trim();
      UserSession? suspect;
      for (final sess in recent) {
        final k = deviceKeyOf(sess);
        if (k == currentKey) continue;
        if (trusted.contains(k)) continue;
        if (suspect == null || sess.t > suspect.t) suspect = sess;
      }
      if (suspect == null &&
          currentKey.isNotEmpty &&
          !trusted.contains(currentKey)) {
        for (final sess in recent) {
          if (deviceKeyOf(sess) == currentKey &&
              (suspect == null || sess.t > suspect!.t)) {
            suspect = sess;
          }
        }
      }
      if (suspect == null) return;
      final suspectKey = deviceKeyOf(suspect);
      final prefs = await SharedPreferences.getInstance();
      final dayKey =
          'md_alert_${uid}_${suspectKey.hashCode}_${DateTime.now().day}';
      if (prefs.getBool(dayKey) == true) return;
      await prefs.setBool(dayKey, true);
      final detail = recent
          .take(6)
          .map((sess) =>
              '• ${sess.device}${sess.ds.trim().isNotEmpty ? ' (${sess.ds.trim()})' : ''} — ${sess.city.isEmpty ? sess.ip : sess.city} (${_fmt(sess.t)})')
          .join('\n');
      await sendToAdmin(
        tr('⚠️ هشدار امنیتی: ورود چند دستگاهی'),
        trf('کاربر «{0}» در ۷ روز اخیر با {1} دستگاه وارد شده است:\n{2}\n\nدستگاه جدید: {3} ({4})\n\nلطفاً بررسی کنید آیا خودش بوده است.', [name, byKey.length, detail, suspect.device, suspectKey]),
        uid: uid,
      );
      await _notifyUserMultiDevice(uid, name, byKey.length, detail, suspect);
    } catch (_) {}
  }

  /// هشدار چند‌دستگاهی به خود کاربر: پیام چت از نام مدیر با دو گزینهٔ
  /// «خودم هستم» و «من نبودم؛ این دستگاه بلاک شود» (دکمه‌ها در حباب پیام).
  static Future<void> _notifyUserMultiDevice(String uid, String name,
      int deviceCount, String detail, UserSession suspect) async {
    if (uid.isEmpty) return;
    final adminId = adminPersonId().isNotEmpty
        ? adminPersonId()
        : (Session.myId.isNotEmpty ? Session.myId : 'ADMIN');
    final managerName =
        AppData.instance.byId(adminId)?.displayName ?? tr('مدیر');
    final dmCh = dmChannelId(adminId, uid);
    final now = DateTime.now().millisecondsSinceEpoch;
    final suspectKey = deviceKeyOf(suspect);
    final question = trf(
        'حساب شما در ۷ روز اخیر با {0} دستگاه وارد شده است:\n\n{1}\n\nدستگاه جدید: {2}\n\nاگر این ورود از طرف خودتان بوده است، روی «خودم بودم» بزنید تا این دستگاه مورد اعتماد شود. اگر شما نبودید، روی «من نبودم؛ بلاک شود (ورود غیرمجاز)» بزنید تا دستگاه فوراً مسدود، از حساب خارج و گزارش آن برای مدیر ارسال شود.',
        [deviceCount, detail, suspect.device]);
    try {
      await ChatService.post(dmCh, {
        'ty': 'msg',
        'k': 'mdchk_${now}_$uid',
        'id': 'mdchk_${now}_$uid',
        'n': managerName,
        'x': question,
        'i': adminId,
        't': now,
        'mdact': '1',
        'mduid': uid,
        'mdkey': suspectKey,
        'mdmodel': suspect.device,
        'mdserial': suspect.ds,
        'mddu': suspect.du,
      });
    } catch (_) {}
    if (!kIsWeb) {
      try {
        await NotifService.showAlert(
          tr('هشدار ورود چند دستگاهی'),
          trf('این حساب با {0} دستگاه وارد شده است. لطفاً در چت پاسخ دهید.', [deviceCount]),
        );
      } catch (_) {}
    }
  }

  static String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return FundRegistry.faJalaliDateTime(d);
  }
}
