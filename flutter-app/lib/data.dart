import 'dart:convert';
import 'i18n.dart';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive.dart';
import 'crypto.dart';
import 'sorani.dart';
import 'fast_gunzip.dart';
import 'web_blob_store.dart';
import 'search/search_options.dart';
import 'dart:async';
import 'session.dart';
import 'net_client.dart';
import 'chat_transport.dart';

String _normalizeSearchField(
  String value,
  SearchCategory category, {
  bool ignoreCase = true,
  bool ignoreDiacriticsAndSymbols = true,
}) {
  var normalized = normalizeSearchText(
    value,
    ignoreCase: ignoreCase,
    ignoreDiacriticsAndSymbols: ignoreDiacriticsAndSymbols,
  );
  // Phone punctuation/spacing is formatting, not a word boundary. Compact
  // both the stored number and a formatted query after the query is tokenized.
  if (category == SearchCategory.contact && ignoreDiacriticsAndSymbols) {
    normalized = normalized.replaceAll(RegExp(r'\s+'), '');
  }
  return normalized;
}

class Person {
  final String id, name, given, surnameNow, surnameAtBirth, nickname, gender;
  final bool deceased;
  final String fatherId, motherId, partnerId, partnerName;
  final String birthYear, birthPlace, bio, mobile, address, profession;
  int? subClanId, rootDistance;

  /// فاصلهٔ ثبت‌شده در ورود داده (rd) — تأییدیهٔ زنجیرهٔ پدری در لحظهٔ
  /// ورود. با بازمحاسبهٔ نسل پاک نمی‌شود و مبنای موتور تک‌تک است.
  int? importRd;

  Person({
    required this.id,
    required this.name,
    required this.given,
    required this.surnameNow,
    required this.surnameAtBirth,
    required this.nickname,
    required this.gender,
    required this.deceased,
    required this.fatherId,
    required this.motherId,
    required this.partnerId,
    required this.partnerName,
    required this.birthYear,
    required this.birthPlace,
    required this.bio,
    required this.mobile,
    required this.address,
    required this.profession,
    this.subClanId,
    this.rootDistance,
    this.importRd,
  });

  factory Person.fromJson(Map<String, dynamic> j) {
    return Person(
      id: j['id'] as String,
      name: j['name'] as String,
      given: j['given'] as String,
      surnameNow: j['sn'] as String,
      surnameAtBirth: j['sab'] as String,
      nickname: j['nick'] as String,
      gender: j['g'] as String,
      deceased: (j['d'] as num) == 1,
      fatherId: j['f'] as String,
      motherId: j['m'] as String,
      partnerId: j['pid'] as String,
      partnerName: j['pn'] as String,
      birthYear: j['by'] as String,
      birthPlace: j['bp'] as String,
      bio: j['bio'] as String,
      mobile: j['mob'] as String,
      address: j['addr'] as String,
      profession: j['prof'] as String,
      subClanId: (j['sc'] as num?)?.toInt(),
      rootDistance: (j['rd'] as num?)?.toInt(),
      importRd: (j['ird'] as num?)?.toInt() ?? (j['rd'] as num?)?.toInt(),
    );
  }

  String get displayName => displayNameIn(currentLang);

  String displayNameIn(AppLang lang) {
    if (name.isEmpty) return trIn(lang, '(نامشخص)');
    if (kI18nDisabled) return name;
    // در حالت کردی، نام با موتور نوشتاری سورانی نمایش داده می‌شود.
    return lang == AppLang.ckb ? soraniConvert(name) : name;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'given': given,
        'sn': surnameNow,
        'sab': surnameAtBirth,
        'nick': nickname,
        'g': gender,
        'd': deceased ? 1 : 0,
        'f': fatherId,
        'm': motherId,
        'pid': partnerId,
        'pn': partnerName,
        'by': birthYear,
        'bp': birthPlace,
        'bio': bio,
        'mob': mobile,
        'addr': address,
        'prof': profession,
        'sc': subClanId,
        'rd': rootDistance,
        'ird': importRd,
      };
}

/// در حالت کردی، متن دادهٔ شجره (مکان، شغل، شرح حال…) را سورانی می‌کند؛ در فارسی دست‌نخورده.
String soraniIfLang(AppLang lang, String v) =>
    (v.isEmpty || kI18nDisabled || lang != AppLang.ckb)
        ? v
        : soraniConvert(v);

String soraniIfCkb(String v) => soraniIfLang(currentLang, v);

String soraniNormWord(String w) => w
    .replaceAll('\u200c', '')
    .replaceAll('\u200f', '')
    .replaceAll('\u200b', '')
    .replaceAll('ك', 'ک')
    .replaceAll('ي', 'ی')
    .replaceAll('ى', 'ی')
    .replaceAll('ة', 'ە')
    .trim();

Future<void> loadSoraniCorrections() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('sorani_corr_v1') ?? '';
    if (raw.isNotEmpty) {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      kSoraniOverrides
        ..clear()
        ..addAll(m.map((k, v) => MapEntry(k, '$v')));
    }
  } catch (_) {}
  unawaited(_refreshSoraniCorrectionsFromServer());
}

Future<void> _refreshSoraniCorrectionsFromServer() async {
  try {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase == null) return;
    final resp = await Net.client
        .get(Uri.parse('$apiBase/sorani/corrections'))
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return;
    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    final corr = (j['corrections'] as Map?) ?? const {};
    final m = corr.map((k, v) => MapEntry('$k', '$v'));
    kSoraniOverrides
      ..clear()
      ..addAll(m);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sorani_corr_v1', jsonEncode(m));
    } catch (_) {}
  } catch (_) {}
}

Future<bool> saveSoraniCorrection(String word, String correction) async {
  final w = soraniNormWord(word);
  final c = correction.trim();
  if (w.isEmpty || c.isEmpty) return false;
  kSoraniOverrides[w] = c;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sorani_corr_v1', jsonEncode(kSoraniOverrides));
  } catch (_) {}
  try {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      await Net.client
          .post(Uri.parse('$apiBase/admin/sorani/correct'),
              headers: Session.authHeaders(jsonContent: true),
              body: jsonEncode(
                  {'word': w, 'correction': c, 'token': Session.authToken}))
          .timeout(const Duration(seconds: 10));
    }
  } catch (_) {}
  return true;
}

Future<bool> deleteSoraniCorrection(String word) async {
  final w = soraniNormWord(word);
  kSoraniOverrides.remove(w);
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sorani_corr_v1', jsonEncode(kSoraniOverrides));
  } catch (_) {}
  try {
    final apiBase = ChatBackendConfig.resolvedApiBase();
    if (apiBase != null) {
      await Net.client
          .post(Uri.parse('$apiBase/admin/sorani/delete'),
              headers: Session.authHeaders(jsonContent: true),
              body: jsonEncode({'word': w, 'token': Session.authToken}))
          .timeout(const Duration(seconds: 10));
    }
  } catch (_) {}
  return true;
}

class SubClan {
  final int id;
  final String name, anchor, desc;
  final int? parent, council;

  SubClan({
    required this.id,
    required this.name,
    required this.anchor,
    required this.desc,
    this.parent,
    this.council,
  });

  String get displayName => displayNameIn(currentLang);

  String displayNameIn(AppLang lang) {
    if (kI18nDisabled || lang != AppLang.ckb) return name;
    return soraniConvert(name);
  }
  String get displayDesc =>
      currentLang == AppLang.ckb ? soraniConvert(desc) : desc;

  factory SubClan.fromJson(Map<String, dynamic> j) {
    return SubClan(
      id: (j['id'] as num).toInt(),
      name: j['name'] as String,
      anchor: j['anchor'] as String,
      desc: j['desc'] as String,
      parent: (j['parent'] as num?)?.toInt(),
      council: (j['council'] as num?)?.toInt(),
    );
  }
}

final titleWords = {
  tr('حاج'),
  tr('حاجی'),
  tr('حاجیه'),
  tr('مام'),
  tr('ماما'),
  tr('وستا'),
  tr('میر'),
  tr('میرزا'),
  tr('خان'),
  tr('خانم'),
  tr('بیگم'),
  tr('بگ'),
  tr('آغا'),
  tr('آقا'),
  tr('شیخ'),
  tr('ملا'),
  tr('مولانا'),
  tr('سید'),
  tr('سیده'),
  tr('بابا'),
  tr('دکتر'),
  tr('مهندس'),
  tr('استاد'),
  tr('شازاده'),
  tr('سردار'),
};

String shortName(String full) {
  final parts = full.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final kept = parts.where((p) => !titleWords.contains(p)).toList();
  if (kept.isEmpty) return full;
  return kept.length <= 2 ? kept.join(' ') : kept.sublist(0, 2).join(' ');
}

class _SearchEntry {
  /// Compact per-person search entry: avoids 3 HashMaps + raw field copies
  /// per person across ~41k records. Strict case/diacritic queries read raw
  /// strings directly from [Person] on demand (rare path).
  static const List<String> _emptyStrings = <String>[];
  static const List<List<String>> _emptyTokens = <List<String>>[];

  final List<String> normNames;
  final List<String> normYears;
  final List<String> normPlaces;
  final List<String> normContact;
  final List<String> normBio;
  final List<String> normRelated;

  final List<List<String>> tokNames;
  final List<List<String>> tokYears;
  final List<List<String>> tokPlaces;
  final List<List<String>> tokContact;
  final List<List<String>> tokBio;
  final List<List<String>> tokRelated;

  _SearchEntry({
    required this.normNames,
    required this.normYears,
    required this.normPlaces,
    required this.normContact,
    required this.normBio,
    required this.normRelated,
    required this.tokNames,
    required this.tokYears,
    required this.tokPlaces,
    required this.tokContact,
    required this.tokBio,
    required this.tokRelated,
  });

  List<String> normFor(SearchCategory c) => switch (c) {
        SearchCategory.names => normNames,
        SearchCategory.years => normYears,
        SearchCategory.places => normPlaces,
        SearchCategory.contact => normContact,
        SearchCategory.biography => normBio,
      };

  List<List<String>> tokensFor(SearchCategory c) => switch (c) {
        SearchCategory.names => tokNames,
        SearchCategory.years => tokYears,
        SearchCategory.places => tokPlaces,
        SearchCategory.contact => tokContact,
        SearchCategory.biography => tokBio,
      };
}

List<String> _rawCategoryFields(Person person, SearchCategory category) =>
    switch (category) {
      SearchCategory.names => <String>[
          person.name,
          person.given,
          person.nickname,
          person.surnameNow,
          person.surnameAtBirth,
        ].where((v) => v.trim().isNotEmpty).toList(),
      SearchCategory.years => <String>[person.birthYear],
      SearchCategory.places => <String>[person.birthPlace, person.address]
          .where((v) => v.trim().isNotEmpty)
          .toList(),
      SearchCategory.contact => <String>[person.mobile]
          .where((v) => v.trim().isNotEmpty)
          .toList(),
      SearchCategory.biography => <String>[person.bio, person.profession]
          .where((v) => v.trim().isNotEmpty)
          .toList(),
    };

List<String> _rawRelatedNames(Person person, Map<String, Person> persons) {
  final father = person.fatherId.isNotEmpty ? persons[person.fatherId] : null;
  final partner =
      person.partnerId.isNotEmpty ? persons[person.partnerId] : null;
  return <String>[
    father?.name ?? '',
    person.partnerName.isNotEmpty ? person.partnerName : (partner?.name ?? ''),
  ].where((v) => v.trim().isNotEmpty).toList();
}

final Set<String> _visibleBoilerplateChars = {
  tr('ب'), tr('ا'), tr('ن'), tr('و'), tr('ی'), tr('خ'), tr('د'), tr('ه'), tr('ف'), tr('ر'), tr('ز'), tr('ل'), tr('م'), tr('ح'), tr('ظ'),
};

Int32List _intersectSorted(Int32List a, Int32List b) {
  final minLen = a.length < b.length ? a.length : b.length;
  final tmp = Int32List(minLen);
  var i = 0, j = 0, k = 0;
  while (i < a.length && j < b.length) {
    final va = a[i];
    final vb = b[j];
    if (va == vb) {
      tmp[k++] = va;
      i++;
      j++;
    } else if (va < vb) {
      i++;
    } else {
      j++;
    }
  }
  return k == tmp.length ? tmp : Int32List.sublistView(tmp, 0, k);
}

class _ParsedBundle {
  final Map<String, Person> persons;
  final List<dynamic> clansJson;
  final List<dynamic> eventsJson;
  _ParsedBundle(this.persons, this.clansJson, this.eventsJson);
}

bool _isGzip(Uint8List b) => b.length > 1 && b[0] == 0x1f && b[1] == 0x8b;

/// فشرده‌سازی/بازکردن امن روی هر دو پلتفرم — dart:io gzip در وب کار نمی‌کند
Uint8List gzipDecodeWebSafe(List<int> bytes) {
  if (kIsWeb) {
    return Uint8List.fromList(const GZipDecoder().decodeBytes(bytes));
  }
  return Uint8List.fromList(gzip.decode(bytes));
}

Uint8List gzipEncodeWebSafe(List<int> bytes) {
  if (kIsWeb) {
    return Uint8List.fromList(const GZipEncoder().encode(bytes));
  }
  return Uint8List.fromList(gzip.encode(bytes));
}

Person _personFromBundleJson(
    Map<String, dynamic> j, String Function(String) intern) {
  return Person(
    id: j['id'] as String,
    name: j['name'] as String,
    given: intern(j['given'] as String),
    surnameNow: intern(j['sn'] as String),
    surnameAtBirth: intern(j['sab'] as String),
    nickname: intern(j['nick'] as String),
    gender: intern(j['g'] as String),
    deceased: (j['d'] as num) == 1,
    fatherId: intern(j['f'] as String),
    motherId: intern(j['m'] as String),
    partnerId: j['pid'] as String,
    partnerName: intern(j['pn'] as String),
    birthYear: intern(j['by'] as String),
    birthPlace: intern(j['bp'] as String),
    bio: j['bio'] as String,
    mobile: j['mob'] as String,
    address: intern(j['addr'] as String),
    profession: intern(j['prof'] as String),
    subClanId: (j['sc'] as num?)?.toInt(),
    rootDistance: (j['rd'] as num?)?.toInt(),
    importRd: (j['ird'] as num?)?.toInt() ?? (j['rd'] as num?)?.toInt(),
  );
}

_ParsedBundle _parseBundle(Uint8List gz) {
  final jsonBytes = _isGzip(gz) ? gzipDecodeWebSafe(gz) : gz;
  final map = jsonDecode(utf8.decode(jsonBytes)) as Map<String, dynamic>;
  // Local ephemeral string intern pool to deduplicate repeated immutable fields
  // (gender, surnames, birthPlace, address, profession, birthYear, etc.).
  // Pool is discarded immediately once parsing completes — 100% lossless.
  final pool = <String, String>{};
  String intern(String s) => s.isEmpty ? '' : (pool[s] ??= s);
  final persons = <String, Person>{};
  for (final raw in map['persons'] as List) {
    final per = _personFromBundleJson(raw as Map<String, dynamic>, intern);
    persons[per.id] = per;
  }
  return _ParsedBundle(persons, map['clans'] as List, map['events'] as List);
}

/// نسخهٔ وب: ساخت Personها در برش‌های کوچک با تنفس به نخ رویداد تا روی
/// گوشی‌های ضعیف صفحه هنگام لود قفل نشود (بازکردن gzip/JSON همچنان یک‌جا است).
Future<_ParsedBundle> _parseBundleWebChunked(Uint8List gz) async {
  // بازکردن gzip با مرورگر (async/نیتیو) اگر در دسترس باشد؛ وگرنه inflate دستی.
  final text = _isGzip(gz) ? await fastGunzipToText(gz) : null;
  final Map<String, dynamic> map;
  if (text != null) {
    map = jsonDecode(text) as Map<String, dynamic>;
  } else {
    final jsonBytes = _isGzip(gz) ? gzipDecodeWebSafe(gz) : gz;
    map = jsonDecode(utf8.decode(jsonBytes)) as Map<String, dynamic>;
  }
  final pool = <String, String>{};
  String intern(String s) => s.isEmpty ? '' : (pool[s] ??= s);
  final persons = <String, Person>{};
  final rawList = map['persons'] as List;
  for (var i = 0; i < rawList.length; i++) {
    final per =
        _personFromBundleJson(rawList[i] as Map<String, dynamic>, intern);
    persons[per.id] = per;
    if (i % 2000 == 1999) await Future<void>.delayed(Duration.zero);
  }
  return _ParsedBundle(persons, map['clans'] as List, map['events'] as List);
}

class AppData {
  AppData._();
  static final AppData instance = AppData._();

  late Map<String, Person> persons;
  late Map<String, List<String>> children;
  late List<SubClan> clans;
  late List<Map<String, dynamic>> events;
  final Map<String, _SearchEntry> _index = {};

  /// ایندکس وارونهٔ فشردهٔ دوتایی (bigram) با آرایه‌های مرتب `Int32List`:
  /// به‌جای نگهداری `Set<String>` حجیم برای هر کاراکتر/bigram، اندیس عددی
  /// افراد در `_idTable` نگه داشته می‌شود (کاهش ۶ تا ۱۰ برابری مصرف رم و
  /// تقاطع خطی سریع‌تر بدون سربار HashSet).
  List<String> _idTable = const [];
  final Map<String, Int32List> _post = {};
  bool loaded = false;

  @visibleForTesting
  Map<String, int> get searchIndexStats {
    var totalEntries = 0;
    for (final list in _post.values) {
      totalEntries += list.length;
    }
    return {
      'persons': _idTable.length,
      'indexEntries': _index.length,
      'postingKeys': _post.length,
      'postingEntries': totalEntries,
    };
  }

  /// تعداد نوه‌های خونی میرمحمدخان (کسانی که فاصلهٔ نسلی‌شان از جدّ
  /// بنیان‌گذار مشخص است)؛ برای چیپ «نوهٔ میرمحمدخان» در صفحهٔ اصلی.
  int bloodDescCount = 0;

  /// موتور تک‌تک «نوه‌های میرمحمدخان» (۱۱۶.۲۳): جمع زنجیرهٔ پدری زنده
  /// به‌علاوهٔ کسانی که در ورود داده با زنجیرهٔ پدری تأیید شده‌اند (rd
  /// ذخیره‌شده) ولی لینک بالادستی‌شان بعداً ویرایش شده — عدد دقیق و مستند.
  int paternalCount = 0;

  /// آمار موتور تک‌تک برای گزارش: کل، زنده، تأییدشده، لینک‌های مرده
  Map<String, dynamic> paternalStats = const {};

  int feVersion = 0;

  String? _passphrase;

  void setPassphrase(String p) => _passphrase = p;

  Future<void> load(String passphrase) async {
    await loadSoraniCorrections();
    _passphrase = passphrase;
    Uint8List? gz;
    try {
      if (kIsWeb) {
        // وب: ابتدا از IndexedDB باینری (بدون محدودیت ~5MB localStorage)
        final cached = await WebBlobStore.getBytes('data.enc');
        if (cached != null && cached.isNotEmpty) {
          gz = await decryptBundle(cached, passphrase);
        }
        // مهاجرت خودکار یک‌باره از localStorage قدیمی به IndexedDB + آزادسازی فضا
        if (gz == null) {
          final prefs = await SharedPreferences.getInstance();
          final b64 = prefs.getString('data_enc_b64') ?? '';
          if (b64.isNotEmpty) {
            final rawEnc = base64Decode(b64);
            gz = await decryptBundle(rawEnc, passphrase);
            if (gz != null) {
              final stored = await WebBlobStore.putBytes('data.enc', rawEnc);
              if (stored) {
                await prefs.remove('data_enc_b64');
              }
            }
          }
        }
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final f = File('${dir.path}/data.enc');
        if (await f.exists()) {
          gz = await decryptBundle(await f.readAsBytes(), passphrase);
        }
      }
    } catch (e) {
      debugPrint('[AppData] local bundle read failed: $e');
    }
    try {
      gz ??= await _loadBundled(passphrase);
    } catch (_) {
      gz = null;
    }
    if (gz == null) {
      ensureLoaded();
      debugPrint('[AppData] load FAILED: no bundle (decrypt/asset)');
      throw Exception('decrypt-failed');
    }
    await _populate(gz);
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedFeV = prefs.getInt('fe_version') ?? 0;
      if (savedFeV > 0) feVersion = savedFeV;
    } catch (_) {}
    debugPrint('[AppData] OK persons=${persons.length} feV=$feVersion');
  }

  Future<Uint8List?> _loadBundled(String passphrase) async {
    final bytes =
        (await rootBundle.load('assets/data.enc')).buffer.asUint8List();
    return decryptBundle(bytes, passphrase);
  }

  void ensureLoaded() {
    if (!loaded) {
      persons = {};
      children = {};
      clans = [];
      events = [];
      loaded = true;
    }
  }

  /// اصلاح خودکار رکوردهایی که پدر (مذکر) و مادر (مؤنث) در خروجی خام
  /// جابه‌جا ثبت شده‌اند (۱۲۱ مورد در شجرهٔ فعلی — از جمله ظاهر بگ احمدی
  /// و محمد بگ دارینه)؛ بدون این اصلاح، مسیر پدری به شاخهٔ مادری می‌رود!
  static int fixSwappedParentsPure(Map<String, Person> persons) {
    var fixed = 0;
    final updates = <String, Person>{};
    for (final p in persons.values) {
      if (p.fatherId.isEmpty || p.motherId.isEmpty) continue;
      final f = persons[p.fatherId];
      final m = persons[p.motherId];
      if (f != null && m != null && f.gender == 'Female' && m.gender == 'Male') {
        updates[p.id] = Person(
          id: p.id,
          name: p.name,
          given: p.given,
          surnameNow: p.surnameNow,
          surnameAtBirth: p.surnameAtBirth,
          nickname: p.nickname,
          gender: p.gender,
          deceased: p.deceased,
          fatherId: p.motherId,
          motherId: p.fatherId,
          partnerId: p.partnerId,
          partnerName: p.partnerName,
          birthYear: p.birthYear,
          birthPlace: p.birthPlace,
          bio: p.bio,
          mobile: p.mobile,
          address: p.address,
          profession: p.profession,
          subClanId: p.subClanId,
          rootDistance: p.rootDistance,
          importRd: p.importRd,
        );
        fixed++;
      }
    }
    updates.forEach((id, p) => persons[id] = p);
    return fixed;
  }

  /// شناسهٔ جد اصلی «سلیمان بگ کنده سوره» — منبع واحد تمام شاخه‌های خاندان
  static const String kSoleimanBegId = 'DTLAJ';
  /// شناسهٔ شاخهٔ ویژهٔ «X هواره خول»
  static const String kHawareKholId = 'BODLI';

  /// ساخت فهرست واحد و رسمی شاخه‌ها بر اساس پسران سلیمان بگ (فقط پسرانی که
  /// فرزند دارند: ۸ پسر + شاخهٔ X هواره خول = ۹ شاخه).
  /// میر محمد خان (START) و سلیمان بگ (DTLAJ) اجداد اصلی‌اند و شاخه نیستند.
  static List<SubClan> canonicalBranchesPure(
    Map<String, Person> persons,
    Map<String, List<String>> children,
    List<SubClan> fallbackClans,
  ) {
    final sol = persons[kSoleimanBegId];
    if (sol == null) return fallbackClans;
    final existingByAnchor = <String, SubClan>{
      for (final c in fallbackClans)
        if (c.anchor.isNotEmpty) c.anchor: c,
    };
    final sons = <Person>[];
    final seen = <String>{};
    for (final p in persons.values) {
      if (p.fatherId == kSoleimanBegId && p.gender == 'Male') {
        final hasKids = (children[p.id]?.isNotEmpty ?? false);
        if (hasKids && seen.add(p.id)) {
          sons.add(p);
        }
      }
    }
    // اطمینان از حضور X هواره خول (BODLI)
    final hk = persons[kHawareKholId];
    if (hk != null && !seen.contains(hk.id) && (children[hk.id]?.isNotEmpty ?? false)) {
      sons.add(hk);
    }
    if (sons.isEmpty) return fallbackClans;
    // مرتب‌سازی از بزرگ به کوچک بر اساس سال تولد (و سپس نام/تعداد فرزندان)
    sons.sort((a, b) {
      if (a.id == kHawareKholId && b.id != kHawareKholId) return 1;
      if (b.id == kHawareKholId && a.id != kHawareKholId) return -1;
      final ea = birthYearOrder(a);
      final eb = birthYearOrder(b);
      if (ea != eb) return ea.compareTo(eb);
      return (children[b.id]?.length ?? 0).compareTo(children[a.id]?.length ?? 0);
    });
    final out = <SubClan>[];
    final usedIds = <int>{};
    var nextId = 1;
    for (var i = 0; i < sons.length; i++) {
      final s = sons[i];
      final old = existingByAnchor[s.id];
      var cid = old?.id ?? nextId;
      while (usedIds.contains(cid)) {
        cid = nextId++;
      }
      usedIds.add(cid);
      if (cid >= nextId) nextId = cid + 1;
      out.add(SubClan(
        id: cid,
        name: s.id == kHawareKholId
            ? tr('X هواره خول')
            : (s.name.isNotEmpty ? s.name : (old?.name ?? trf('شاخه {0}', [i + 1]))),
        anchor: s.id,
        desc: old?.desc ?? trf('شاخهٔ {0} (فرزند سلیمان بگ)', [s.displayName]),
        parent: null,
        council: old?.council,
      ));
    }
    return out;
  }

  Future<void> _populate(Uint8List gz) async {
    final parsed = kIsWeb
        ? await _parseBundleWebChunked(gz)
        : await Isolate.run(() => _parseBundle(gz));
    await Future<void>.delayed(Duration.zero);
    persons = parsed.persons;
    // اصلاح جابه‌جایی پدر/مادر پیش از ساخت فرزندان، شاخه‌ها و نسل‌ها
    fixSwappedParentsPure(persons);
    await Future<void>.delayed(Duration.zero);
    children = {};
    var childIdx = 0;
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        children.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
      if (per.motherId.isNotEmpty) {
        children.putIfAbsent(per.motherId, () => []).add(per.id);
      }
      if (++childIdx % 8000 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    await Future<void>.delayed(Duration.zero);
    sortChildrenByBirth(children, persons);
    final rawClans = parsed.clansJson
        .map((c) => SubClan.fromJson(c as Map<String, dynamic>))
        .toList();
    clans = canonicalBranchesPure(persons, children, rawClans);
    await Future<void>.delayed(Duration.zero);
    events = parsed.eventsJson
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    _computeSubClan();
    if (kIsWeb) {
      // روی وب، ایندکس جستجو را پس از نمایش صفحهٔ اصلی می‌سازیم تا
      // صفحهٔ لودینگ بسیار سریع‌تر باز شود و منجمد به نظر نرسد.
      await Future<void>.delayed(Duration.zero);
      recomputeLineageDistances();
      _index.clear();
      _post.clear();
      _idTable = const [];
      loaded = true;
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (_index.isEmpty && persons.isNotEmpty) {
          _buildSearchIndex();
        }
      });
      return;
    }
    // بازمحاسبهٔ سریع فاصله نسل، سپس ساخت غیرمسدودکنندهٔ ایندکس جستجو در پس‌زمینه
    recomputeLineageDistances();
    loaded = true;
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      _rebuildDerived();
    });
  }

  Future<bool> changePassphrase(String newPass) async {
    final oldPass = _passphrase;
    if (oldPass == null) return false;
    try {
      Uint8List? gz;
      if (kIsWeb) {
        final cached = await WebBlobStore.getBytes('data.enc');
        if (cached != null && cached.isNotEmpty) {
          gz = await decryptBundle(cached, oldPass);
        }
        gz ??= await _loadBundled(oldPass);
        if (gz == null) return false;
        final enc = await encryptBundle(gz, newPass);
        final ok = await WebBlobStore.putBytes('data.enc', enc);
        if (!ok) return false;
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final f = File('${dir.path}/data.enc');
        if (await f.exists()) {
          gz = await decryptBundle(await f.readAsBytes(), oldPass);
        }
        gz ??= await _loadBundled(oldPass);
        if (gz == null) return false;
        final enc = await encryptBundle(gz, newPass);
        await f.writeAsBytes(enc);
      }
      _passphrase = newPass;
      return true;
    } catch (_) {
      return false;
    }
  }

  Person? byId(String id) => persons[id];

  /// مبنای ترتیب «از بزرگ به کوچک»: سال تولد (میلادی/شمسی هر دو —
  /// سال‌های زیر ۱۶۰۰ شمسی فرض می‌شوند)، بدون تاریخ → آخر فهرست.
  static int birthYearOrder(Person p) {
    final v = int.tryParse(p.birthYear.trim()) ?? 0;
    if (v <= 0) return 99999;
    return v > 1600 ? v : v + 621;
  }

  /// ترتیب فرزندان هر پدر/مادر: از بزرگ به کوچک بر اساس سال تولد
  /// (ترتیب ورود به‌عنوان پابند در سال‌های برابر حفظ می‌شود).
  static void sortChildrenByBirth(
      Map<String, List<String>> map, Map<String, Person> src) {
    for (final list in map.values) {
      if (list.length < 2) continue;
      final orig = <String, int>{for (var i = 0; i < list.length; i++) list[i]: i};
      list.sort((a, b) {
        final ea = birthYearOrder(src[a] ?? _unknownPerson);
        final eb = birthYearOrder(src[b] ?? _unknownPerson);
        if (ea != eb) return ea.compareTo(eb);
        return (orig[a] ?? 0).compareTo(orig[b] ?? 0);
      });
    }
  }

  static final Person _unknownPerson = Person(
      id: '', name: '', given: '', surnameNow: '', surnameAtBirth: '',
      nickname: '', gender: '', deceased: false, fatherId: '', motherId: '',
      partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '',
      mobile: '', address: '', profession: '');

  Future<bool> swapData(Uint8List encBlob) async {
    final pass = _passphrase;
    if (pass == null) return false;
    final gz = await decryptBundle(encBlob, pass);
    if (gz == null) return false;
    try {
      if (kIsWeb) {
        // وب: ذخیرهٔ باینری در IndexedDB (ظرفیت صدها مگابایت، بدون base64 اضافی)
        try {
          final stored = await WebBlobStore.putBytes('data.enc', encBlob);
          final prefs = await SharedPreferences.getInstance();
          if (stored) {
            await prefs.remove('data_enc_b64');
          } else {
            await prefs.setString('data_enc_b64', base64Encode(encBlob));
          }
        } catch (_) {}
      } else {
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/data.enc').writeAsBytes(encBlob);
      }
      await _populate(gz);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// اعمال تفاضلی (فقط افراد اضافه‌شده/ویرایش‌شده/حذف‌شده) بدون دانلود کل فایل شجره‌نامه.
  Future<bool> applyTreeDelta({
    required Map<String, dynamic> upserts,
    required List<String> deletes,
    required int version,
    String? passphrase,
  }) async {
    if (persons.isEmpty) return false;
    final nextPersons = Map<String, Person>.from(persons);
    final affected = <String>{};
    for (final pid in deletes) {
      if (pid.isEmpty) continue;
      final old = nextPersons.remove(pid);
      if (old != null && old.partnerId.isNotEmpty) affected.add(old.partnerId);
    }
    for (final entry in upserts.entries) {
      final pid = entry.key;
      final raw = entry.value;
      if (pid.isEmpty || raw is! Map) continue;
      final r = raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
      final given = r['p'] ?? '';
      final surnameNow = r['l'] ?? '';
      final name = ('$given $surnameNow').trim();
      final b = r['b'] ?? '';
      final old = nextPersons[pid];
      final partnerId = r['s'] ?? '';
      nextPersons[pid] = Person(
        id: pid,
        name: name,
        given: given,
        surnameNow: surnameNow,
        surnameAtBirth: r['q'] ?? '',
        nickname: r['N'] ?? '',
        gender: {'m': 'Male', 'f': 'Female', 'o': 'Other'}[r['g']] ?? '',
        deceased: r['z'] == '1',
        fatherId: r['f'] ?? '',
        motherId: r['m'] ?? '',
        partnerId: partnerId,
        partnerName: '',
        birthYear: b.length >= 4 ? b.substring(0, 4) : '',
        birthPlace: r['v'] ?? '',
        bio: r['o'] ?? '',
        mobile: r['u'] ?? '',
        address: r['a'] ?? '',
        profession: r['j'] ?? '',
        importRd: old?.importRd,
      );
      affected.add(pid);
      if (partnerId.isNotEmpty) affected.add(partnerId);
      if (old != null && old.partnerId.isNotEmpty) affected.add(old.partnerId);
    }
    for (final pid in affected) {
      final p = nextPersons[pid];
      if (p == null) continue;
      final pname = p.partnerId.isNotEmpty
          ? (nextPersons[p.partnerId]?.displayName ?? '')
          : '';
      if (p.partnerName != pname) {
        nextPersons[pid] = Person(
          id: p.id,
          name: p.name,
          given: p.given,
          surnameNow: p.surnameNow,
          surnameAtBirth: p.surnameAtBirth,
          nickname: p.nickname,
          gender: p.gender,
          deceased: p.deceased,
          fatherId: p.fatherId,
          motherId: p.motherId,
          partnerId: p.partnerId,
          partnerName: pname,
          birthYear: p.birthYear,
          birthPlace: p.birthPlace,
          bio: p.bio,
          mobile: p.mobile,
          address: p.address,
          profession: p.profession,
          subClanId: p.subClanId,
          rootDistance: p.rootDistance,
          importRd: p.importRd,
        );
      }
    }
    if (nextPersons.length < 1000) return false;
    return replacePersons(nextPersons, version: version, passphrase: passphrase);
  }

  Future<bool> replacePersons(Map<String, Person> newPersons,
      {int? version, String? passphrase}) async {
    // اصلاح جابه‌جایی پدر/مادر پیش از محاسبهٔ نسل، شاخه و ایندکس
    fixSwappedParentsPure(newPersons);
    // ابتدا کل وضعیت جدید (فاصلهٔ نسل و ایندکس جستجو) را بساز و بعد منتشر کن؛
    // وگرنه در پنجرهٔ جایگزینی، افراد rootDistance خالی دارند و ورود با کد
    // معتبر به‌طور موقت با پیام «ورود فقط از خط پدری مجاز است» رد می‌شود.
    Map<String, int> rd;
    Map<String, Object?> idxBundle;
    try {
      final res = await Isolate.run(() => <String, Object?>{
            'rd': AppData.rdMapPure(newPersons),
            'idx': AppData.searchIndexPure(newPersons),
          }).timeout(const Duration(seconds: 120));
      rd = (res['rd'] as Map).cast<String, int>();
      idxBundle = (res['idx'] as Map).cast<String, Object?>();
    } catch (_) {
      rd = rdMapPure(newPersons);
      idxBundle = searchIndexPure(newPersons);
    }
    for (final p in newPersons.values) {
      p.rootDistance = rd[p.id];
    }
    final newChildren = <String, List<String>>{};
    for (final per in newPersons.values) {
      if (per.fatherId.isNotEmpty) {
        newChildren.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
      if (per.motherId.isNotEmpty) {
        newChildren.putIfAbsent(per.motherId, () => []).add(per.id);
      }
    }
    sortChildrenByBirth(newChildren, newPersons);
    // تأییدیهٔ ورود دادهٔ قبلی برای افراد موجود حفظ شود (همگام‌سازی
    // Family Echo افراد را نوسازی می‌کند ولی تأییدیهٔ زنجیرهٔ پدری نباید
    // گم شود — شمارش «نوه‌های میرمحمدخان» به آن وابسته است).
    for (final p in newPersons.values) {
      if (p.importRd == null) {
        final old = persons[p.id];
        if (old != null) p.importRd = old.importRd;
      }
    }
    // انتشار اتمی: از این لحظه به بعد همهچیز سازگار است.
    persons = newPersons;
    children = newChildren;
    clans = canonicalBranchesPure(newPersons, newChildren, clans);
    bloodDescCount = rd.length;
    _applyIndexFromBundle(idxBundle);
    _computeSubClan();
    _computePaternal();
    if (version != null && version > 0) {
      feVersion = version;
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setInt('fe_version', version);
      } catch (_) {}
    }
    loaded = true;
    final pass = passphrase ?? _passphrase;
    if (pass != null) {
      try {
        final map = {
          'persons': persons.values.map((p) => p.toJson()).toList(),
          'clans': clans
              .map((c) => {
                    'id': c.id,
                    'name': c.name,
                    'anchor': c.anchor,
                    'parent': c.parent,
                    'desc': c.desc,
                    'council': c.council,
                  })
              .toList(),
          'events': events,
        };
        // jsonEncode + gzip — سنگین‌ترین بخش ذخیره‌سازی؛ در isolate جدا
        // سقف زمانی تا گیرکردن isolate همگام‌سازی را معطل نکند
        // (در صورت timeout ذخیرهٔ محلی رد می‌شود ولی داده در حافظه سالم است).
        Future<Uint8List> pack() async {
          final raw = utf8.encode(jsonEncode(map));
          return gzipEncodeWebSafe(raw);
        }
        final gzBytes = kIsWeb
            ? await pack()
            : await Isolate.run(pack).timeout(const Duration(seconds: 120));
        final enc = await encryptBundle(gzBytes, pass);
        if (kIsWeb) {
          final stored = await WebBlobStore.putBytes('data.enc', enc);
          final prefs = await SharedPreferences.getInstance();
          if (stored) {
            await prefs.remove('data_enc_b64');
          } else {
            await prefs.setString('data_enc_b64', base64Encode(enc));
          }
        } else {
          final dir = await getApplicationDocumentsDirectory();
          await File('${dir.path}/data.enc').writeAsBytes(enc);
        }
      } catch (_) {}
    }
    return true;
  }

  /// انتساب قطعی شاخه از یک منبع واحد (پسران سلیمان بگ + X هواره خول):
  /// ۱) ابتدا زنجیرهٔ پدری (بعد از اصلاح جابه‌جایی پدر/مادر) تا رسیدن به یکی از
  ///    لنگرهای ۹ شاخه پیمایش می‌شود — پس رضا احمدی دقیقاً «شاخهٔ حسین بگ
  ///    چمپاراو» می‌گیرد، نه میر محمد خان!
  /// ۲) میر محمد خان (START) و سلیمان بگ (DTLAJ) اجداد اصلی‌اند و شاخه نیستند.
  void _computeSubClan() {
    final anchors = <String, int>{};
    for (final c in clans) {
      if (c.anchor.isNotEmpty) anchors[c.anchor] = c.id;
    }
    final subOf = <String, int?>{};

    for (final p in persons.values) {
      // اجداد اصلی (میر محمد خان و سلیمان بگ) هیچ شاخه‌ای ندارند
      if (p.id == 'START' || p.id == kSoleimanBegId) {
        subOf[p.id] = null;
        continue;
      }
      var cur = p.id;
      int? found;
      final seen = <String>{};
      for (var step = 0; step < 64; step++) {
        if (cur.isEmpty || !seen.add(cur)) break;
        final hit = anchors[cur];
        if (hit != null) {
          found = hit;
          break;
        }
        final cp = persons[cur];
        if (cp == null) break;
        cur = cp.fatherId;
      }
      subOf[p.id] = found;
    }
    for (final p in persons.values) {
      p.subClanId = subOf[p.id];
    }
  }

  /// بازسازی نسل + ایندکس جستجو خارج از ترد اصلی — رفع لگِ هنگام
  /// همگام‌سازی داده‌ها و شروع برنامه (لگ ۱۵ ثانیه‌ای چت/بروزرسانی)
  Future<void> _rebuildDerived() async {
    final ps = persons;
    try {
      final res = await Isolate.run(() {
        return <String, Object?>{
          'rd': AppData.rdMapPure(ps),
          'idx': AppData.searchIndexPure(ps),
        };
      });
      final rd = (res['rd'] as Map).cast<String, int>();
      final idxBundle = (res['idx'] as Map).cast<String, Object?>();
      for (final p in ps.values) {
        p.rootDistance = rd[p.id];
      }
      bloodDescCount = rd.length;
      _computePaternal();
      _applyIndex(
        (idxBundle['idx'] as Map).cast<String, _SearchEntry>(),
        (idxBundle['post'] as Map).cast<String, Int32List>(),
        (idxBundle['ids'] as List).cast<String>(),
      );
    } catch (_) {
      // در صورت شکست isolate، همان محاسبهٔ همگام
      recomputeLineageDistances();
      _buildSearchIndex();
    }
  }

  void _applyIndex(
    Map<String, _SearchEntry> idx,
    Map<String, Int32List> post,
    List<String> ids,
  ) {
    _index
      ..clear()
      ..addAll(idx);
    _post
      ..clear()
      ..addAll(post);
    _idTable = ids;
  }

  /// نسل تا ریشه (میر محمد خان) — فقط از خط پدری.
  /// ورود به برنامه صرفاً برای فرزندان پدری طایفه مجاز است؛
  /// نسبت‌شناسی به‌وسیلهٔ مسیرهای مادری همچنان محاسبه می‌شود.
  void recomputeLineageDistances() {
    final dist = rdMapPure(persons);
    for (final p in persons.values) {
      p.rootDistance = dist[p.id];
    }
    bloodDescCount = dist.length;
    _computePaternal();
  }

  /// موتور تک‌تک: هر نفر یکی‌یکی از پدر بالا می‌رود تا به میر محمد خان برسد.
  /// فقط سمت پدری — از مادر هرگز حساب نمی‌شود (چرخه و لینک خراب مهار می‌شود).
  static Map<String, dynamic> paternalAuditPure(Map<String, Person> persons) {
    int live = 0, verifiedOnly = 0, deadMale = 0, deadFemale = 0, deadOther = 0;
    final depths = <int, int>{};
    for (final p in persons.values) {
      var cur = p.id;
      var hops = 0;
      final seen = <String>{};
      var reached = false;
      while (hops < 64) {
        if (cur == 'START') {
          reached = true;
          break;
        }
        if (!seen.add(cur)) break; // لینک چرخه‌ای
        final f = cur == p.id ? p.fatherId : (persons[cur]?.fatherId ?? '');
        if (f.isEmpty) break;
        cur = f;
        hops++;
      }
      if (reached) {
        live++;
        depths[hops] = (depths[hops] ?? 0) + 1;
      } else if (p.importRd != null) {
        // در ورود داده زنجیرهٔ پدری‌اش به میر محمد خان تأیید شده بود
        // (importRd با بازمحاسبهٔ نسل پاک نمی‌شود)
        verifiedOnly++;
      } else if (p.gender == 'Male') {
        deadMale++;
      } else if (p.gender == 'Female') {
        deadFemale++;
      } else {
        deadOther++;
      }
    }
    return {
      'count': live + verifiedOnly,
      'live': live,
      'verified': verifiedOnly,
      'deadMale': deadMale,
      'deadFemale': deadFemale,
      'deadOther': deadOther,
      'depths': depths,
    };
  }

  void _computePaternal() {
    final r = paternalAuditPure(persons);
    paternalCount = (r['count'] as num).toInt();
    paternalStats = r;
  }

  /// نسخهٔ خالص فاصلهٔ نسل تا ریشه — قابل اجرا در isolate (BFS خطی O(n))
  static Map<String, int> rdMapPure(Map<String, Person> persons) {
    final pat = <String, List<String>>{};
    for (final per in persons.values) {
      if (per.fatherId.isNotEmpty) {
        pat.putIfAbsent(per.fatherId, () => []).add(per.id);
      }
    }
    final dist = <String, int>{};
    if (persons.containsKey('START')) {
      final qIds = <String>['START'];
      final qDepth = <int>[0];
      final seen = <String>{'START'};
      var head = 0;
      while (head < qIds.length) {
        final id = qIds[head];
        final d = qDepth[head];
        head++;
        dist[id] = d;
        if (d >= 45) continue;
        for (final ch in pat[id] ?? const <String>[]) {
          if (seen.add(ch)) {
            qIds.add(ch);
            qDepth.add(d + 1);
          }
        }
      }
    }
    return dist;
  }

  String describe(Person p, {AppLang? lang}) {
    final langEff = lang ?? currentLang;
    final parts = <String>[];
    final father = p.fatherId.isNotEmpty ? byId(p.fatherId) : null;
    if (father != null && father.name.isNotEmpty) {
      parts.add(trfIn(
          langEff, 'فرزند {0}', [shortName(father.displayNameIn(langEff))]));
    }
    if (p.surnameAtBirth.isNotEmpty) {
      parts.add(trfIn(
          langEff, 'اهل {0}', [soraniIfLang(langEff, p.surnameAtBirth)]));
    } else if (p.surnameNow.isNotEmpty) {
      parts.add(trfIn(
          langEff, 'اهل {0}', [soraniIfLang(langEff, p.surnameNow)]));
    }
    if (p.subClanId != null) {
      final c = clanById(p.subClanId!);
      if (c != null) {
        parts.add(trfIn(langEff, 'شاخه‌ی {0}', [c.displayNameIn(langEff)]));
      }
    }
    return parts.join(' · ');
  }

  /// Backwards-compatible names-and-relatives search used by tree matching.
  /// User-facing screens use [searchAdvanced] with their privacy policy.
  List<Person> search(String q, {int limit = 100}) => searchAdvanced(
        q,
        options: const SearchOptions.namesOnly(),
        limit: limit,
        includeRelatedNames: true,
        canSearchSensitive: (_) => true,
      );

  /// Searches the selected person fields and ranks the most relevant matches.
  ///
  /// `personFilter` limits the candidate set (for example, to a TreeScope).
  /// Sensitive fields are searched only when `canSearchSensitive` permits it.
  /// For people without full detail access, `visibleNameFields` supplies the
  /// public name/description strings that may safely be matched.
  List<Person> searchAdvanced(
    String q, {
    SearchOptions options = const SearchOptions(),
    int limit = 100,
    bool includeRelatedNames = true,
    bool Function(Person person)? personFilter,
    bool Function(Person person)? canSearchSensitive,
    Iterable<String> Function(Person person)? visibleNameFields,
  }) {
    if (limit <= 0 || !options.hasAnyCategory) return const [];
    if (_index.isEmpty && persons.isNotEmpty) {
      _buildSearchIndex();
    }
    final query = normalizeSearchText(
      q,
      ignoreCase: options.ignoreCase,
      ignoreDiacriticsAndSymbols: options.ignoreDiacriticsAndSymbols,
    );
    final queryTokens = searchTokens(query);
    if (queryTokens.isEmpty) return const [];

    final useDefaultNormalization =
        options.ignoreCase && options.ignoreDiacriticsAndSymbols;
    final scored = <Person, double>{};
    final sortKeys = <Person, String>{};

    // پیش‌فیلتر با ایندکس وارونهٔ فشرده (`Int32List`): به‌جای پیمایش همهٔ افراد،
    // فقط کاندیداهای ممکن امتیازدهی می‌شوند (مصرف رم بسیار پایین‌تر و سرچ فوری).
    Iterable<Person> source = persons.values;
    if (useDefaultNormalization) {
      final pool = _candidatesFor(queryTokens, options.matchMode);
      if (pool != null) {
        // در حالت همه‌کلمات، کاندیداهای «تطابق نزدیکِ پیشوندی» (احمدپور برای
        // احمدی) هم به استخر اضافه می‌شوند تا امتیازدهی آن‌ها را رتبه‌بندی کند.
        Iterable<String> merged = pool;
        if (options.matchMode == SearchMatchMode.allWords) {
          final extra = <String>{};
          for (final tok in queryTokens) {
            final w = _prefixCandidates(tok);
            if (w != null) extra.addAll(w);
          }
          if (extra.isNotEmpty) {
            merged = <String>{...pool, ...extra};
          }
        }
        if (merged.isEmpty) {
          // هیچ کاندیدایی با حروف کوئری نمی‌خواند؛ فقط در صورت امکان
          // تطابق تقریبی (غلط املایی، کوئری بلند) جستجوی کامل انجام می‌شود.
          source = queryTokens.any((t) => t.length >= 4)
              ? persons.values
              : const <Person>[];
        } else {
          source = merged.map(byId).whereType<Person>();
        }
      }
    }

    List<String> normalizedValues(
      SearchCategory category,
      List<String> raw,
      List<String> cachedNormalized,
    ) {
      if (useDefaultNormalization) return cachedNormalized;
      return raw
          .map((value) => _normalizeSearchField(
                value,
                category,
                ignoreCase: options.ignoreCase,
                ignoreDiacriticsAndSymbols: options.ignoreDiacriticsAndSymbols,
              ))
          .where((value) => value.isNotEmpty)
          .toList();
    }

    for (final person in source) {
      if (personFilter != null && !personFilter(person)) continue;
      final entry = _index[person.id];
      if (entry == null) continue;
      final canSeeDetails = canSearchSensitive?.call(person) ?? false;
      final activeFields = <SearchCategory, List<String>>{};
      final activeFieldTokens = <SearchCategory, List<List<String>>>{};
      var relatedNames = const <String>[];
      var relatedNameTokens = const <List<String>>[];

      for (final category in SearchCategory.values) {
        if (!options.includes(category)) continue;
        if (category != SearchCategory.names && !canSeeDetails) continue;

        if (category == SearchCategory.names && !canSeeDetails) {
          final visible =
              visibleNameFields?.call(person) ?? <String>[person.displayName];
          final normalizedVisible = visible
              .where((value) => value.trim().isNotEmpty)
              .map((value) => _normalizeSearchField(
                    value,
                    SearchCategory.names,
                    ignoreCase: options.ignoreCase,
                    ignoreDiacriticsAndSymbols:
                        options.ignoreDiacriticsAndSymbols,
                  ))
              .where((value) => value.isNotEmpty)
              .toList();
          activeFields[category] = normalizedVisible;
          activeFieldTokens[category] =
              normalizedVisible.map(searchTokens).toList();
          continue;
        }

        final normalized = useDefaultNormalization
            ? entry.normFor(category)
            : normalizedValues(
                category,
                _rawCategoryFields(person, category),
                const <String>[],
              );
        activeFields[category] = normalized;
        activeFieldTokens[category] = useDefaultNormalization
            ? entry.tokensFor(category)
            : normalized.map(searchTokens).toList();
        if (category == SearchCategory.names &&
            includeRelatedNames &&
            canSeeDetails) {
          relatedNames = useDefaultNormalization
              ? entry.normRelated
              : normalizedValues(
                  SearchCategory.names,
                  _rawRelatedNames(person, persons),
                  const <String>[],
                );
          relatedNameTokens = useDefaultNormalization
              ? entry.tokRelated
              : relatedNames.map(searchTokens).toList();
        }
      }

      var total = 0.0;
      var matchedWords = 0;
      var weakWords = 0;
      var nameHit = false;
      for (final token in queryTokens) {
        var best = 0.0;
        var namesBest = 0.0;
        for (final field in activeFieldTokens.entries) {
          final fieldWeight = _categoryWeight(field.key);
          for (final tokens in field.value) {
            final score = _tokenScore(token, tokens) * fieldWeight;
            if (score > best) best = score;
            if (field.key == SearchCategory.names && score > namesBest) {
              namesBest = score;
            }
          }
        }
        for (final tokens in relatedNameTokens) {
          final score = _tokenScore(token, tokens) * 3.25;
          if (score > best) best = score;
          if (score > namesBest) namesBest = score;
        }
        if (best > 0) {
          matchedWords++;
          total += best;
          if (namesBest > 0) nameHit = true;
        } else if (options.matchMode == SearchMatchMode.allWords) {
          // تطابق نزدیکِ فقط‌نام (مثلاً «احمدپور» برای کوئری «احمدی»): پیشوند
          // مشترک دست‌کم ۴ حرفی با یکی از توکن‌های نام خود شخص. این‌ها همیشه
          // زیر تطابق کامل می‌مانند ولی از نتایج نامربوط بالاترند.
          final weak = _weakPrefixScore(
                  token,
                  activeFieldTokens[SearchCategory.names] ??
                      const <List<String>>[]) *
              _categoryWeight(SearchCategory.names);
          if (weak > 0) {
            weakWords++;
            matchedWords++;
            total += weak;
            nameHit = true;
          } else {
            total = 0;
            break;
          }
        }
      }

      if (matchedWords == 0 ||
          (options.matchMode == SearchMatchMode.allWords &&
              matchedWords != queryTokens.length)) {
        continue;
      }

      // Whole-name, year, and field-phrase matches outrank loose token hits.
      final exactName = (activeFields[SearchCategory.names] ?? const <String>[])
          .any((value) => value == query);
      final exactYear = (activeFields[SearchCategory.years] ?? const <String>[])
          .any((value) => value == query);
      if (exactName) {
        total += 24;
      } else if (exactYear) {
        total += 14;
      } else {
        var phraseBoost = 0.0;
        for (final field in activeFields.entries) {
          for (final value in field.value) {
            if (value.contains(query)) {
              final boost = field.key == SearchCategory.names ? 5.0 : 2.5;
              if (boost > phraseBoost) phraseBoost = boost;
            }
          }
        }
        total += phraseBoost;
      }
      if (options.matchMode == SearchMatchMode.anyWord) {
        total += matchedWords / queryTokens.length;
      }

      // همهٔ توکن‌های کوئری در نام خود شخص باشند (با هر ترتیبی) ← ردیف اول.
      if (queryTokens.length >= 2 && !exactName) {
        final nameFieldTokens = activeFieldTokens[SearchCategory.names] ??
            const <List<String>>[];
        var allInNames = nameFieldTokens.isNotEmpty;
        for (final token in queryTokens) {
          var ok = false;
          for (final toks in nameFieldTokens) {
            if (_tokenScore(token, toks) > 0) {
              ok = true;
              break;
            }
          }
          if (!ok) {
            allInNames = false;
            break;
          }
        }
        if (allInNames) total += 14;
      }

      // فقط تطابق نزدیک (پیشوند مشترک) ← پایین‌تر از هر تطابق کامل
      if (weakWords > 0) total = total * 0.55 - weakWords * 0.5;
      // کوئری چندکلمه‌ای که هیچ توکنی در نام/بستگان نخورد (فقط زندگینامه و…) ↓
      if (queryTokens.length >= 2 && !nameHit) total *= 0.55;

      scored[person] = total;
      var sortName = person.displayName;
      if (!canSeeDetails && visibleNameFields != null) {
        final iterator = visibleNameFields(person).iterator;
        if (iterator.moveNext()) sortName = iterator.current;
      }
      sortKeys[person] = normalizeSearchText(sortName);
    }

    final list = scored.keys.toList()
      ..sort((a, b) {
        final scoreOrder = scored[b]!.compareTo(scored[a]!);
        if (scoreOrder != 0) return scoreOrder;
        final nameOrder = sortKeys[a]!.compareTo(sortKeys[b]!);
        if (nameOrder != 0) return nameOrder;
        return a.id.compareTo(b.id);
      });
    return list.take(limit).toList();
  }

  /// مجموعهٔ کاندیداهای جستجو از روی ایندکس وارونهٔ فشردهٔ `Int32List`.
  /// تقاطع/اتحاد خطی O(n+m) روی آرایه‌های مرتب — بدون تخصیص HashSet.
  /// `null` یعنی اسکن کامل (مثلاً کاراکتر تک‌حرفی مشترک در واژه‌های نمایشی
  /// عمومی مانند «بانوی خانواده»، تا بدون پرکردن ایندکس با ۵۷۷هزار سطر مرده،
  /// دقیقاً همان نتیجه حاصل شود).
  Iterable<String>? _candidatesFor(
      List<String> queryTokens, SearchMatchMode mode) {
    if (_post.isEmpty || _idTable.isEmpty || queryTokens.isEmpty) return null;
    final emptyInt = Int32List(0);
    final per = <Int32List>[];
    for (final tok in queryTokens) {
      if (tok.length == 1 && _visibleBoilerplateChars.contains(tok)) {
        if (mode == SearchMatchMode.anyWord) return null;
        // در حالت allWords می‌توانیم این توکن همگانی را نادیده بگیریم؛
        // اگر تنها توکن بود، اسکن کامل انجام می‌شود.
        continue;
      }
      final keys = <String>[];
      if (tok.length >= 2) {
        for (var i = 0; i < tok.length - 1; i++) {
          keys.add('b:${tok.substring(i, i + 2)}');
        }
      } else {
        keys.add(tok);
      }
      keys.sort((a, b) => (_post[a]?.length ?? 0).compareTo(_post[b]?.length ?? 0));
      Int32List? cur;
      for (final k in keys) {
        final s = _post[k];
        if (s == null || s.isEmpty) {
          cur = emptyInt;
          break;
        }
        cur = cur == null ? s : _intersectSorted(cur, s);
        if (cur.isEmpty) break;
      }
      per.add(cur ?? emptyInt);
    }
    if (per.isEmpty) return null;
    if (mode == SearchMatchMode.allWords) {
      per.sort((a, b) => a.length.compareTo(b.length));
      var res = per.first;
      for (var i = 1; i < per.length; i++) {
        if (res.isEmpty) break;
        res = _intersectSorted(res, per[i]);
      }
      return res.map((ord) => _idTable[ord]);
    }
    if (per.length == 1) {
      return per.first.map((ord) => _idTable[ord]);
    }
    final union = <int>{};
    for (final list in per) {
      for (var i = 0; i < list.length; i++) {
        union.add(list[i]);
      }
    }
    return union.map((ord) => _idTable[ord]);
  }

  static double _categoryWeight(SearchCategory category) => switch (category) {
        SearchCategory.names => 4.8,
        SearchCategory.years => 5.2,
        SearchCategory.places => 3.7,
        SearchCategory.contact => 3.5,
        SearchCategory.biography => 2.8,
      };

  static double _tokenScore(String queryToken, List<String> values) {
    for (final value in values) {
      if (value == queryToken) return 2.0;
    }
    for (final value in values) {
      if (value.startsWith(queryToken)) return 1.6;
    }
    for (final value in values) {
      if (value.contains(queryToken)) return 1.45;
    }
    if (queryToken.length >= 4) {
      for (final value in values) {
        if (value.length >= 3 && _close(value, queryToken)) return 1.0;
      }
    }
    return 0;
  }

  /// امتیاز «تطابق نزدیکِ فقط‌نام»: پیشوند مشترک حداقل ۴ حرفی با توکن نام
  /// (احمدپور برای احمدی) یا برعکسِ آن (احمد برای احمدی). فقط وقتی هیچ
  /// تطابق عادی‌ای نیست صدا زده می‌شود و همیشه زیر تطابق کامل می‌ماند.
  static double _weakPrefixScore(String token, List<List<String>> nameTokens) {
    if (token.length < 4) return 0;
    final pref = token.substring(0, 4);
    var best = 0.0;
    for (final toks in nameTokens) {
      for (final v in toks) {
        if (v.length < 3) continue;
        if (v.startsWith(pref)) {
          if (1.25 > best) best = 1.25;
        } else if (token.startsWith(v) && v.length >= 3) {
          if (0.85 > best) best = 0.85;
        }
      }
      if (best == 1.25) return best;
    }
    return best;
  }

  /// کاندیداهای تطابق نزدیک: اشتراک پستینگ‌های دوتاییِ چهار حرف اول توکن —
  /// متمم استخر اصلی تا «احمدپور»‌ها هم در نتایج نزدیک بیایند.
  Iterable<String>? _prefixCandidates(String token) {
    if (_post.isEmpty || _idTable.isEmpty || token.length < 4) return null;
    if (_visibleBoilerplateChars.contains(token)) return null;
    final pref = token.substring(0, 4);
    final keys = <String>[
      for (var i = 0; i < pref.length - 1; i++) 'b:${pref.substring(i, i + 2)}'
    ];
    keys.sort(
        (a, b) => (_post[a]?.length ?? 0).compareTo(_post[b]?.length ?? 0));
    Int32List? cur;
    for (final k in keys) {
      final s = _post[k];
      if (s == null || s.isEmpty) return const <String>[];
      cur = cur == null ? s : _intersectSorted(cur, s);
      if (cur.isEmpty) break;
    }
    return cur?.map((ord) => _idTable[ord]);
  }

  void _buildSearchIndex() {
    _applyIndexFromBundle(searchIndexPure(persons));
  }

  void _applyIndexFromBundle(Map<String, Object?> bundle) {
    _applyIndex(
      (bundle['idx'] as Map).cast<String, _SearchEntry>(),
      (bundle['post'] as Map).cast<String, Int32List>(),
      (bundle['ids'] as List).cast<String>(),
    );
  }

  /// ایندکس جستجو + ایندکس وارونهٔ فشردهٔ دوتایی (bigram) با `Int32List` مرتب.
  /// به‌دلیل پیمایش یک‌باره و صعودی افراد، هیچ `Set<String>` موقتی برای حذف
  /// تکرار ساخته نمی‌شود (`list.last != ord`). نسخهٔ خالص برای اجرا در isolate.
  static Map<String, Object?> searchIndexPure(Map<String, Person> persons) {
    final idx = indexMapPure(persons);
    final ids = List<String>.of(idx.keys, growable: false);
    final rawPost = <String, List<int>>{};
    for (var ord = 0; ord < ids.length; ord++) {
      final e = idx[ids[ord]]!;
      void addToken(String text) {
        if (text.isEmpty) return;
        for (var i = 0; i < text.length; i++) {
          final ch = text[i];
          if (!_visibleBoilerplateChars.contains(ch)) {
            final l = rawPost[ch];
            if (l == null) {
              rawPost[ch] = <int>[ord];
            } else if (l.last != ord) {
              l.add(ord);
            }
          }
          if (i + 1 < text.length) {
            final bg = 'b:${text.substring(i, i + 2)}';
            final l = rawPost[bg];
            if (l == null) {
              rawPost[bg] = <int>[ord];
            } else if (l.last != ord) {
              l.add(ord);
            }
          }
        }
      }

      void addTokenGroups(List<List<String>> groups) {
        for (var gi = 0; gi < groups.length; gi++) {
          final tokens = groups[gi];
          for (var ti = 0; ti < tokens.length; ti++) {
            addToken(tokens[ti]);
          }
        }
      }

      addTokenGroups(e.tokNames);
      addTokenGroups(e.tokYears);
      addTokenGroups(e.tokPlaces);
      addTokenGroups(e.tokContact);
      addTokenGroups(e.tokBio);
      addTokenGroups(e.tokRelated);
    }
    final post = <String, Int32List>{
      for (final entry in rawPost.entries)
        entry.key: Int32List.fromList(entry.value),
    };
    return {'idx': idx, 'post': post, 'ids': ids};
  }

  /// نسخهٔ خالص ایندکس جستجو — فشرده، بدون نگه‌داشتن ۳ HashMap و کپی خام به ازای هر فرد.
  static Map<String, _SearchEntry> indexMapPure(Map<String, Person> persons) {
    final out = <String, _SearchEntry>{};
    List<String> normList(List<String> raw, SearchCategory cat) {
      final res = <String>[];
      for (final v in raw) {
        final n = _normalizeSearchField(v, cat);
        if (n.isNotEmpty) res.add(n);
        // جستجو با املای سورانی هم بیابد: شکل سورانی‌شدهٔ فیلد هم ایندکس می‌شود.
        if (cat == SearchCategory.names ||
            cat == SearchCategory.places ||
            cat == SearchCategory.biography) {
          final sv = soraniConvert(v);
          if (sv != v) {
            final sn = _normalizeSearchField(sv, cat);
            if (sn.isNotEmpty && sn != n) res.add(sn);
          }
        }
      }
      return res.isEmpty ? _SearchEntry._emptyStrings : res;
    }

    List<List<String>> tokList(List<String> norm) {
      if (norm.isEmpty) return _SearchEntry._emptyTokens;
      return List<List<String>>.generate(
        norm.length,
        (i) => searchTokens(norm[i]),
        growable: false,
      );
    }

    for (final person in persons.values) {
      final nNames = normList(
        _rawCategoryFields(person, SearchCategory.names),
        SearchCategory.names,
      );
      final nYears = normList(
        _rawCategoryFields(person, SearchCategory.years),
        SearchCategory.years,
      );
      final nPlaces = normList(
        _rawCategoryFields(person, SearchCategory.places),
        SearchCategory.places,
      );
      final nContact = normList(
        _rawCategoryFields(person, SearchCategory.contact),
        SearchCategory.contact,
      );
      final nBio = normList(
        _rawCategoryFields(person, SearchCategory.biography),
        SearchCategory.biography,
      );
      final nRelated = normList(
        _rawRelatedNames(person, persons),
        SearchCategory.names,
      );
      out[person.id] = _SearchEntry(
        normNames: nNames,
        normYears: nYears,
        normPlaces: nPlaces,
        normContact: nContact,
        normBio: nBio,
        normRelated: nRelated,
        tokNames: tokList(nNames),
        tokYears: tokList(nYears),
        tokPlaces: tokList(nPlaces),
        tokContact: tokList(nContact),
        tokBio: tokList(nBio),
        tokRelated: tokList(nRelated),
      );
    }
    return out;
  }

  static bool _close(String a, String b) {
    if (a == b) return true;
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0, j = 0, diff = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
      } else {
        diff++;
        if (diff > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    diff += (a.length - i) + (b.length - j);
    return diff <= 1;
  }

  List<String> childrenIds(String id) => children[id] ?? const [];

  /// Relationship predicates used by the chart. Keep the edge source tied to
  /// the person's stored parent/partner IDs; a shared row or visual proximity
  /// must never be treated as a family relationship.
  bool isParentOf(String parentId, String childId) {
    if (parentId.isEmpty || childId.isEmpty || parentId == childId) {
      return false;
    }
    final child = byId(childId);
    return child != null &&
        (child.fatherId == parentId || child.motherId == parentId);
  }

  List<String> sharedParentIds(String firstId, String secondId) {
    final first = byId(firstId);
    final second = byId(secondId);
    if (first == null || second == null || firstId == secondId) {
      return const [];
    }
    final firstParents = <String>{first.fatherId, first.motherId}..remove('');
    final secondParents = <String>{second.fatherId, second.motherId}
      ..remove('');
    return firstParents.intersection(secondParents).toList();
  }

  bool areSiblings(String firstId, String secondId) =>
      sharedParentIds(firstId, secondId).isNotEmpty;

  Map<String, List<String>>? _reversePartnersCache;
  Map<String, Person>? _reversePartnersFor;

  Map<String, List<String>> _ensureReversePartners() {
    if (_reversePartnersCache != null && identical(_reversePartnersFor, persons)) {
      return _reversePartnersCache!;
    }
    final rev = <String, List<String>>{};
    for (final p in persons.values) {
      if (p.partnerId.isNotEmpty) {
        rev.putIfAbsent(p.partnerId, () => []).add(p.id);
      }
    }
    _reversePartnersCache = rev;
    _reversePartnersFor = persons;
    return rev;
  }

  /// همهٔ همسران یک فرد (یک‌طرفه/دوطرفه + والدِ مقابلِ فرزندان) با پیچیدگی O(1).
  /// در Family Echo بیش از ۸ هزار پیوند همسری فقط یک‌طرفه یا از طریق فرزند ذخیره شده‌اند.
  List<Person> spousesOf(String personId) {
    final person = byId(personId);
    if (person == null) return const [];
    final seen = <String>{};
    final out = <Person>[];
    void addId(String id) {
      if (id.isEmpty || id == personId || !seen.add(id)) return;
      final sp = byId(id);
      if (sp != null) out.add(sp);
    }
    addId(person.partnerId);
    final rev = _ensureReversePartners()[personId];
    if (rev != null) {
      for (final rid in rev) addId(rid);
    }
    for (final cid in childrenIds(personId)) {
      final k = byId(cid);
      if (k == null) continue;
      if (person.gender == 'Female') {
        addId(k.fatherId);
      } else if (person.gender == 'Male') {
        addId(k.motherId);
      } else {
        if (k.fatherId != personId) addId(k.fatherId);
        if (k.motherId != personId) addId(k.motherId);
      }
    }
    return out;
  }

  /// Some older records only store a partner link on one side or only via shared children.
  bool arePartners(String firstId, String secondId) {
    if (firstId.isEmpty || secondId.isEmpty || firstId == secondId) {
      return false;
    }
    final first = byId(firstId);
    final second = byId(secondId);
    if (first?.partnerId == secondId || second?.partnerId == firstId) return true;
    for (final cid in childrenIds(firstId)) {
      final k = byId(cid);
      if (k != null && (k.fatherId == secondId || k.motherId == secondId)) {
        return true;
      }
    }
    return false;
  }

  String? partnerIdOf(String personId) {
    final list = spousesOf(personId);
    return list.isEmpty ? null : list.first.id;
  }

  List<String> siblingsIds(String id) {
    final p = byId(id);
    if (p == null) return [];
    final set = <String>{};
    for (final par in [p.fatherId, p.motherId]) {
      if (par.isEmpty) continue;
      for (final c in childrenIds(par)) {
        if (c != id) set.add(c);
      }
    }
    return set.toList();
  }

  int bloodCount(String anchorId) {
    if (anchorId.isEmpty || !persons.containsKey(anchorId)) return 0;
    final seen = <String>{anchorId};
    final q = <String>[anchorId];
    var head = 0;
    while (head < q.length) {
      final cur = q[head++];
      for (final ch in childrenIds(cur)) {
        if (seen.add(ch)) q.add(ch);
      }
    }
    return seen.length;
  }

  /// شناسه‌های «نوهٔ میرمحمدخان» — همان مبنای patentCount (زنجیرهٔ پدری
  /// تا START یا تأییدشده در ورود داده).
  Set<String> paternalIdSet() {
    final out = <String>{};
    for (final p in persons.values) {
      var cur = p.id;
      var hops = 0;
      final seen = <String>{};
      var reached = false;
      while (hops < 64) {
        if (cur == 'START') {
          reached = true;
          break;
        }
        if (!seen.add(cur)) break;
        final f = cur == p.id ? p.fatherId : (persons[cur]?.fatherId ?? '');
        if (f.isEmpty) break;
        cur = f;
        hops++;
      }
      if (reached || p.importRd != null) out.add(p.id);
    }
    return out;
  }

  /// همهٔ افراد زیرِ یک لنگر (شامل خودش) — همان BFS عضوگیری memberCount (خطی O(n))
  Set<String> subtreeIds(String anchorId) {
    if (anchorId.isEmpty || !persons.containsKey(anchorId)) return <String>{};
    final seen = <String>{anchorId};
    final q = <String>[anchorId];
    var head = 0;
    while (head < q.length) {
      final cur = q[head++];
      for (final ch in childrenIds(cur)) {
        if (seen.add(ch)) q.add(ch);
      }
    }
    return seen;
  }

  /// آمار جنسیت و زنده/فوتی یک مجموعه افراد — برای نمودارهای آماری
  static Map<String, int> personStats(Iterable<Person> people) {
    var total = 0, male = 0, female = 0, other = 0, live = 0, dead = 0;
    for (final p in people) {
      total++;
      if (p.gender == 'Male') {
        male++;
      } else if (p.gender == 'Female') {
        female++;
      } else {
        other++;
      }
      if (p.deceased) {
        dead++;
      } else {
        live++;
      }
    }
    return {
      'total': total,
      'male': male,
      'female': female,
      'other': other,
      'live': live,
      'dead': dead,
    };
  }

  /// بسامد فامیلی/شهرت‌ها (شهرت امروز، وگرنه شهرت هنگام تولد)
  static Map<String, int> surnameTally(Iterable<Person> people) {
    final m = <String, int>{};
    for (final p in people) {
      var s = p.surnameNow.trim();
      if (s.isEmpty) s = p.surnameAtBirth.trim();
      if (s.isNotEmpty) m[s] = (m[s] ?? 0) + 1;
    }
    return m;
  }

  /// منبع واحد شمارش اعضای هر شاخه (دقیقاً مطابق subClanId خط پدری)
  int memberCount(int clanId) {
    var n = 0;
    for (final p in persons.values) {
      if (p.subClanId == clanId) n++;
    }
    return n;
  }

  SubClan? clanById(int id) {
    for (final c in clans) {
      if (c.id == id) return c;
    }
    return null;
  }
}

String normKey(String s) {
  var out = s;
  final ar = {
    'ي': tr('ی'),
    'ى': tr('ی'),
    'ك': tr('ک'),
    'ة': tr('ه'),
    'ؤ': tr('و'),
    'إ': tr('ا'),
    'أ': tr('ا'),
    'ٱ': tr('ا'),
    'آ': tr('ا'),
    'ئ': tr('ی'),
  };
  ar.forEach((k, v) => out = out.replaceAll(k, v));
  final sb = StringBuffer();
  for (final rune in out.runes) {
    if (rune >= 0x064B && rune <= 0x065F) continue;
    if (rune == 0x0670) continue;
    if (rune == 0x200c || rune == 0x200e || rune == 0x200f) continue;
    sb.writeCharCode(rune);
  }
  out = sb.toString().toLowerCase();
  out = out.replaceAll(RegExp(r'[()\[\]{}،,._\-*/\\|~+=<>@#$%^&!?;:]'), ' ');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  return out.replaceAll(' ', '');
}
