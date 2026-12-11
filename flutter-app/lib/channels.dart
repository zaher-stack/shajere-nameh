import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'chat.dart';
import 'data.dart';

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

  static Future<void> load() async {
    final list = await ChatService.syncLatest('channels', 'channels_cache', 'id');
    channels = list
        .where((m) => '${m['ty'] ?? ''}' == 'channel')
        .map(ChannelDef.fromJson)
        .toList();
    loadedOnce = true;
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
      name: 'شوراها',
      desc: 'کانال اختصاصی شوراهای طایفه',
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
