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
              enableSound: sound,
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
