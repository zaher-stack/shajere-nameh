import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'channels.dart';
import 'chat.dart';
import 'session.dart';
import 'funds.dart';

/// سکوت/باصدا برای کانال‌ها، گروه‌ها و اشخاص
class MuteStore {
  static Set<String> ids = {};

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('muted') ?? '[]';
    try {
      ids = Set<String>.from(
          (jsonDecode(raw) as List).map((e) => '$e'));
    } catch (_) {
      ids = {};
    }
  }

  static Future<void> toggle(String id) async {
    if (id.isEmpty) return;
    if (ids.contains(id)) {
      ids.remove(id);
    } else {
      ids.add(id);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('muted', jsonEncode(ids.toList()));
  }

  static bool isMuted(String id) => ids.contains(id);
}

/// نوتیفیکیشن و نشان خوانده‌نشده‌ها
class NotifService {
  static bool enabled = true;
  static bool sound = true;
  static Timer? _timer;
  static final Map<String, int> _lastNotified = {};
  static final Set<String> _notifiedKeys = {}; // شناسه پیام‌های اعلان‌شده — هیچ تکراری نباید برود
  static bool _inited = false;
  static final _plugin = FlutterLocalNotificationsPlugin();

  static Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    enabled = prefs.getBool('notif_enabled') ?? true;
    sound = prefs.getBool('notif_sound') ?? true;
    // پایدارسازی «آخرین اطلاع‌رسانی‌شدهٔ هر کانال» بین ورودها و اجراها
    try {
      final raw = prefs.getString('notified_map') ?? '{}';
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _lastNotified.clear();
      m.forEach((k, v) {
        if (v is num) _lastNotified[k] = v.toInt();
      });
    } catch (_) {}
    try {
      final rawK = prefs.getString('notified_keys') ?? '[]';
      _notifiedKeys
        ..clear()
        ..addAll((jsonDecode(rawK) as List).map((e) => '$e'));
    } catch (_) {}
  }

  static Future<void> _saveNotified() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('notified_map', jsonEncode(_lastNotified));
      var keys = _notifiedKeys.toList();
      if (keys.length > 800) {
        keys = keys.sublist(keys.length - 800);
        _notifiedKeys
          ..clear()
          ..addAll(keys);
      }
      await prefs.setString('notified_keys', jsonEncode(keys));
    } catch (_) {}
  }

  static Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_enabled', enabled);
    await prefs.setBool('notif_sound', sound);
  }

  static Future<void> start() async {
    await loadSettings();
    await MuteStore.load();
    if (!_inited) {
      _inited = true;
      try {
        const settings = InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'));
        await _plugin.initialize(settings);
      } catch (_) {}
      // با هر بازگشت برنامه به پس‌زمینه، بلافاصله پیام‌های جدید بررسی شود
      try {
        WidgetsBinding.instance.addObserver(_LifecycleWatcher());
      } catch (_) {}
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => pollOnce());
    Future.delayed(const Duration(seconds: 5), pollOnce);
  }

  static Future<void> pollOnce() async {
    if (!enabled) return;
    try {
      final me = Session.myId;
      if (me.isEmpty) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final chans = <String>['public'];
      for (final c in ChannelRegistry.channels) {
        if (!c.deleted && ChannelRegistry.isMember(c, me)) chans.add(c.id);
      }
      final dms = await DmStore.list();
      for (final d in dms) {
        chans.add(dmChannelId(me, d));
      }
      final prefs = await SharedPreferences.getInstance();
      var changed = false;
      for (final ch in chans) {
        if (MuteStore.isMuted(ch)) continue;
        final msgs = await ChatService.poll(ch, sinceHours: 6);
        if (!_lastNotified.containsKey(ch)) {
          // اولین دیدنِ کانال: پایه = حالا → پیام‌های قدیمی هرگز اعلان نمی‌شوند
          _lastNotified[ch] = nowMs;
          changed = true;
          continue;
        }
        var floor = _lastNotified[ch]!;
        final readAt = prefs.getInt('read_$ch') ?? 0;
        if (readAt > floor) floor = readAt;
        var newest = floor;
        for (final m in msgs) {
          // فقط پیام واقعی — رسید «خوانده شد»، حضور و... اعلان نمی‌شوند
          final ty = '${m['ty'] ?? ''}';
          if (ty.isNotEmpty && ty != 'msg') continue;
          final mk = '${m['k'] ?? ''}';
          if (mk.isNotEmpty && _notifiedKeys.contains(mk)) continue; // بدون هیچ نوتیف تکراری
          final t = ((m['t'] ?? 0) as num).toInt();
          if (t > newest) newest = t;
          if (t <= floor) continue;
          final sender = '${m['i'] ?? ''}';
          if (sender == me) continue;
          // پیام‌های هدف‌دار (مثلاً اطلاع تأیید مدیر) فقط به گیرنده نمایش داده شوند
          final to = '${m['to'] ?? ''}';
          if (to.isNotEmpty && to != me) continue;
          final body = '${m['x'] ?? ''}';
          final img = '${m['img'] ?? ''}';
          final aud = '${m['aud'] ?? ''}';
          // بدون محتوا → بدون اعلان بی‌دلیل
          if (body.isEmpty && img.isEmpty && aud.isEmpty) continue;
          await _show(
              '${m['n'] ?? 'پیام جدید'}',
              body.isNotEmpty
                  ? body
                  : (img.isNotEmpty ? 'تصویر فرستاد' : 'پیام صوتی فرستاد'));
          if (mk.isNotEmpty && _notifiedKeys.add(mk)) changed = true;
        }
        if (newest != _lastNotified[ch]) {
          _lastNotified[ch] = newest;
          changed = true;
        }
      }
      if (changed) await _saveNotified();
    } catch (_) {}
  }

  static Future<void> _onResume() async {
    await Future.delayed(const Duration(milliseconds: 600));
    await pollOnce();
  }

  static Future<void> _show(String title, String body) async {
    try {
      await _plugin.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails('chat', 'پیام‌ها',
              importance: Importance.high,
              priority: Priority.high,
              playSound: sound),
        ),
      );
    } catch (_) {}
  }
}

/// شناسه‌ی کانال چت شخصی دو نفر (یکتا و یکسان از دو طرف)
String dmChannelId(String a, String b) {
  final ids = [a, b]..sort();
  return 'dm_${ids[0]}_${ids[1]}';
}

/// با بازگشت برنامه از پس‌زمینه، بلافاصله پیام‌های جدید بررسی شوند
class _LifecycleWatcher extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotifService._onResume();
    }
  }
}

/// فهرست چت‌های شخصی من
class DmStore {
  static Future<List<String>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('my_dms') ?? '[]';
    try {
      return (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> add(String pid) async {
    if (pid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final l = await list();
    l.remove(pid);
    l.insert(0, pid);
    await prefs.setString('my_dms', jsonEncode(l.take(50).toList()));
  }
}

/// خوانده‌نشده‌ها
class Unread {
  static Future<int> forChannel(String chanId) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt('read_$chanId') ?? 0;
    final key = chanId == 'local' ? 'local_notes' : 'chat_$chanId';
    final items = await ChatService.loadLocal(key);
    var n = 0;
    for (final m in items) {
      final t = ((m['t'] ?? 0) as num).toInt();
      if (t > last && '${m['i']}' != Session.myId) n++;
    }
    return n;
  }

  static Future<void> markRead(String chanId) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    await prefs.setInt('read_$chanId', now);
    // با باز شدن گفتگو، پایهٔ اطلاع‌رسانی هم بالا می‌رود تا پیام‌های
    // دیده‌شده دوباره اعلان نشوند
    if (now > (NotifService._lastNotified[chanId] ?? 0)) {
      NotifService._lastNotified[chanId] = now;
      await NotifService._saveNotified();
    }
  }

  static Future<int> total() async {
    var n = await forChannel('public');
    for (final c in ChannelRegistry.channels) {
      if (!c.deleted && ChannelRegistry.isMember(c, Session.myId)) {
        n += await forChannel(c.id);
      }
    }
    for (final d in await DmStore.list()) {
      n += await forChannel(dmChannelId(Session.myId, d));
    }
    return n;
  }
}


/// حضور/آخرین بازدید + رسید خوانده‌شدن + بلاک دستگاه
class Presence {
  static int lastPost = 0;

  static Future<void> heartbeat() async {
    final me = Session.myId;
    if (me.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - lastPost < 3 * 60 * 1000) return;
    lastPost = now;
    await ChatService.post('presence', {
      'ty': 'pres',
      'id': 'pres_${me}_$now',
      'pid': me,
      't': now,
    });
  }

  static Future<int> lastSeenOf(String pid) async {
    try {
      final list = await ChatService.syncLatest('presence', 'presence_cache', 'id');
      var best = 0;
      for (final m in list) {
        if ('${m['ty']}' == 'pres' && '${m['pid']}' == pid) {
          final t = ((m['t'] ?? 0) as num).toInt();
          if (t > best) best = t;
        }
      }
      return best;
    } catch (_) {
      return 0;
    }
  }

  static String fmt(int t) {
    if (t == 0) return 'نامشخص';
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    final now = DateTime.now();
    final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return 'امروز $hm';
    }
    return FundRegistry.faJalaliDateTime(d);
  }
}

/// رسید «خوانده شد» برای تیک آبی
class SeenReceipts {
  static Future<void> post(String chanId) async {
    final me = Session.myId;
    if (me.isEmpty || chanId == 'local') return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await ChatService.post(chanId, {
      'ty': 'seen',
      'id': 'seen_${me}_$chanId',
      'pid': me,
      't': now,
    });
  }

  /// آخرین زمان خوانده‌شدن توسط دیگران در این گفتگو
  static Future<int> lastSeenByOther(
      String chanId, List<Map<String, dynamic>> items) async {
    final me = Session.myId;
    var seen = 0;
    var active = 0;
    for (final m in items) {
      final t = ((m['t'] ?? 0) as num).toInt();
      final who = '${m['i'] ?? m['pid'] ?? ''}';
      final ty = '${m['ty'] ?? ''}';
      if (who == me) continue;
      if (ty == 'seen' && t > seen) seen = t;
      if (ty != 'seen' && t > active) active = t;
    }
    return seen > 0 ? seen : -active;
  }
}

/// لیست سیاه دستگاه‌ها (غیرقابل ورود با هر حساب)
class Blocklist {
  static Set<String> devices = {};
  static Future<void>? _refreshInFlight;

  static void _apply(List<Map<String, dynamic>> list) {
    final blocked = <String>{};
    for (final m in list) {
      // 'rm' -> entferne einen spezifischen Schlüssel; 'dv' -> füge hinzu
      final rm = '${m['rm'] ?? ''}';
      final dv = '${m['dv'] ?? ''}';
      if (rm.isNotEmpty) blocked.remove(rm);
      if (dv.isNotEmpty) blocked.add(dv);
    }
    devices = blocked;
  }

  static Future<void> _refreshLatest() async {
    try {
      final list =
          await ChatService.syncLatest('blocklist', 'blocklist_cache', 'id');
      _apply(list);
    } catch (_) {}
  }

  static Future<void> load() async {
    // Use the last-known list immediately; a slow ntfy request must not hold
    // the invite gate open indefinitely or discard cached block decisions.
    try {
      _apply(await ChatService.loadLocal('blocklist_cache'));
    } catch (_) {}

    final inFlight = _refreshInFlight;
    late final Future<void> refresh;
    if (inFlight != null) {
      refresh = inFlight;
    } else {
      refresh = _refreshLatest();
      _refreshInFlight = refresh;
      unawaited(refresh.then<void>((_) {
        if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
      }, onError: (Object _) {
        if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
      }));
    }

    // The remote refresh still applies to the cache/device set when it
    // finishes, but login checks need only wait briefly for a fresh result.
    try {
      await refresh.timeout(const Duration(seconds: 5), onTimeout: () {});
    } catch (_) {}
  }

  static bool isBlocked(String device) => devices.contains(device);

  /// مسدودسازی دستگاه؛ اگر شناسهٔ پایدار (du) داده شود فقط همان
  /// دستگاه مسدود می‌شود (نه همهٔ گوشی‌های هم‌مدل)
  static Future<void> block(String device, String by, {String du = ''}) async {
    final key = du.isNotEmpty ? du : device;
    if (key.isEmpty) return;
    devices.add(key);
    await ChatService.post('blocklist', {
      'ty': 'blk',
      'id': 'blk_${key.hashCode}',
      'dv': key,
      'by': by,
      't': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static Future<void> unblock(String device) async {
    devices.remove(device);
    await ChatService.post('blocklist', {
      'ty': 'blk',
      'id': 'blk_${device.hashCode}',
      'dv': '',
      'rm': device,
      'by': Session.myId,
      't': DateTime.now().millisecondsSinceEpoch,
    });
    await load();
  }
}
