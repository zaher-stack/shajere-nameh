import 'channels.dart';
import 'data.dart';
import 'engine.dart';
import 'security_settings.dart';

int relationDistance(Person a, Person b) {
  final data = AppData.instance;
  if (a.id == b.id) return 0;
  final dist = <String, int>{a.id: 0};
  final q = <String>[a.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final d = dist[cur]!;
    // سقف جست‌وجو با توجه به حداکثر درجهٔ قابل تنظیم مدیر (۱۰) + حاشیه
    if (d >= 15) continue;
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
  final s = SecuritySettings.I;
  final limit = s.degreeLimit;
  if (limit >= 999) return true; // بدون محدودیت
  // حالت «فقط خانم‌ها»: پروفایل و اطلاعات مردان برای همه قابل مشاهده است؛
  // محدودیت درجه فقط روی اطلاعات خانم‌ها اعمال می‌شود.
  if (s.mode == 'women' && target.gender != 'Female') return true;
  final me = AppData.instance.byId(myId);
  if (me == null) return false;
  final d = relationDistance(me, target);
  return d <= limit;
}

/// شماره تلفن و نشانی — قانون جداگانه و قابل تنظیم مدیر
/// (پیش‌فرض مانند قبل: فقط تا درجهٔ مشخص؛ «خاموش» یا «بدون محدودیت» = آزاد)
bool canViewContact(Person target, String? myId, bool isAdmin) {
  if (isAdmin) return true;
  if (myId == null || myId.isEmpty) return false;
  if (myId == target.id) return true;
  final s = SecuritySettings.I;
  final limit = s.contactLimit;
  if (limit >= 999) return true;
  final me = AppData.instance.byId(myId);
  if (me == null) return false;
  return relationDistance(me, target) <= limit;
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

String describeFor(Person p,
    {String? myId, bool isAdmin = false, bool? fullAccess}) {
  final full = fullAccess ?? canViewFull(p, myId, isAdmin);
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
    {String? myId,
    bool isAdmin = false,
    bool comparison = false,
    bool? fullAccess}) {
  if (p.gender != 'Female') return p.displayName;
  if (isAdmin) return p.displayName;
  if (myId != null && myId == p.id) return p.displayName;
  if (fullAccess ?? canViewFull(p, myId, isAdmin)) return p.displayName;
  if (comparison) {
    return isProtectedWoman(p) ? 'بانوی خانواده' : p.displayName;
  }
  return 'بانوی خانواده';
}

/// Precomputes a user's detail visibility once for a full search pass.
/// Calling [canViewFull] separately for every result would repeat a graph walk
/// per person, so search screens use this compact visibility snapshot.
class PersonSearchPrivacy {
  final String? myId;
  final bool isAdmin;
  final Set<String> _detailIds;

  factory PersonSearchPrivacy({String? myId, bool isAdmin = false}) {
    return PersonSearchPrivacy._(
        myId, isAdmin, _detailAccessIdsFor(myId: myId, isAdmin: isAdmin));
  }

  PersonSearchPrivacy._(this.myId, this.isAdmin, this._detailIds);

  bool canSearchDetails(Person person) => _detailIds.contains(person.id);

  List<String> publicNameFields(Person person) => publicSearchNamesFor(
        person,
        myId: myId,
        isAdmin: isAdmin,
        fullAccess: canSearchDetails(person),
      );
}

Set<String> _detailAccessIdsFor({String? myId, bool isAdmin = false}) {
  final data = AppData.instance;
  if (isAdmin) return data.persons.keys.toSet();
  if (myId == null || myId.isEmpty || data.byId(myId) == null) {
    return <String>{};
  }

  final s = SecuritySettings.I;
  final limit = s.degreeLimit;
  final accessible = <String>{};

  if (limit < 999) {
    final distances = <String, int>{myId: 0};
    final queue = <String>[myId];
    while (queue.isNotEmpty) {
      final id = queue.removeAt(0);
      final distance = distances[id]!;
      if (distance >= limit) continue;
      final person = data.byId(id);
      if (person == null) continue;
      final neighbours = <String>[
        person.fatherId,
        person.motherId,
        person.partnerId,
        ...data.childrenIds(id),
      ];
      for (final other in neighbours) {
        if (other.isEmpty ||
            data.byId(other) == null ||
            distances.containsKey(other)) {
          continue;
        }
        distances[other] = distance + 1;
        queue.add(other);
      }
    }
    accessible.addAll(distances.keys);
  } else {
    accessible.addAll(data.persons.keys);
  }

  // در حالت «فقط خانم‌ها» اطلاعات مردان بدون محدودیت درجه است
  if (s.mode == 'women') {
    for (final person in data.persons.values) {
      if (person.gender != 'Female') accessible.add(person.id);
    }
  }

  for (final person in data.persons.values) {
    if (ChannelRegistry.isCouncilOf(myId, person.id)) {
      accessible.add(person.id);
    }
  }
  return accessible;
}

/// Whether a search screen may search private detail fields for this person.
bool canSearchDetailsFor(Person person, {String? myId, bool isAdmin = false}) =>
    canViewFull(person, myId, isAdmin);

/// Only strings already safe to display are returned for name-only matching.
/// This prevents search from revealing a protected person's hidden name or
/// other private fields through result inclusion or ordering.
List<String> publicSearchNamesFor(Person person,
    {String? myId, bool isAdmin = false, bool? fullAccess}) {
  return <String>[
    displayNameFor(person,
        myId: myId, isAdmin: isAdmin, fullAccess: fullAccess),
    describeFor(person, myId: myId, isAdmin: isAdmin, fullAccess: fullAccess),
  ].where((value) => value.trim().isNotEmpty).toList();
}

bool isLineageMember(Person? p) => p != null && p.rootDistance != null;
