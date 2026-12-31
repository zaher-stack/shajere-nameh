import 'dart:convert';
import 'i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'chat.dart';
import 'data.dart';
import 'notify_admin.dart';

class ChannelDef {
  String id;
  String name;
  String desc;
  String mode; // 'private' | 'open'
  String kind; // 'channel' | 'group'
  String anchorId; // زیرمجموعه‌ی خونی این شخص، عضو خودکار
  List<String> excluded; // افراد حذف‌شده (تیک‌خورده)
  List<String> excludedSubtrees; // کل زیرمجموعه‌ی این افراد حذف می‌شود
  List<String> included; // افراد اضافه‌شده به‌صورت دستی
  List<String> joined; // عضوهای اختیاری (کانال باز)
  String managerId; // مدیر کانال
  String councilId; // شورا
  List<String> admins; // ادمین‌های تعیین‌شده توسط شورا
  bool deleted;
  int t;
  String by;

  ChannelDef({
    required this.id,
    required this.name,
    this.desc = '',
    this.mode = 'private',
    this.kind = 'group',
    this.anchorId = '',
    List<String>? excluded,
    List<String>? excludedSubtrees,
    List<String>? included,
    List<String>? joined,
    this.managerId = '',
    this.councilId = '',
    List<String>? admins,
    this.deleted = false,
    this.t = 0,
    this.by = '',
  })  : admins = admins ?? [],
        excluded = excluded ?? [],
        excludedSubtrees = excludedSubtrees ?? [],
        included = included ?? [],
        joined = joined ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'desc': desc,
        'mode': mode,
        'kind': kind,
        'anchor': anchorId,
        'ex': excluded,
        'exs': excludedSubtrees,
        'inc': included,
        'join': joined,
        'mgr': managerId,
        'cnc': councilId,
        'adm': admins,
        'del': deleted,
        't': t,
        'by': by,
      };

  static ChannelDef fromJson(Map<String, dynamic> j) => ChannelDef(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        desc: '${j['desc'] ?? ''}',
        mode: '${j['mode'] ?? 'private'}',
        kind: '${j['kind'] ?? 'group'}',
        anchorId: '${j['anchor'] ?? ''}',
        excluded: List<String>.from((j['ex'] as List?)?.map((e) => '$e') ?? []),
        excludedSubtrees:
            List<String>.from((j['exs'] as List?)?.map((e) => '$e') ?? []),
        included:
            List<String>.from((j['inc'] as List?)?.map((e) => '$e') ?? []),
        joined: List<String>.from((j['join'] as List?)?.map((e) => '$e') ?? []),
        managerId: '${j['mgr'] ?? ''}',
        councilId: '${j['cnc'] ?? ''}',
        admins: List<String>.from((j['adm'] as List?)?.map((e) => '$e') ?? []),
        deleted: j['del'] == true,
        t: ((j['t'] ?? 0) as num).toInt(),
        by: '${j['by'] ?? ''}',
      );
}

bool descendsFrom(String personId, String ancestorId) {
  if (ancestorId.isEmpty) return false;
  if (personId == ancestorId) return true;
  final data = AppData.instance;
  final seen = <String>{personId};
  final q = <String>[personId];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final p = data.byId(cur);
    if (p == null) continue;
    for (final par in [p.fatherId, p.motherId]) {
      if (par.isEmpty || seen.contains(par)) continue;
      if (par == ancestorId) return true;
      seen.add(par);
      q.add(par);
    }
  }
  return false;
}

class ChannelRegistry {
  static List<ChannelDef> channels = [];
  static const String councilChannelId = 'council';
  static bool loadedOnce = false;
  static bool cacheLoaded = false;
  static Future<void>? _loadInFlight;

  /// خواندن فوری کانال‌ها از کش محلی (SQLite/IndexedDB) بدون هیچ انتظار شبکه
  /// تا تب گفتگو در لحظه باز شود.
  static Future<void> loadCachedIfEmpty() async {
    if (loadedOnce || cacheLoaded) return;
    try {
      final list = await ChatService.loadLocal('channels_cache');
      final parsed = list
          .where((m) => '${m['ty'] ?? ''}' == 'channel')
          .map(ChannelDef.fromJson)
          .toList();
      if (parsed.isNotEmpty || channels.isEmpty) {
        channels = parsed;
      }
      cacheLoaded = true;
    } catch (_) {}
  }

  static Future<void> load() {
    return _loadInFlight ??= _loadNow().whenComplete(() {
      _loadInFlight = null;
    });
  }

  static Future<void> _loadNow() async {
    await loadCachedIfEmpty();
    final list = await ChatService.syncLatest('channels', 'channels_cache', 'id');
    channels = list
        .where((m) => '${m['ty'] ?? ''}' == 'channel')
        .map(ChannelDef.fromJson)
        .toList();
    loadedOnce = true;
    cacheLoaded = true;
  }

  static Future<bool> remove(ChannelDef def) async {
    def.deleted = true;
    def.t = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post('channels', {
      'ty': 'channel',
      ...def.toJson(),
    });
    if (ok) {
      channels.removeWhere((c) => c.id == def.id);
      channels.add(def);
    }
    return ok;
  }

  static Future<bool> save(ChannelDef def) async {
    def.t = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post('channels', {
      'ty': 'channel',
      ...def.toJson(),
    });
    if (ok) {
      channels.removeWhere((c) => c.id == def.id);
      channels.add(def);
    }
    return ok;
  }

  static ChannelDef? byId(String id) {
    for (final c in channels) {
      if (c.id == id) return c;
    }
    return null;
  }

  static bool isPoster(ChannelDef c, String pid, bool isAdmin) {
    if (isAdmin) return true;
    if (c.kind == 'group') return true;
    return c.managerId == pid ||
        c.councilId == pid ||
        c.admins.contains(pid);
  }

  static bool canManage(ChannelDef c, String pid, bool isAdmin) {
    return isAdmin || c.managerId == pid || c.councilId == pid;
  }

  static bool isMember(ChannelDef c, String pid) {
    if (pid.isEmpty) return false;
    if (c.managerId == pid || c.councilId == pid) return true;
    if (c.included.contains(pid)) return true;
    if (c.joined.contains(pid)) return true;
    if (c.excluded.contains(pid)) return false;
    for (final ex in c.excludedSubtrees) {
      if (descendsFrom(pid, ex)) return false;
    }
    if (c.anchorId.isNotEmpty && descendsFrom(pid, c.anchorId)) return true;
    return false;
  }

  static Set<String> _descendantsOf(String anchorId) {
    final out = <String>{anchorId};
    final q = <String>[anchorId];
    while (q.isNotEmpty) {
      final cur = q.removeAt(0);
      for (final ch in AppData.instance.childrenIds(cur)) {
        if (out.add(ch)) q.add(ch);
      }
    }
    return out;
  }

  static Set<String> memberIds(ChannelDef c) {
    final out = <String>{};
    if (c.anchorId.isNotEmpty) {
      out.addAll(_descendantsOf(c.anchorId));
    }
    out.addAll(c.included);
    out.addAll(c.joined);
    if (c.excluded.isNotEmpty) {
      out.removeAll(c.excluded.toSet());
    }
    if (c.excludedSubtrees.isNotEmpty) {
      final exAll = <String>{};
      for (final x in c.excludedSubtrees) {
        exAll.addAll(_descendantsOf(x));
      }
      out.removeAll(exAll);
    }
    out.add(c.managerId);
    out.add(c.councilId);
    out.removeWhere((e) => e.isEmpty);
    return out;
  }

  static List<ChannelDef> visibleFor(String pid, bool isAdmin) {
    final live = channels.where((c) => !c.deleted).toList();
    if (isAdmin) return live;
    return live.where((c) => isMember(c, pid)).toList();
  }

  static List<ChannelDef> joinableFor(String pid) {
    return channels
        .where((c) =>
            !c.deleted &&
            c.mode == 'open' &&
            !isMember(c, pid) &&
            (c.anchorId.isEmpty || descendsFrom(pid, c.anchorId)))
        .toList();
  }

  static Future<bool> join(ChannelDef c, String pid) async {
    if (c.joined.contains(pid)) return true;
    c.joined = [...c.joined, pid];
    return save(c);
  }

  static Set<String> allCouncilIds() {
    final out = <String>{};
    for (final c in channels) {
      if (c.councilId.isNotEmpty) out.add(c.councilId);
    }
    return out;
  }

  static bool isCouncilMember(String pid, bool isAdmin) {
    return isAdmin || allCouncilIds().contains(pid);
  }

  /// آیا این کاربر عضو یک کانال/گروه اختصاصی خانوادگی دارای شورا است؟
  static bool hasFamilyCouncilChannel(String pid) {
    if (pid.isEmpty) return false;
    return channels.any((c) =>
        !c.deleted &&
        c.id != councilChannelId &&
        c.id != 'public' &&
        c.councilId.isNotEmpty &&
        isMember(c, pid));
  }

  /// شورا فقط برای زیرمجموعه‌ی خودش مجوز دیدن کامل دارد
  static bool isCouncilOf(String viewerId, String targetId) {
    if (viewerId.isEmpty || targetId.isEmpty) return false;
    for (final c in channels) {
      if (c.councilId != viewerId) continue;
      if (isMember(c, targetId)) return true;
    }
    return false;
  }

  static ChannelDef councilChannel() {
    return ChannelDef(
      id: councilChannelId,
      name: tr('شوراها'),
      desc: tr('کانال اختصاصی شوراهای طایفه'),
      mode: 'private',
      by: 's',
    );
  }

  static Future<void> ensureFresh() async {
    if (!loadedOnce) {
      await load();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt('channels_sync') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last > 90 * 1000) {
      await prefs.setInt('channels_sync', DateTime.now().millisecondsSinceEpoch);
      await load();
    }
  }
}

String newId(String prefix) {
  final ts = DateTime.now().millisecondsSinceEpoch;
  final rnd = base64Url
      .encode(List<int>.generate(4, (i) => (ts >> (i * 8)) & 0xFF))
      .replaceAll('=', '');
  return '$prefix$ts$rnd';
}

String adminPersonId() => kAdminPersonIds.isNotEmpty ? kAdminPersonIds.first : '';

/// درخواست ساخت کانال اختصاصی خانوادگی و تعیین شورا
class ChannelRequestItem {
  final String id;
  final String uid;
  final String name;
  final String branch;
  final String note;
  final int ts;
  final bool done;
  final int doneAt;
  final bool seen; // false => جدید (قرمز) | true && !done => پیگیری‌نشده (نارنجی)

  const ChannelRequestItem({
    required this.id,
    required this.uid,
    required this.name,
    required this.branch,
    required this.note,
    required this.ts,
    this.done = false,
    this.doneAt = 0,
    this.seen = false,
  });

  String get stateKey => done ? 'done' : (seen ? 'pending' : 'new');
}

/// ذخیره‌سازی و همگام‌سازی درخواست‌های ساخت کانال بین کاربران و پنل مدیر
/// (دقیقاً هم‌الگو با گزارش‌های شجره‌نامه در پنل مدیریت)
class ChannelRequestStore {
  static const String topic = 'channel_requests';
  static const String cacheKey = 'chanreq_cache';
  static const String _seenPrefsKey = 'admin_chanreq_seen_ids';
  static List<ChannelRequestItem> items = [];

  static Future<Set<String>> _loadSeenIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_seenPrefsKey) ?? const []).toSet();
  }

  static Future<void> markSeen(String requestId) async {
    if (requestId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final set = (prefs.getStringList(_seenPrefsKey) ?? const []).toSet();
    if (set.add(requestId)) {
      await prefs.setStringList(_seenPrefsKey, set.toList());
    }
    items = items
        .map((x) => x.id == requestId
            ? ChannelRequestItem(
                id: x.id,
                uid: x.uid,
                name: x.name,
                branch: x.branch,
                note: x.note,
                ts: x.ts,
                done: x.done,
                doneAt: x.doneAt,
                seen: true,
              )
            : x)
        .toList();
  }

  /// فقط درخواست‌هایی که هنوز کانال اختصاصی برای کاربرشان ساخته نشده برگردانده می‌شوند.
  static List<ChannelRequestItem> activeForAdmin() => items
      .where((x) => !ChannelRegistry.hasFamilyCouncilChannel(x.uid))
      .toList();

  static Future<List<ChannelRequestItem>> load() async {
    final list = await ChatService.syncLatest(topic, cacheKey, 'id');
    final seenIds = await _loadSeenIds();
    final doneMap = <String, int>{};
    for (final m in list) {
      if ('${m['ty']}' == 'chanreq_done') {
        final rid = '${m['rid'] ?? ''}';
        final t = ((m['t'] ?? 0) as num).toInt();
        if (rid.isNotEmpty && (doneMap[rid] == null || t > doneMap[rid]!)) {
          doneMap[rid] = t;
        }
      }
    }
    final out = <ChannelRequestItem>[];
    for (final m in list) {
      if ('${m['ty']}' != 'chanreq') continue;
      final id = '${m['id'] ?? ''}';
      if (id.isEmpty) continue;
      final uid = '${m['uid'] ?? ''}';
      // اگر کانال اختصاصی این کاربر ساخته شده باشد، درخواست به‌صورت خودکار حذف می‌شود
      if (ChannelRegistry.hasFamilyCouncilChannel(uid)) continue;
      final doneTs = doneMap[id] ?? 0;
      out.add(ChannelRequestItem(
        id: id,
        uid: uid,
        name: '${m['name'] ?? ''}',
        branch: '${m['branch'] ?? ''}',
        note: '${m['note'] ?? ''}',
        ts: ((m['t'] ?? 0) as num).toInt(),
        done: doneTs > 0,
        doneAt: doneTs,
        seen: seenIds.contains(id) || doneTs > 0,
      ));
    }
    // مرتب‌سازی: جدید ← پیگیری‌نشده ← پیگیری‌شده
    int rank(ChannelRequestItem x) => x.done ? 2 : (x.seen ? 1 : 0);
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return b.ts.compareTo(a.ts);
    });
    items = out;
    return out;
  }

  static Future<bool> hasPendingFor(String uid) async {
    if (uid.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('chanreq_sent_$uid') == true) return true;
    return items.any((x) => x.uid == uid && !x.done);
  }

  static Future<bool> submit({
    required String uid,
    required String name,
    required String branch,
    required String note,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'crq_${uid}_$now';
    final ok = await ChatService.post(topic, {
      'ty': 'chanreq',
      'id': id,
      'uid': uid,
      'name': name,
      'branch': branch,
      'note': note.trim(),
      't': now,
    });
    // ارسال اعلان آنی به مدیر هم‌زمان با ثبت در پنل مدیریت
    final notifOk = await sendToAdmin(
      trf('درخواست ساخت کانال: {0}', [name]),
      'کاربر: $name ($uid)\n'
          '${branch.isNotEmpty ? 'شاخه: $branch\n' : ''}'
          '${note.trim().isNotEmpty ? 'توضیحات:\n${note.trim()}' : 'بدون توضیح اضافی'}',
      uid: uid,
    );
    if (ok || notifOk) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('chanreq_sent_$uid', true);
      items = [
        ChannelRequestItem(
          id: id,
          uid: uid,
          name: name,
          branch: branch,
          note: note.trim(),
          ts: now,
        ),
        ...items.where((x) => x.id != id),
      ];
      return true;
    }
    return false;
  }

  static Future<bool> markDone(ChannelRequestItem item) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post(topic, {
      'ty': 'chanreq_done',
      'id': 'crd_${item.uid}_$now',
      'rid': item.id,
      'uid': item.uid,
      'name': item.name,
      't': now,
    });
    if (ok) {
      if (item.uid.isNotEmpty) {
        await ChatService.post('public', {
          'ty': 'msg',
          'id': 'cr_ok_$now',
          'to': item.uid,
          'n': tr('✅ درخواست ساخت کانال اختصاصی شما بررسی و ثبت شد.'),
          't': now,
        });
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('chanreq_sent_${item.uid}', false);
      }
      items = items
          .map((x) => x.id == item.id
              ? ChannelRequestItem(
                  id: x.id,
                  uid: x.uid,
                  name: x.name,
                  branch: x.branch,
                  note: x.note,
                  ts: x.ts,
                  done: true,
                  doneAt: now,
                )
              : x)
          .toList()
        ..sort((a, b) {
          if (a.done != b.done) return a.done ? 1 : -1;
          return b.ts.compareTo(a.ts);
        });
    }
    return ok;
  }
}
