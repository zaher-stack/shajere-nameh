import 'dart:async';
import 'i18n.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';
import 'chat_transport.dart';
import 'data.dart';
import 'funds.dart';
import 'session.dart';
import 'sessions.dart';

/// رکورد واقعی حضور و فعالیت یک کاربر در برنامه (نه صرفاً چت).
/// اگر کاربر هیچ‌وقت وارد برنامه نشده باشد، رکوردی ندارد و وضعیتش «نامشخص» است.
class UserPresenceRecord {
  final String uid;
  String name;
  int firstSeen;
  int lastSeen;
  int lastOpen;
  bool online;
  int totalOpens;
  String device;
  String inviterId;
  String entryMethod;
  final Set<String> activeDays; // YYYY-MM-DD
  final List<int> recentOpenTs; // فقط ۳۰ روز اخیر برای نمودار ساعتی و مقایسه‌ای
  final Map<String, UserSession> devicesByKey; // کلید پایدار دستگاه -> آخرین سشن

  UserPresenceRecord({
    required this.uid,
    this.name = '',
    this.firstSeen = 0,
    this.lastSeen = 0,
    this.lastOpen = 0,
    this.online = false,
    this.totalOpens = 0,
    this.device = '',
    this.inviterId = '',
    this.entryMethod = '',
    Set<String>? activeDays,
    List<int>? recentOpenTs,
    Map<String, UserSession>? devicesByKey,
  })  : activeDays = activeDays ?? <String>{},
        recentOpenTs = recentOpenTs ?? <int>[],
        devicesByKey = devicesByKey ?? <String, UserSession>{};

  bool get hasEverEntered => lastSeen > 0 || firstSeen > 0 || totalOpens > 0;

  int get distinctDeviceCount =>
      devicesByKey.isNotEmpty ? devicesByKey.length : (device.isNotEmpty ? 1 : 0);

  bool get isMultiDevice => devicesByKey.length >= 2;

  bool isOnlineNow([int? nowMs]) {
    if (!hasEverEntered || !online) return false;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final age = now - lastSeen;
    if (age < 0) return true;
    return age <= PresenceService.onlineTtlMs;
  }

  bool isActiveOnDay(String dayKey) => activeDays.contains(dayKey);
}

class MultiDeviceAlert {
  final String uid;
  final String name;
  final UserPresenceRecord record;
  final List<UserSession> devices; // مرتب‌شده بر اساس جدیدترین ورود
  final bool recentSimultaneous;

  const MultiDeviceAlert({
    required this.uid,
    required this.name,
    required this.record,
    required this.devices,
    required this.recentSimultaneous,
  });
}

class BranchAdoptionStat {
  final String personId;
  final String name;
  final int totalDescendants; // شامل خودش و تمام زیرمجموعه‌های خط پدری
  final int enteredCount;
  final int onlineCount;
  final int directChildrenCount;

  const BranchAdoptionStat({
    required this.personId,
    required this.name,
    required this.totalDescendants,
    required this.enteredCount,
    required this.onlineCount,
    required this.directChildrenCount,
  });

  double get percent =>
      totalDescendants > 0 ? (enteredCount / totalDescendants) * 100.0 : 0.0;
}

class DailyVisitPoint {
  final DateTime date;
  final String dayKey;
  final String shortLabel;
  final int uniqueUsers;
  final int totalOpens;

  const DailyVisitPoint({
    required this.date,
    required this.dayKey,
    required this.shortLabel,
    required this.uniqueUsers,
    required this.totalOpens,
  });
}

class PresenceAnalytics {
  final int generatedAt;
  final int totalTreeCount;
  // قیف عضویت اختصاصی شاخهٔ میرمحمد خان
  final int mmkTotalCount;
  final int mmkRegisteredCount;
  final int mmkUnknownCount;
  final int mmkMonthUnique;
  final int mmkWeekUnique;
  final int mmkTodayUnique;
  final int mmkOnlineCount;

  final int registeredCount;
  final int unknownCount;
  final List<UserPresenceRecord> onlineUsers;
  final int todayUnique;
  final int yesterdayUnique;
  final int todayOpens;
  final int yesterdayOpens;
  final int weekUnique;
  final int prevWeekUnique;
  final int weekOpens;
  final int prevWeekOpens;
  final int monthUnique;
  final List<DailyVisitPoint> daily30;
  final List<int> hourlyBuckets; // ۲۴ خانه
  final int peakHour;
  final List<UserPresenceRecord> topUsers;
  final List<MultiDeviceAlert> multiDeviceAlerts;
  final Map<String, UserPresenceRecord> recordsByUid;

  const PresenceAnalytics({
    required this.generatedAt,
    required this.totalTreeCount,
    required this.mmkTotalCount,
    required this.mmkRegisteredCount,
    required this.mmkUnknownCount,
    required this.mmkMonthUnique,
    required this.mmkWeekUnique,
    required this.mmkTodayUnique,
    required this.mmkOnlineCount,
    required this.registeredCount,
    required this.unknownCount,
    required this.onlineUsers,
    required this.todayUnique,
    required this.yesterdayUnique,
    required this.todayOpens,
    required this.yesterdayOpens,
    required this.weekUnique,
    required this.prevWeekUnique,
    required this.weekOpens,
    required this.prevWeekOpens,
    required this.monthUnique,
    required this.daily30,
    required this.hourlyBuckets,
    required this.peakHour,
    required this.topUsers,
    required this.multiDeviceAlerts,
    required this.recordsByUid,
  });

  List<DailyVisitPoint> lastDays(int n) {
    if (daily30.length <= n) return daily30;
    return daily30.sublist(daily30.length - n);
  }

  static double percentDelta(int current, int previous) {
    if (previous <= 0) return current > 0 ? 100.0 : 0.0;
    return ((current - previous) / previous) * 100.0;
  }
}

/// سرویس مرکزی آنلاین‌بودن، آخرین بازدید، زنجیرهٔ دعوت، چنددستگاهی و آمارگیری شاخه‌ای
class PresenceService {
  PresenceService._();

  static const String rootAnchorId = 'START'; // میرمحمد خان
  static const int onlineTtlMs = 150 * 1000;
  static const int implicitOnlineMs = 95 * 1000;
  static const int _heartbeatEverySec = 55;
  static const int _ntfyMinIntervalMs = 70 * 1000;
  static const String _kCacheKey = 'presence_cache';
  static const String _kLocalMetaKey = 'presence_local_meta_v2';

  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static final Map<String, UserPresenceRecord> _records = {};

  static Timer? _hbTimer;
  static StreamSubscription<RealtimeEvent>? _wsSub;
  static bool _appInForeground = true;
  static int _lastNtfyPost = 0;
  static int _lastSyncMs = 0;
  static Future<void>? _syncInFlight;
  static bool _started = false;

  // کش سبک فرزندان خط پدری برای کاوش پله‌به‌پلهٔ شاخه‌ها
  static int _cachedPersonCount = -1;
  static Map<String, List<String>> _childrenIndex = {};
  static Set<String> _mmkIds = {};

  static String _dayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static String _shortDevice() {
    if (kIsWeb) return 'Web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'iOS';
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.macOS:
        return 'macOS';
      case TargetPlatform.linux:
        return 'Linux';
      default:
        return '';
    }
  }

  static void _ensureTreeIndex() {
    final persons = AppData.instance.persons;
    if (_cachedPersonCount == persons.length && _mmkIds.isNotEmpty) return;
    _cachedPersonCount = persons.length;
    final ch = <String, List<String>>{};
    final mmk = <String>{};
    for (final p in persons.values) {
      if (p.fatherId.isNotEmpty && persons.containsKey(p.fatherId)) {
        ch.putIfAbsent(p.fatherId, () => <String>[]).add(p.id);
      }
      if (p.id == rootAnchorId || p.rootDistance != null || p.importRd != null) {
        mmk.add(p.id);
      }
    }
    if (mmk.isEmpty && persons.containsKey(rootAnchorId)) {
      mmk.add(rootAnchorId);
    }
    _childrenIndex = ch;
    _mmkIds = mmk;
  }

  /// آیا شخص عضو شاخهٔ پدری میرمحمد خان است؟
  static bool isInMirMohammadKhan(String pid) {
    _ensureTreeIndex();
    return _mmkIds.contains(pid);
  }

  /// مجموعه اعضای شاخهٔ میرمحمد خان (برای قیف عضویت اختصاصی)
  static Set<String> mirMohammadKhanIds() {
    _ensureTreeIndex();
    return _mmkIds;
  }

  /// شمارش دقیق زیرمجموعهٔ خط پدری یک شخص (برای کاوش پله‌به‌پلهٔ شاخه‌ها)
  static BranchAdoptionStat statsForAnchor(String anchorId, [int? nowMs]) {
    _ensureTreeIndex();
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final p = AppData.instance.byId(anchorId);
    final stack = <String>[anchorId];
    final visited = <String>{};
    var entered = 0;
    var online = 0;
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      if (!visited.add(cur)) continue;
      final rec = _records[cur];
      if (rec != null && rec.hasEverEntered) {
        entered++;
        if (rec.isOnlineNow(now)) online++;
      }
      final kids = _childrenIndex[cur];
      if (kids != null) stack.addAll(kids);
    }
    final directKids = _childrenIndex[anchorId]?.length ?? 0;
    return BranchAdoptionStat(
      personId: anchorId,
      name: anchorId == rootAnchorId
          ? tr('طایفهٔ میرمحمد خان')
          : (p?.displayName ?? anchorId),
      totalDescendants: visited.length,
      enteredCount: entered,
      onlineCount: online,
      directChildrenCount: directKids,
    );
  }

  /// رتبه‌بندی فرزندان/زیرشاخه‌های مستقیم یک جد بر اساس درصد ورود به برنامه
  static List<BranchAdoptionStat> childBranchStats(String anchorId) {
    _ensureTreeIndex();
    final now = DateTime.now().millisecondsSinceEpoch;
    final kids = _childrenIndex[anchorId] ?? const <String>[];
    final list = kids.map((kid) => statsForAnchor(kid, now)).toList();
    list.sort((a, b) {
      final pctCmp = b.percent.compareTo(a.percent);
      if (pctCmp != 0) return pctCmp;
      final entCmp = b.enteredCount.compareTo(a.enteredCount);
      if (entCmp != 0) return entCmp;
      return b.totalDescendants.compareTo(a.totalDescendants);
    });
    return list;
  }

  /// شروع ردیابی حضور در کل برنامه (به محض ورود کاربر، نه فقط چت)
  static Future<void> start({bool isAppOpen = true}) async {
    final me = Session.myId;
    if (me.isEmpty) return;

    await _loadCacheIntoMemory();
    await WsChatTransport.instance.ensureConnected(me);

    if (!_started) {
      _started = true;
      _wsSub = WsChatTransport.instance.events.listen((ev) {
        if (ev.type == 'presence') {
          _ingestMap(ev.data);
          version.value++;
        }
      });
    }

    _appInForeground = true;
    _restartHeartbeat();
    await _publish(online: true, event: isAppOpen ? 'open' : 'hb', forceNtfy: isAppOpen);
    unawaited(syncNow(force: false));
  }

  static void _restartHeartbeat() {
    _hbTimer?.cancel();
    _hbTimer = Timer.periodic(
      const Duration(seconds: _heartbeatEverySec),
      (_) {
        if (_appInForeground && Session.myId.isNotEmpty) {
          unawaited(_publish(online: true, event: 'hb', forceNtfy: false));
        }
      },
    );
  }

  static Future<void> onAppResumed() async {
    _appInForeground = true;
    if (Session.myId.isEmpty) return;
    _restartHeartbeat();
    unawaited(WsChatTransport.instance.ensureConnected(Session.myId));
    await _publish(online: true, event: 'open', forceNtfy: true, forceHttp: true);
    unawaited(syncNow(force: true));
  }

  static Future<void> onAppBackgrounded() async {
    _appInForeground = false;
    _hbTimer?.cancel();
    if (Session.myId.isEmpty) return;
    await _publish(online: false, event: 'off', forceNtfy: true, forceHttp: true);
  }

  static Future<void> heartbeat({bool force = false}) async {
    if (Session.myId.isEmpty) return;
    await _publish(online: _appInForeground, event: 'hb', forceNtfy: force);
  }

  static Future<void> _publish({
    required bool online,
    required String event,
    required bool forceNtfy,
    bool forceHttp = false,
  }) async {
    final me = Session.myId;
    if (me.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final person = AppData.instance.byId(me);
    final name = person?.displayName ?? '';
    final dev = _shortDevice();

    final prefs = await SharedPreferences.getInstance();
    var firstSeen = prefs.getInt('${_kLocalMetaKey}_fs_$me') ?? 0;
    if (firstSeen == 0) {
      firstSeen = now;
      await prefs.setInt('${_kLocalMetaKey}_fs_$me', firstSeen);
    }
    var opens = prefs.getInt('${_kLocalMetaKey}_op_$me') ?? 0;
    if (event == 'open' || opens == 0) {
      opens++;
      await prefs.setInt('${_kLocalMetaKey}_op_$me', opens);
    }
    final inv = (prefs.getString('inviter') ?? '').trim();
    final em = (prefs.getString('entry_method') ?? '').trim().isNotEmpty
        ? prefs.getString('entry_method')!
        : (inv.isNotEmpty ? tr('کد دعوت') : tr('ورود مستقیم'));

    final payload = <String, dynamic>{
      'ty': 'pres',
      'id': 'pres_${me}_${event}_$now',
      'pid': me,
      'uid': me,
      'n': name,
      't': now,
      'seen': now,
      'on': online ? 1 : 0,
      'ev': event,
      'event': event,
      'fs': firstSeen,
      'first': firstSeen,
      'oc': opens,
      'opens': opens,
      if (event == 'open') 'incOpen': true,
      if (dev.isNotEmpty) 'dv': dev,
      if (dev.isNotEmpty) 'dev': dev,
      if (inv.isNotEmpty) 'inv': inv,
      if (em.isNotEmpty) 'em': em,
    };

    _ingestMap(payload);
    version.value++;

    WsChatTransport.instance.sendPresence(
      online: online,
      ts: now,
      name: name,
      event: event,
      device: dev,
      firstSeen: firstSeen,
      openCount: opens,
    );

    // ارسال مستقیم به /api/presence در زمان ورود/خروج (حتی اگر WS هنوز وصل نباشد یا در حال بسته‌شدن باشد)
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null && (forceHttp || !WsChatTransport.instance.isConnected)) {
      unawaited(() async {
        try {
          await Net.client.post(
                Uri.parse('$apiBase/presence'),
                headers: Session.authHeaders(jsonContent: true),
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
      }());
    }

    if (forceNtfy || now - _lastNtfyPost >= _ntfyMinIntervalMs) {
      _lastNtfyPost = now;
      unawaited(ChatService.post('presence', payload));
      unawaited(ChatService.mergeAndSaveLocal(_kCacheKey, 'id', [payload]));
    }
  }

  static Future<void> _loadCacheIntoMemory() async {
    try {
      final list = await ChatService.loadLocal(_kCacheKey);
      for (final m in list) {
        _ingestMap(m);
      }
      version.value++;
    } catch (_) {}
  }

  static Future<void> syncNow({bool force = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _lastSyncMs < 25 * 1000) return;
    if (_syncInFlight != null) return _syncInFlight!;
    _syncInFlight = _doSync().whenComplete(() {
      _syncInFlight = null;
      _lastSyncMs = DateTime.now().millisecondsSinceEpoch;
    });
    return _syncInFlight!;
  }

  static Future<void> _doSync() async {
    await _loadCacheIntoMemory();

    // ۱) سرور اختصاصی در صورت فعال بودن (پشتیبانی کامل از اندروید و وب با هدر احراز هویت)
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      try {
        final resp = await Net.client.get(
              Uri.parse('$apiBase/presence'),
              headers: Session.authHeaders(),
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200) {
          final j = jsonDecode(resp.body) as Map<String, dynamic>;
          final rows = (j['users'] as List?) ?? const [];
          for (final r in rows) {
            if (r is Map) _ingestMap(Map<String, dynamic>.from(r));
          }
        }
      } catch (_) {}
    }

    // ۲) fallback سازگار ntfy.sh
    try {
      final list = await ChatService.syncLatest('presence', _kCacheKey, 'id');
      for (final m in list) {
        _ingestMap(m);
      }
    } catch (_) {}

    // ۳) ادغام با نشست‌های واقعی ثبت‌شده در Sessions (دستگاه‌ها + دعوت‌کننده + نحوه ورود)
    try {
      final sessions = await Sessions.all();
      for (final s in sessions) {
        if (s.uid.isEmpty || s.t <= 0) continue;
        final rec = _ensure(s.uid);
        if (rec.name.isEmpty && s.name.isNotEmpty) rec.name = s.name;
        if (rec.device.isEmpty && s.device.isNotEmpty) {
          rec.device = s.device.split(' ').first;
        }
        if (rec.inviterId.isEmpty && s.inv.isNotEmpty) rec.inviterId = s.inv;
        if (rec.entryMethod.isEmpty && s.em.isNotEmpty) rec.entryMethod = s.em;
        if (rec.firstSeen == 0 || s.t < rec.firstSeen) rec.firstSeen = s.t;
        if (s.t > rec.lastSeen) rec.lastSeen = s.t;
        rec.activeDays.add(_dayKey(DateTime.fromMillisecondsSinceEpoch(s.t)));
        if (rec.totalOpens == 0) rec.totalOpens = 1;

        final devKey = s.du.isNotEmpty ? s.du : (s.device.isNotEmpty ? s.device : s.id);
        final prev = rec.devicesByKey[devKey];
        if (prev == null || s.t >= prev.t) {
          rec.devicesByKey[devKey] = s;
        }
      }
    } catch (_) {}

    version.value++;
  }

  static UserPresenceRecord _ensure(String uid) {
    return _records.putIfAbsent(uid, () {
      final p = AppData.instance.byId(uid);
      return UserPresenceRecord(uid: uid, name: p?.displayName ?? '');
    });
  }

  static void _ingestMap(Map<String, dynamic> m) {
    final ty = '${m['ty'] ?? 'pres'}';
    if (ty.isNotEmpty && ty != 'pres' && ty != 'presence') return;
    final uid = '${m['pid'] ?? m['uid'] ?? m['user_id'] ?? ''}'.trim();
    if (uid.isEmpty) return;
    final tRaw = m['seen'] ?? m['last_seen'] ?? m['t'] ?? 0;
    final t = tRaw is num ? tRaw.toInt() : (int.tryParse('$tRaw') ?? 0);
    if (t <= 0) return;

    final rec = _ensure(uid);
    final n = '${m['n'] ?? m['name'] ?? ''}'.trim();
    if (n.isNotEmpty) rec.name = n;
    final dv = '${m['dv'] ?? m['dev'] ?? m['device'] ?? ''}'.trim();
    if (dv.isNotEmpty) rec.device = dv;
    final inv = '${m['inv'] ?? ''}'.trim();
    if (inv.isNotEmpty && rec.inviterId.isEmpty) rec.inviterId = inv;
    final em = '${m['em'] ?? ''}'.trim();
    if (em.isNotEmpty && rec.entryMethod.isEmpty) rec.entryMethod = em;

    final fsRaw = m['fs'] ?? m['first'] ?? m['first_seen'] ?? 0;
    final fs = fsRaw is num ? fsRaw.toInt() : (int.tryParse('$fsRaw') ?? 0);
    if (fs > 0 && (rec.firstSeen == 0 || fs < rec.firstSeen)) rec.firstSeen = fs;
    if (rec.firstSeen == 0 || t < rec.firstSeen) rec.firstSeen = t;

    final onRaw = m['on'] ?? m['online'];
    final hasOnlineField = onRaw != null;
    final isOn = onRaw == true || onRaw == 1 || '$onRaw' == '1' || '$onRaw' == 'true';
    if (t >= rec.lastSeen || (hasOnlineField && !isOn && (rec.lastSeen - t).abs() <= 3000)) {
      if (t > rec.lastSeen) rec.lastSeen = t;
      rec.online = hasOnlineField ? isOn : true;
    }

    final ocRaw = m['oc'] ?? m['opens'] ?? m['total_opens'] ?? 0;
    final oc = ocRaw is num ? ocRaw.toInt() : (int.tryParse('$ocRaw') ?? 0);
    if (oc > rec.totalOpens) rec.totalOpens = oc;

    final daysRaw = m['days'];
    if (daysRaw is List) {
      for (final d in daysRaw) {
        final s = '$d'.trim();
        if (s.isNotEmpty) rec.activeDays.add(s);
      }
    }

    final ev = '${m['ev'] ?? ''}'.trim();
    final dt = DateTime.fromMillisecondsSinceEpoch(t);
    rec.activeDays.add(_dayKey(dt));

    final cutoff30 = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    if (t >= cutoff30 && (ev == 'open' || ev == 'hb' || ev.isEmpty)) {
      final lastSameWindow = rec.recentOpenTs.any(
        (x) => (x - t).abs() < (ev == 'open' ? 2000 : 10 * 60 * 1000),
      );
      if (!lastSameWindow) {
        rec.recentOpenTs.add(t);
        if (ev == 'open' && t > rec.lastOpen) rec.lastOpen = t;
      }
    }
    if (rec.recentOpenTs.length > 400) {
      rec.recentOpenTs.sort();
      rec.recentOpenTs.removeRange(0, rec.recentOpenTs.length - 400);
    }
  }

  static UserPresenceRecord? recordOfSync(String uid) => _records[uid];

  static bool isOnlineSync(String uid) => _records[uid]?.isOnlineNow() ?? false;

  static Future<int> lastSeenOf(String uid) async {
    await syncNow(force: false);
    final rec = _records[uid];
    if (rec == null || !rec.hasEverEntered) return 0;
    return rec.lastSeen;
  }

  static String formatStatus(UserPresenceRecord? rec, {bool withPrefix = true}) {
    if (rec == null || !rec.hasEverEntered) return tr('نامشخص');
    final now = DateTime.now();
    if (rec.isOnlineNow(now.millisecondsSinceEpoch)) return tr('آنلاین');
    return formatLastSeenMs(rec.lastSeen, withPrefix: withPrefix);
  }

  static String formatStatusForUid(String uid, {bool withPrefix = true}) {
    return formatStatus(_records[uid], withPrefix: withPrefix);
  }

  static String formatLastSeenMs(int t, {bool withPrefix = true}) {
    if (t <= 0) return tr('نامشخص');
    final now = DateTime.now();
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    final diff = now.difference(d);
    final prefix = withPrefix ? tr('آخرین بازدید ') : '';

    if (diff.inSeconds < 95 && !diff.isNegative) {
      return trf('{0}لحظاتی پیش', [prefix]);
    }
    if (diff.inMinutes < 60 && !diff.isNegative) {
      return trf('{0}{1} دقیقه پیش', [prefix, toFaDigits(max(1, diff.inMinutes))]);
    }
    final hm = toFaDigits(
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}');
    final today = DateTime(now.year, now.month, now.day);
    final thatDay = DateTime(d.year, d.month, d.day);
    final dayDiff = today.difference(thatDay).inDays;
    if (dayDiff == 0) return trf('{0}امروز {1}', [prefix, hm]);
    if (dayDiff == 1) return trf('{0}دیروز {1}', [prefix, hm]);
    if (dayDiff > 1 && dayDiff < 7) {
      return trf('{0}{1} روز پیش', [prefix, toFaDigits(dayDiff)]);
    }
    return '$prefix${FundRegistry.faJalaliDateTime(d)}';
  }

  static PresenceAnalytics buildAnalytics() {
    _ensureTreeIndex();
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final today = DateTime(now.year, now.month, now.day);
    final totalTree = AppData.instance.persons.length;

    final allRecs = _records.values.where((r) => r.hasEverEntered).toList();
    final onlineNow = allRecs.where((r) => r.isOnlineNow(nowMs)).toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

    final dayUniqueSets = <String, Set<String>>{};
    final dayOpenCounts = <String, int>{};
    final hourly = List<int>.filled(24, 0);

    for (final r in allRecs) {
      for (final dk in r.activeDays) {
        dayUniqueSets.putIfAbsent(dk, () => <String>{}).add(r.uid);
      }
      final countedDayOpens = <String>{};
      for (final ts in r.recentOpenTs) {
        final dt = DateTime.fromMillisecondsSinceEpoch(ts);
        final dk = _dayKey(dt);
        dayOpenCounts[dk] = (dayOpenCounts[dk] ?? 0) + 1;
        hourly[dt.hour]++;
        countedDayOpens.add(dk);
      }
      for (final dk in r.activeDays) {
        if (!countedDayOpens.contains(dk)) {
          dayOpenCounts[dk] = (dayOpenCounts[dk] ?? 0) + 1;
        }
      }
    }

    final daily30 = <DailyVisitPoint>[];
    for (var i = 29; i >= 0; i--) {
      final dt = today.subtract(Duration(days: i));
      final dk = _dayKey(dt);
      final jLabel = FundRegistry.faJalaliDate(dt);
      final shortParts = jLabel.split('/');
      final shortLbl = shortParts.length >= 3
          ? '${shortParts[1]}/${shortParts[2]}'
          : jLabel;
      daily30.add(DailyVisitPoint(
        date: dt,
        dayKey: dk,
        shortLabel: shortLbl,
        uniqueUsers: dayUniqueSets[dk]?.length ?? 0,
        totalOpens: dayOpenCounts[dk] ?? 0,
      ));
    }

    int sumOpensRange(int startDaysAgo, int endDaysAgo) {
      var s = 0;
      for (var i = startDaysAgo; i <= endDaysAgo; i++) {
        final dk = _dayKey(today.subtract(Duration(days: i)));
        s += dayOpenCounts[dk] ?? 0;
      }
      return s;
    }

    int uniqueRange(int startDaysAgo, int endDaysAgo) {
      final u = <String>{};
      for (var i = startDaysAgo; i <= endDaysAgo; i++) {
        final dk = _dayKey(today.subtract(Duration(days: i)));
        u.addAll(dayUniqueSets[dk] ?? const <String>{});
      }
      return u.length;
    }

    // قیف عضویت اختصاصی شاخهٔ میرمحمد خان
    final todayKey = _dayKey(today);
    final monthCutoff = today.subtract(const Duration(days: 29)).millisecondsSinceEpoch;
    final weekCutoff = today.subtract(const Duration(days: 6)).millisecondsSinceEpoch;
    var mmkReg = 0, mmkMonth = 0, mmkWeek = 0, mmkToday = 0, mmkOn = 0;
    for (final pid in _mmkIds) {
      final r = _records[pid];
      if (r == null || !r.hasEverEntered) continue;
      mmkReg++;
      if (r.lastSeen >= monthCutoff) mmkMonth++;
      if (r.lastSeen >= weekCutoff) mmkWeek++;
      if (r.activeDays.contains(todayKey) || r.lastSeen >= today.millisecondsSinceEpoch) {
        mmkToday++;
      }
      if (r.isOnlineNow(nowMs)) mmkOn++;
    }

    // شناسایی امنیتی کاربرانی که با ۲+ دستگاه جدا وارد شده‌اند
    final multiAlerts = <MultiDeviceAlert>[];
    final weekAgoMs = now.subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    for (final r in allRecs) {
      if (!r.isMultiDevice) continue;
      final devs = r.devicesByKey.values.toList()
        ..sort((a, b) => b.t.compareTo(a.t));
      final recentCount = devs.where((d) => d.t >= weekAgoMs).length;
      final p = AppData.instance.byId(r.uid);
      multiAlerts.add(MultiDeviceAlert(
        uid: r.uid,
        name: r.name.isNotEmpty ? r.name : (p?.displayName ?? r.uid),
        record: r,
        devices: devs,
        recentSimultaneous: recentCount >= 2,
      ));
    }
    multiAlerts.sort((a, b) {
      if (a.recentSimultaneous != b.recentSimultaneous) {
        return a.recentSimultaneous ? -1 : 1;
      }
      return b.devices.length.compareTo(a.devices.length);
    });

    var peakHour = 0;
    var peakVal = -1;
    for (var h = 0; h < 24; h++) {
      if (hourly[h] > peakVal) {
        peakVal = hourly[h];
        peakHour = h;
      }
    }

    final topUsers = [...allRecs]
      ..sort((a, b) {
        final cmp = b.totalOpens.compareTo(a.totalOpens);
        if (cmp != 0) return cmp;
        return b.lastSeen.compareTo(a.lastSeen);
      });

    final registeredCount = allRecs.length;
    final unknownCount = max(0, totalTree - registeredCount);
    final mmkTotal = _mmkIds.length;

    return PresenceAnalytics(
      generatedAt: nowMs,
      totalTreeCount: totalTree,
      mmkTotalCount: mmkTotal,
      mmkRegisteredCount: mmkReg,
      mmkUnknownCount: max(0, mmkTotal - mmkReg),
      mmkMonthUnique: mmkMonth,
      mmkWeekUnique: mmkWeek,
      mmkTodayUnique: mmkToday,
      mmkOnlineCount: mmkOn,
      registeredCount: registeredCount,
      unknownCount: unknownCount,
      onlineUsers: onlineNow,
      todayUnique: uniqueRange(0, 0),
      yesterdayUnique: uniqueRange(1, 1),
      todayOpens: sumOpensRange(0, 0),
      yesterdayOpens: sumOpensRange(1, 1),
      weekUnique: uniqueRange(0, 6),
      prevWeekUnique: uniqueRange(7, 13),
      weekOpens: sumOpensRange(0, 6),
      prevWeekOpens: sumOpensRange(7, 13),
      monthUnique: uniqueRange(0, 29),
      daily30: daily30,
      hourlyBuckets: hourly,
      peakHour: peakVal > 0 ? peakHour : -1,
      topUsers: topUsers.take(15).toList(),
      multiDeviceAlerts: multiAlerts,
      recordsByUid: Map<String, UserPresenceRecord>.from(_records),
    );
  }
}
