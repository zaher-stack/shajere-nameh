import 'dart:async';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'channels.dart';
import 'chat.dart';
import 'session.dart';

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
  static bool _inited = false;
  static final _plugin = FlutterLocalNotificationsPlugin();

  static Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    enabled = prefs.getBool('notif_enabled') ?? true;
    sound = prefs.getBool('notif_sound') ?? true;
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
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 50), (_) => pollOnce());
    Future.delayed(const Duration(seconds: 8), pollOnce);
  }

  static Future<void> pollOnce() async {
    if (!enabled) return;
    try {
      final me = Session.myId;
      if (me.isEmpty) return;
      final chans = <String>['public'];
      for (final c in ChannelRegistry.channels) {
        if (!c.deleted && ChannelRegistry.isMember(c, me)) chans.add(c.id);
      }
      final dms = await DmStore.list();
      for (final d in dms) {
        chans.add(dmChannelId(me, d));
      }
      for (final ch in chans) {
        if (MuteStore.isMuted(ch)) continue;
        final msgs = await ChatService.poll(ch, sinceHours: 6);
        var newest = 0;
        for (final m in msgs) {
          final t = ((m['t'] ?? 0) as num).toInt();
          final sender = '${m['i'] ?? ''}';
          if (sender == me) continue;
          if (t > (_lastNotified[ch] ?? 0)) {
            if (t > newest) newest = t;
            final body = '${m['x'] ?? ''}';
            await _show(
                '${m['n'] ?? 'پیام جدید'}',
                body.isEmpty
                    ? ('${m['img'] ?? ''}'.isNotEmpty
                        ? 'تصویر فرستاد'
                        : '${m['aud'] ?? ''}'.isNotEmpty
                            ? 'پیام صوتی فرستاد'
                            : 'پیام جدید')
                    : body);
          }
        }
        if (newest > 0) _lastNotified[ch] = newest;
      }
    } catch (_) {}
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
    await prefs.setInt('read_$chanId', DateTime.now().millisecondsSinceEpoch);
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
    return '${d.year}/${d.month}/${d.day} — $hm';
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

  static Future<void> load() async {
    try {
      final list =
          await ChatService.syncLatest('blocklist', 'blocklist_cache', 'id');
      devices = {};
      for (final m in list) {
        final d = '${m['dv'] ?? ''}';
        if (d.isNotEmpty) devices.add(d);
      }
    } catch (_) {}
  }

  static bool isBlocked(String device) => devices.contains(device);

  static Future<void> block(String device, String by) async {
    if (device.isEmpty) return;
    devices.add(device);
    await ChatService.post('blocklist', {
      'ty': 'blk',
      'id': 'blk_${device.hashCode}',
      'dv': device,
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
