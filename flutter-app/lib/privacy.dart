import 'channels.dart';
import 'i18n.dart';
import 'data.dart';
import 'engine.dart';
import 'security_settings.dart';

class ChatPermission {
  final bool allowed;
  final String reason;
  const ChatPermission(this.allowed, [this.reason = '']);
}

int relationDistance(Person a, Person b) {
  final data = AppData.instance;
  if (a.id == b.id) return 0;
  final dist = <String, int>{a.id: 0};
  final q = <String>[a.id];
  while (q.isNotEmpty) {
    final cur = q.removeAt(0);
    final d = dist[cur]!;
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

/// بانوان نسل‌های جدید زنده (پیش‌فرض: نسل ۱۲ و ۱۳ به بالا که در قید حیات هستند).
/// بانوان متوفی یا نسل‌های قدیمی (قبل از ۱۲) آزادند و در مقایسه نسبت‌ها هم نمایش داده می‌شوند.
bool isProtectedWoman(Person p) {
  if (p.gender != 'Female') return false;
  if (p.deceased) return false;
  final minGen = SecuritySettings.I.womenMinGen;
  if (p.rootDistance != null) {
    return p.rootDistance! >= minGen;
  }
  // بانوان زنده بدون rootDistance (همسران/خط مادری) با عمق از پایین محافظت می‌شوند
  return generationsFromBottom(p) <= 2;
}

bool canViewFull(Person target, String? myId, bool isAdmin) {
  if (isAdmin) return true;
  if (myId == null || myId.isEmpty) return false;
  if (myId == target.id) return true;
  if (ChannelRegistry.isCouncilOf(myId, target.id)) return true;
  final s = SecuritySettings.I;
  final limit = s.degreeLimit;
  if (limit >= 999) return true;
  if (s.mode == 'women') {
    // مردان، بانوان متوفی و بانوان نسل‌های قدیمی (< womenMinGen) آزاد هستند
    if (!isProtectedWoman(target)) return true;
  }
  final me = AppData.instance.byId(myId);
  if (me == null) return false;
  return relationDistance(me, target) <= limit;
}

/// آیا این شخص اصلاً در لیست‌ها/جستجو/شجره برای کاربر فعلی دیده شود؟
/// اگر `hideProtectedWomen` روشن باشد، بانوان زنده نسل ۱۲+ برای افراد فراتر از درجه مجاز
/// حتی با اسم «بانوی خانواده» هم نمایش داده نمی‌شوند.
bool canSeePerson(Person target, String? myId, bool isAdmin) {
  if (isAdmin) return true;
  if (myId != null && myId == target.id) return true;
  if (!SecuritySettings.I.hideProtectedWomen) return true;
  if (!isProtectedWoman(target)) return true;
  return canViewFull(target, myId, isAdmin);
}

/// شماره تلفن و نشانی — قانون جداگانه و قابل تنظیم مدیر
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

// ===== بررسی محرمیت شرعی/خانوادگی برای گفتگوی مستقیم =====
bool _areSiblings(Person a, Person b) {
  if (a.fatherId.isNotEmpty && a.fatherId == b.fatherId) return true;
  if (a.motherId.isNotEmpty && a.motherId == b.motherId) return true;
  return false;
}

bool _isUncleOrAuntOf(Person u, Person n) {
  final data = AppData.instance;
  for (final parId in [n.fatherId, n.motherId]) {
    if (parId.isEmpty) continue;
    final par = data.byId(parId);
    if (par != null && _areSiblings(u, par)) return true;
  }
  final anc = ancestorMap(n);
  for (final ancId in anc.keys) {
    final a = data.byId(ancId);
    if (a != null && _areSiblings(u, a)) return true;
  }
  return false;
}

/// محارم: خود شخص، همسر، پدر/مادر/اجداد، فرزند/نوه/نوادگان، برادر/خواهر، عمو/عمه/دایی/خاله، برادرزاده/خواهرزاده.
/// پسرعمو ↔ دخترعمو و سایر غیرمحارم مقدار false برمی‌گردانند.
bool isMahram(Person a, Person b) {
  if (a.id == b.id) return true;
  if (AppData.instance.arePartners(a.id, b.id)) return true;
  final ancA = ancestorMap(a);
  if (ancA.containsKey(b.id)) return true;
  final ancB = ancestorMap(b);
  if (ancB.containsKey(a.id)) return true;
  if (_areSiblings(a, b)) return true;
  if (_isUncleOrAuntOf(a, b) || _isUncleOrAuntOf(b, a)) return true;
  return false;
}

/// بررسی مجاز بودن گفتگوی مستقیم (DM) بین کاربر فعلی و مخاطب
ChatPermission canChatWith(Person target, String? myId, bool isAdmin) {
  if (isAdmin) return const ChatPermission(true);
  if (myId == null || myId.isEmpty) {
    return       ChatPermission(false, tr('ابتدا وارد حساب کاربری خود شوید.'));
  }
  if (myId == target.id) return const ChatPermission(true);
  final s = SecuritySettings.I;
  if (s.chatWomanRule == 'open') return const ChatPermission(true);
  final me = AppData.instance.byId(myId);
  if (me == null) return       ChatPermission(false, tr('مشخصات حساب یافت نشد.'));
  final meFemale = me.gender == 'Female';
  final targetFemale = target.gender == 'Female';
  if (!meFemale && !targetFemale) return const ChatPermission(true);
  if (meFemale && targetFemale && s.chatFemaleSameSexOpen) {
    return const ChatPermission(true);
  }
  if (s.chatWomanRule == 'cousins') {
    if (relationDistance(me, target) <= 4) return const ChatPermission(true);
    return       ChatPermission(
      false,
      tr('بر اساس تنظیمات حریم خصوصی، گفتگوی مستقیم فقط تا بستگان نزدیک (پسرعمو/دخترعمو) مجاز است.'),
    );
  }
  if (isMahram(me, target)) return const ChatPermission(true);
  return       ChatPermission(
    false,
    tr('برای حفظ حریم خصوصی بانوان، گفتگوی مستقیم فقط با محارم (پدر، مادر، برادر، خواهر، عمو، عمه، دایی، خاله، همسر و فرزندان) مجاز است.'),
  );
}

/// بررسی مجاز بودن صدور کد دعوت برای `target` توسط `myId`
bool canIssueInviteFor(Person target, String? myId, bool isAdmin) {
  if (!isLineageMember(target)) return false;
  if (isAdmin) return true;
  if (myId == null || myId.isEmpty) return false;
  final s = SecuritySettings.I;
  if (!s.inviteLimitOn || s.inviteLimit >= 999) return true;
  final me = AppData.instance.byId(myId);
  if (me == null) return false;
  return relationDistance(me, target) <= s.inviteLimit;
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
    {String? myId, bool isAdmin = false, bool? fullAccess, AppLang? lang}) {
  final langEff = lang ?? currentLang;
  final full = fullAccess ?? canViewFull(p, myId, isAdmin);
  final data = AppData.instance;
  if (full) return data.describe(p, lang: langEff);
  final parts = <String>[];
  final father = p.fatherId.isNotEmpty ? data.byId(p.fatherId) : null;
  if (p.gender == 'Female') {
    parts.add(trIn(langEff, 'نام محفوظ'));
    if (p.surnameAtBirth.isNotEmpty) parts.add(trfIn(langEff, 'اهل {0}', [soraniIfLang(langEff, p.surnameAtBirth)]));
  } else {
    if (father != null && father.name.isNotEmpty) {
      parts.add(trfIn(langEff, 'فرزند {0}', [shortName(father.displayNameIn(langEff))]));
    }
    if (p.surnameAtBirth.isNotEmpty) {
      parts.add(trfIn(langEff, 'اهل {0}', [soraniIfLang(langEff, p.surnameAtBirth)]));
    }
  }
  return parts.join(' · ');
}

/// نام نمایشی؛ comparison=true فقط برای صحنه‌های نسبت/مقایسه
/// (بانوان متوفی و نسل‌های قدیمی قبل از ۱۲ آزادند)
String displayNameFor(Person p,
    {String? myId,
    bool isAdmin = false,
    bool comparison = false,
    bool? fullAccess,
    AppLang? lang}) {
  final langEff = lang ?? currentLang;
  if (p.gender != 'Female') return p.displayNameIn(langEff);
  if (isAdmin) return p.displayNameIn(langEff);
  if (myId != null && myId == p.id) return p.displayNameIn(langEff);
  if (!isProtectedWoman(p)) return p.displayNameIn(langEff);
  if (fullAccess ?? canViewFull(p, myId, isAdmin)) {
    return p.displayNameIn(langEff);
  }
  if (comparison) {
    return isProtectedWoman(p)
        ? trIn(langEff, 'بانوی خانواده')
        : p.displayNameIn(langEff);
  }
  return trIn(langEff, 'بانوی خانواده');
}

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

  bool isVisible(Person person) {
    if (isAdmin || (myId != null && myId == person.id)) return true;
    if (!SecuritySettings.I.hideProtectedWomen) return true;
    if (!isProtectedWoman(person)) return true;
    return _detailIds.contains(person.id);
  }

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
        ...data.spousesOf(id).map((s) => s.id),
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

  if (s.mode == 'women') {
    for (final person in data.persons.values) {
      if (!isProtectedWoman(person)) accessible.add(person.id);
    }
  }

  for (final person in data.persons.values) {
    if (ChannelRegistry.isCouncilOf(myId, person.id)) {
      accessible.add(person.id);
    }
  }
  return accessible;
}

bool canSearchDetailsFor(Person person, {String? myId, bool isAdmin = false}) =>
    canViewFull(person, myId, isAdmin);

List<String> publicSearchNamesFor(Person person,
    {String? myId, bool isAdmin = false, bool? fullAccess}) {
  if (SecuritySettings.I.hideProtectedWomen &&
      !isAdmin &&
      (myId == null || myId != person.id) &&
      isProtectedWoman(person) &&
      !(fullAccess ?? canViewFull(person, myId, isAdmin))) {
    return const <String>[];
  }
  return <String>[
    displayNameFor(person,
        myId: myId, isAdmin: isAdmin, fullAccess: fullAccess),
    describeFor(person, myId: myId, isAdmin: isAdmin, fullAccess: fullAccess),
  ].where((value) => value.trim().isNotEmpty).toList();
}

bool isLineageMember(Person? p) => p != null && p.rootDistance != null;
