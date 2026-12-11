import 'channels.dart';
import 'data.dart';
import 'engine.dart';

int relationDistance(Person a, Person b) {
  final data = AppData.instance;
  if (a.id == b.id) return 0;
  final dist = <String, int>{a.id: 0};
  final q = <String>[a.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final d = dist[cur]!;
    if (d >= 5) continue;
    final p = data.byId(cur);
    if (p == null) continue;
    final next = <String>[
      p.fatherId,
      p.motherId,
      p.partnerId,
    ];
    for (final k in data.childrenIds(cur)) {
      next.add(k);
    }
    for (final n in next) {
      if (n.isEmpty) continue;
      if (!dist.containsKey(n)) {
        dist[n] = d + 1;
        if (n == b.id) return d + 1;
        q.add(n);
      }
    }
  }
  return 99;
}

bool canViewFull(Person target, String? myId, bool isAdmin) {
  if (isAdmin) return true;
  if (myId == null || myId.isEmpty) return false;
  if (myId == target.id) return true;
  if (ChannelRegistry.isCouncilOf(myId, target.id)) return true;
  final me = AppData.instance.byId(myId);
  if (me == null) return false;
  final d = relationDistance(me, target);
  if (target.gender == 'Female') {
    // جزئیات کامل بانوان برای بستگان درجه ۱ و ۲ و ۳
    return d <= 3;
  }
  return d <= 4;
}

/// عمق نسل از پایین (تعداد نسل‌های ثبت‌شده زیر این شخص)
final Map<String, int> _depthCache = {};
int generationsFromBottom(Person p) {
  final cached = _depthCache[p.id];
  if (cached != null) return cached;
  var best = 0;
  for (final k in AppData.instance.childrenIds(p.id)) {
    final c = AppData.instance.byId(k);
    if (c != null) {
      final d = generationsFromBottom(c) + 1;
      if (d > best) best = d;
    }
  }
  _depthCache[p.id] = best;
  return best;
}

/// بانوان «نسل فعلی» (زنده یا تا سه نسل از پایین) = خصوصی
bool isProtectedWoman(Person p) {
  if (p.gender != 'Female') return false;
  if (!p.deceased) return true;
  return generationsFromBottom(p) <= 2;
}

String? commonAncestorName(Person a, Person b) {
  final aa = ancestorMap(a);
  final ab = ancestorMap(b);
  String? best;
  var bestD = 1 << 30;
  aa.forEach((id, d1) {
    final d2 = ab[id];
    if (d2 != null && d1 + d2 < bestD) {
      bestD = d1 + d2;
      best = id;
    }
  });
  if (best == null) return null;
  return AppData.instance.byId(best!)?.displayName;
}

String describeFor(Person p, {String? myId, bool isAdmin = false}) {
  final full = canViewFull(p, myId, isAdmin);
  final data = AppData.instance;
  if (full) return data.describe(p);
  final parts = <String>[];
  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  if (p.gender == 'Female') {
    parts.add('نام محفوظ');
    if (p.surnameAtBirth.isNotEmpty) parts.add('اهل ${p.surnameAtBirth}');
  } else {
    if (father != null && father.name.isNotEmpty) {
      parts.add('فرزند ${shortName(father.name)}');
    }
    if (p.surnameAtBirth.isNotEmpty) {
      parts.add('اهل ${p.surnameAtBirth}');
    }
  }
  return parts.join(' · ');
}


/// نام نمایشی؛ comparison=true فقط برای صحنه‌های نسبت/مقایسه
/// (بانوان نسل‌های قدیمی فقط در آن صحنه‌ها نمایش داده می‌شوند)
String displayNameFor(Person p,
    {String? myId, bool isAdmin = false, bool comparison = false}) {
  if (p.gender != 'Female') return p.displayName;
  if (isAdmin) return p.displayName;
  if (myId != null && myId == p.id) return p.displayName;
  if (canViewFull(p, myId, isAdmin)) return p.displayName;
  if (isProtectedWoman(p)) return 'بانوی خانواده';
  return comparison ? p.displayName : 'بانوی خانواده';
}


bool isLineageMember(Person? p) => p != null && p.rootDistance != null;
