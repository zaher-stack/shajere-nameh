import 'chat.dart';
import 'jalali.dart';
import 'reminders.dart';
import 'session.dart';

class FundDef {
  String id;
  int no; // شمارهٔ صندوق (برای پیدا کردن سریع هنگام تعریف/جستجو)
  String title;
  String desc;
  String kind; // monthly | occasion | custom
  int amount; // مبلغ پیشنهادی (تومان) — ۰ = آزاد
  int minAmount; // کف مبلغ (برای پرداخت دلخواه)
  int maxAmount; // سقف مبلغ
  int deadlineTs; // مهلت (برای مناسبتی) یا سررسید ماهانه
  String gatewayLink; // لینک درگاه پرداخت اختصاصی شورا
  List<String> channelIds; // کانال‌های هدف
  List<String> memberIds; // اعضای واجد شرایط (در صورت allMembers=false)
  bool allMembers; // همه‌ی اعضای کانال‌ها واجد شرایط‌اند
  String managerId; // شورا/مدیر صندوق
  String gateway; // mock | zarinpal | idpay | zibal
  String status; // active | closed
  int t;

  // — موتور اقساط ماهانه (شورا تنظیم می‌کند) —
  String cardNumber; // شماره کارت به کارت شورا
  bool gatewayOn; // پرداخت اینترنتی فعال
  bool cardOn; // کارت به کارت فعال
  int monthStartDay; // روز شروع دورهٔ هر ماه (۱ تا ۲۸)
  int payWindowDays; // مهلت پرداخت هر قسط (روز از شروع دوره)
  bool allowLate; // پرداخت خارج از مهلت فقط وقتی شورا اجازه داده
  int missLimit; // حذف خودکار پس از N قسط عقب‌افتاده (۰ = بدون حذف)
  bool alwaysOpen; // صندوق همیشه‌باز/اختیاری (خیرات، سرفطره، زکات)
  bool urgent; // فوری (اضطراری/تعذیه) — اعلان آنی برای همه
  bool mandatory; // اضطراری: اجباری (true) یا اختیاری (false) — تصمیم شورا
  List<String> managerIds; // مدیران صندوق که شورا اضافه کرده
  List<String> activeMonths; // ماه‌های فعال به کلید YYYY-MM؛ خالی = هر ماه
  Map<String, String> memberFrom; // شروع تعهد هر عضو: '' همه | YYYY-MM | manual:a,b

  FundDef({
    required this.id,
    this.no = 0,
    required this.title,
    this.desc = '',
    this.kind = 'custom',
    this.amount = 0,
    this.minAmount = 0,
    this.maxAmount = 0,
    this.deadlineTs = 0,
    this.gatewayLink = '',
    List<String>? channelIds,
    List<String>? memberIds,
    this.allMembers = true,
    this.managerId = '',
    this.gateway = 'mock',
    this.status = 'active',
    this.t = 0,
    this.cardNumber = '',
    this.gatewayOn = true,
    this.cardOn = true,
    this.monthStartDay = 1,
    this.payWindowDays = 10,
    this.allowLate = false,
    this.missLimit = 0,
    this.alwaysOpen = false,
    this.urgent = false,
    this.mandatory = false,
    List<String>? activeMonths,
    Map<String, String>? memberFrom,
    List<String>? managerIds,
  })  : channelIds = channelIds ?? [],
        memberIds = memberIds ?? [],
        activeMonths = activeMonths ?? [],
        memberFrom = memberFrom ?? {},
        managerIds = managerIds ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'no': no,
        'title': title,
        'desc': desc,
        'kind': kind,
        'amount': amount,
        'min': minAmount,
        'max': maxAmount,
        'dl': deadlineTs,
        'gwlink': gatewayLink,
        'chs': channelIds,
        'mem': memberIds,
        'all': allMembers,
        'mgr': managerId,
        'gw': gateway,
        'st': status,
        't': t,
        'card': cardNumber,
        'gwon': gatewayOn,
        'con': cardOn,
        'msd': monthStartDay,
        'pwd': payWindowDays,
        'late': allowLate,
        'miss': missLimit,
        'ao': alwaysOpen,
        'urg': urgent,
        'mand': mandatory,
        'am': activeMonths,
        'mfrom': memberFrom,
        'mgrs': managerIds,
      };

  static FundDef fromJson(Map<String, dynamic> j) => FundDef(
        id: '${j['id'] ?? ''}',
        no: ((j['no'] ?? 0) as num).toInt(),
        title: '${j['title'] ?? ''}',
        desc: '${j['desc'] ?? ''}',
        kind: '${j['kind'] ?? 'custom'}',
        amount: ((j['amount'] ?? 0) as num).toInt(),
        minAmount: ((j['min'] ?? 0) as num).toInt(),
        maxAmount: ((j['max'] ?? 0) as num).toInt(),
        deadlineTs: ((j['dl'] ?? 0) as num).toInt(),
        gatewayLink: '${j['gwlink'] ?? ''}',
        channelIds:
            List<String>.from((j['chs'] as List?)?.map((e) => '$e') ?? []),
        memberIds:
            List<String>.from((j['mem'] as List?)?.map((e) => '$e') ?? []),
        allMembers: j['all'] == true,
        managerId: '${j['mgr'] ?? ''}',
        gateway: '${j['gw'] ?? 'mock'}',
        status: '${j['st'] ?? 'active'}',
        t: ((j['t'] ?? 0) as num).toInt(),
        cardNumber: '${j['card'] ?? ''}',
        gatewayOn: j['gwon'] ?? true,
        cardOn: j['con'] ?? true,
        monthStartDay: ((j['msd'] ?? 1) as num).toInt(),
        payWindowDays: ((j['pwd'] ?? 10) as num).toInt(),
        allowLate: j['late'] == true,
        missLimit: ((j['miss'] ?? 0) as num).toInt(),
        alwaysOpen: j['ao'] == true,
        urgent: j['urg'] == true,
        mandatory: j['mand'] == true,
        activeMonths:
            List<String>.from((j['am'] as List?)?.map((e) => '$e') ?? []),
        memberFrom: j['mfrom'] is Map
            ? (j['mfrom'] as Map).map((k, v) => MapEntry('$k', '$v'))
            : <String, String>{},
        managerIds:
            List<String>.from((j['mgrs'] as List?)?.map((e) => '$e') ?? []),
      );
}

class PaymentReq {
  String id;
  String fundId;
  String title;
  String desc;
  int amount;
  int minAmount;
  int maxAmount;
  int dueTs;
  String by;
  int t;

  PaymentReq({
    required this.id,
    required this.fundId,
    required this.title,
    this.desc = '',
    this.amount = 0,
    this.minAmount = 0,
    this.maxAmount = 0,
    this.dueTs = 0,
    this.by = '',
    this.t = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'fund': fundId,
        'title': title,
        'desc': desc,
        'amount': amount,
        'min': minAmount,
        'max': maxAmount,
        'due': dueTs,
        'by': by,
        't': t,
      };

  static PaymentReq fromJson(Map<String, dynamic> j) => PaymentReq(
        id: '${j['id'] ?? ''}',
        fundId: '${j['fund'] ?? ''}',
        title: '${j['title'] ?? ''}',
        desc: '${j['desc'] ?? ''}',
        amount: ((j['amount'] ?? 0) as num).toInt(),
        minAmount: ((j['min'] ?? 0) as num).toInt(),
        maxAmount: ((j['max'] ?? 0) as num).toInt(),
        dueTs: ((j['due'] ?? 0) as num).toInt(),
        by: '${j['by'] ?? ''}',
        t: ((j['t'] ?? 0) as num).toInt(),
      );
}

class PaymentRecord {
  String id;
  String reqId;
  String fundId;
  String payerId;
  int amount;
  String refId;
  int ts;
  String status; // ok | failed | pending (گزارش کارت‌به‌کارت در انتظار تأیید شورا)
  String period; // کلید قسط: YYYY-MM (خالی = پرداخت‌های قدیمی)

  PaymentRecord({
    required this.id,
    required this.reqId,
    required this.fundId,
    required this.payerId,
    required this.amount,
    this.refId = '',
    this.ts = 0,
    this.status = 'ok',
    this.period = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'req': reqId,
        'fund': fundId,
        'payer': payerId,
        'amount': amount,
        'ref': refId,
        'ts': ts,
        'st': status,
        'pd': period,
        't': ts,
      };

  static PaymentRecord fromJson(Map<String, dynamic> j) => PaymentRecord(
        id: '${j['id'] ?? ''}',
        reqId: '${j['req'] ?? ''}',
        fundId: '${j['fund'] ?? ''}',
        payerId: '${j['payer'] ?? ''}',
        amount: ((j['amount'] ?? 0) as num).toInt(),
        refId: '${j['ref'] ?? ''}',
        ts: ((j['ts'] ?? 0) as num).toInt(),
        status: '${j['st'] ?? 'ok'}',
        period: '${j['pd'] ?? ''}',
      );
}

class FundRegistry {
  static List<FundDef> funds = [];
  static List<PaymentReq> reqs = [];
  static List<PaymentRecord> payments = [];
  static List<Map<String, dynamic>> nudges = [];

  static Future<void> load() async {
    await seedDefaults();
    final f = await ChatService.syncLatest('funds', 'funds_cache', 'id');
    final synced = f.where((m) => '${m['ty'] ?? ''}' == 'fund').map(FundDef.fromJson).toList();
    for (final s in synced) {
      // پیش‌فرض‌های محلی را حذف نکن اگر شورا هنوز چیزی ذخیره نکرده
      funds.removeWhere((x) => x.id == s.id);
      funds.add(s);
    }
    reqs = f
        .where((m) => '${m['ty'] ?? ''}' == 'req')
        .map(PaymentReq.fromJson)
        .toList();
    nudges = f.where((m) => '${m['ty'] ?? ''}' == 'nudge').toList();
    final p = await ChatService.syncLatest('payments', 'payments_cache', 'id');
    payments = p
        .where((m) => '${m['ty'] ?? ''}' == 'pay')
        .map(PaymentRecord.fromJson)
        .toList();
    await _notifyNew();
    await _notifyUrgent();
    await _notifyNudge();
    await _remindUnpaid();
    await autoRemoveMissed();
  }

  // ——— موتور قسط ماهانه ———

  static const List<String> _faMonths = [
    'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
    'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
  ];

  static String _faDigits(String s) => s
      .replaceAll('0', '۰')
      .replaceAll('1', '۱')
      .replaceAll('2', '۲')
      .replaceAll('3', '۳')
      .replaceAll('4', '۴')
      .replaceAll('5', '۵')
      .replaceAll('6', '۶')
      .replaceAll('7', '۷')
      .replaceAll('8', '۸')
      .replaceAll('9', '۹');

  /// تبدیل تاریخ میلادی به شمسی — با همان موتور تقویم شمسیِ تاریخ تولد
  /// (jalali.dart). نسخهٔ قبلی فرمول دستی داشت و برای تاریخ‌های امروز
  /// سال ۱۸۰۴ و ماه نامعتبر برمی‌گرداند (باگ گزارش‌شده).
  static List<int> _toJalali(DateTime g) {
    final j = Jalali.fromGregorian(g.year, g.month, g.day);
    return [j.jy, j.jm];
  }

  /// تاریخ شمسی خوانا برای نمایش در برنامه — مثال: «۱۴۰۵/۹/۳۰»
  static String faJalaliDate(DateTime g) {
    final j = Jalali.fromGregorian(g.year, g.month, g.day);
    return _faDigits('${j.jy}/${j.jm}/${j.jd}');
  }

  /// ماه/روز شمسی — مثال: «۳۰/۹»
  static String faJalaliDM(DateTime g) {
    final j = Jalali.fromGregorian(g.year, g.month, g.day);
    return _faDigits('${j.jm}/${j.jd}');
  }

  /// تاریخ و ساعت شمسی خوانا — مثال: «۱۴۰۵/۹/۳۰ ۲۳:۲۰»
  /// برای همهٔ جاهایی که قبلاً تاریخ میلادی نشان می‌دادند (نشست‌ها،
  /// گفتگو، اعلان‌ها، امنیت و…) استفاده می‌شود تا همهٔ تاریخ‌ها شمسی باشند.
  static String faJalaliDateTime(DateTime g) {
    final j = Jalali.fromGregorian(g.year, g.month, g.day);
    final hm =
        '${g.hour.toString().padLeft(2, '0')}:${g.minute.toString().padLeft(2, '0')}';
    return _faDigits('${j.jy}/${j.jm}/${j.jd} $hm');
  }

  /// تاریخ شمسی با ارقام لاتین (برای خروجی CSV / اکسل)
  static String jalaliDate(DateTime g) {
    final j = Jalali.fromGregorian(g.year, g.month, g.day);
    return '${j.jy}/${j.jm.toString().padLeft(2, '0')}/${j.jd.toString().padLeft(2, '0')}';
  }

  /// برچسب خوانا برای کلید دوره: «آذر ۱۴۰۵»
  static String faPeriodLabel(String period) {
    final parts = period.split('-');
    if (parts.length != 2) return period;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    if (y == 0 || m < 1 || m > 12) return period;
    final j = _toJalali(DateTime(y, m, 15));
    return '${_faMonths[(j[1] - 1).clamp(0, 11)]} ${_faDigits('${j[0]}')}';
  }

  static String periodOf(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  /// ماه‌هایی که این صندوق فعال است (نزولی)
  static List<String> activePeriods(FundDef f, {DateTime? now}) {
    final n = now ?? DateTime.now();
    if (f.kind == 'occasion' || (f.deadlineTs > 0 && f.kind != 'monthly')) {
      if (f.deadlineTs <= 0) return const [];
      final d = DateTime.fromMillisecondsSinceEpoch(f.deadlineTs);
      return [periodOf(d)];
    }
    if (f.activeMonths.isNotEmpty) {
      final list = f.activeMonths
          .where((p) => p.compareTo(periodOf(n)) <= 0)
          .toList()
        ..sort();
      return list.reversed.toList();
    }
    // هر ماه فعال است: ۶ ماه اخیر تا ماه جاری
    final out = <String>[];
    var y = n.year;
    var m = n.month;
    for (var i = 0; i < 6; i++) {
      out.add('$y-${'$m'.padLeft(2, '0')}');
      m--;
      if (m == 0) {
        m = 12;
        y--;
      }
    }
    return out;
  }

  /// شروع دورهٔ یک ماه
  static DateTime periodStart(FundDef f, String period) {
    final parts = period.split('-');
    final y = int.tryParse(parts[0]) ?? 2000;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 1) : 1;
    final day = f.monthStartDay.clamp(1, 28);
    return DateTime(y, m, day);
  }

  /// آخرین مهلت پرداخت قسط این ماه
  static DateTime payDeadline(FundDef f, String period) =>
      periodStart(f, period).add(Duration(days: f.payWindowDays));

  /// تعهدات یک عضو: ماه‌هایی که باید بپردازد
  /// غایب = از ماهِ ساخت صندوق به بعد (ماه‌های قبل از تأسیس بدهی نیست)؛
  /// '' = همهٔ ماه‌های فعال (انتخاب صریح «از گذشته»)؛
  /// YYYY-MM = از آن ماه به بعد؛ manual:a,b = فقط ماه‌های تیک‌خورده
  static List<String> obligatedPeriods(FundDef f, String payerId) {
    // صندوق اختیاری (همیشه‌باز): نه قسط دارد نه تعهد — هر وقت بخواهد
    // می‌پردازد و هیچ‌وقت «عقب افتاده» نمی‌شود.
    if (f.alwaysOpen) return <String>[];
    // مناسبتی (اضطراری): فقط حالت اجباری تعهد دارد و آن هم فقط همان
    // یک دورهٔ خودش (یک‌بارمصرف؛ بعد از بستن صندوق تمام می‌شود).
    if (f.kind == 'occasion') {
      if (!f.mandatory) return <String>[]; // اختیاری: بدون تعهد
      final isMember = f.allMembers || f.memberIds.contains(payerId);
      if (!isMember) return <String>[];
      if (f.deadlineTs > 0) {
        return [
          periodOf(DateTime.fromMillisecondsSinceEpoch(f.deadlineTs))
        ];
      }
      final act = activePeriods(f);
      return act.isEmpty ? <String>[] : [act.last];
    }
    final act = activePeriods(f).reversed.toList(); // صعودی
    final from = f.memberFrom[payerId];
    if (from != null && from.startsWith('manual:')) {
      final ticks = from.substring(7).split(',').where((s) => s.isNotEmpty);
      return act.where(ticks.contains).toList();
    }
    if (from != null && from.isEmpty) return act; // از گذشته (صریح)
    // عضو خودکار: بدهی فقط از ماه ساخت صندوق
    final created =
        f.t > 0 ? periodOf(DateTime.fromMillisecondsSinceEpoch(f.t)) : '';
    if (created.isEmpty) return act;
    return act.where((p) => p.compareTo(created) >= 0).toList();
  }

  static bool isPaid(String fundId, String period, String payerId) =>
      payments.any((p) =>
          p.fundId == fundId &&
          p.period == period &&
          p.payerId == payerId &&
          p.status == 'ok');

  /// نشان قرمز «پرداخت نشده»: فعال، واجد شرایط، و پرداختِ ماه جاری ثبت
  /// نشده است (درخواستِ در انتظار تأیید کارت‌به‌کارت هم پرداخت محسوب می‌شود).
  /// صندوق‌های همیشه‌باز (خیرات، سرفطره، زکات و…) هرگز نشان قرمز نمی‌گیرند —
  /// فقط صندوق‌های دارای مهلت که برای همین کاربر باز و پرداخت‌نشده‌اند.
  static bool dueFor(FundDef f, String pid) {
    if (f.alwaysOpen) return false;
    if (f.status != 'active' || !isEligible(f, pid)) return false;
    final cur = periodOf(DateTime.now());
    if (isPaid(f.id, cur, pid)) return false;
    if (pendingFor(f.id, cur, pid) != null) return false;
    return true;
  }

  static bool hasDueFor(String pid) => funds.any((f) => dueFor(f, pid));

  static PaymentRecord? pendingFor(
      String fundId, String period, String payerId) {
    final list = payments
        .where((p) =>
            p.fundId == fundId &&
            p.period == period &&
            p.payerId == payerId &&
            p.status == 'pending')
        .toList();
    return list.isEmpty ? null : list.first;
  }

  /// آیا این قسط الان قابل پرداخت است؟
  static bool canPay(FundDef f, String period, {DateTime? now}) {
    if (f.alwaysOpen) return true; // اختیاری: بدون محدودیت زمانی
    final n = now ?? DateTime.now();
    if (n.isBefore(periodStart(f, period))) return false;
    if (n.isBefore(payDeadline(f, period))) return true;
    // خارج از مهلت: فقط با اجازهٔ شورا
    return f.allowLate;
  }

  static bool inWindow(FundDef f, String period, {DateTime? now}) {
    final n = now ?? DateTime.now();
    return !n.isBefore(periodStart(f, period)) &&
        !n.isAfter(payDeadline(f, period));
  }

  /// تعداد قسط‌های عقب‌افتادهٔ یک عضو — فقط برای صندوق‌های ماهیانهٔ
  /// اجباری؛ صندوق‌های اختیاری و مناسبتی/سفارشی هرگز عقب‌افتاده نمی‌شوند.
  static int overdueCount(FundDef f, String payerId, {DateTime? now}) {
    if (f.kind != 'monthly' || f.alwaysOpen) return 0;
    final n = now ?? DateTime.now();
    var c = 0;
    for (final p in obligatedPeriods(f, payerId)) {
      if (isPaid(f.id, p, payerId)) continue;
      if (n.isAfter(payDeadline(f, p))) c++;
    }
    return c;
  }

  static List<String> unpaidPeriods(FundDef f, String payerId) =>
      obligatedPeriods(f, payerId)
          .where((p) => !isPaid(f.id, p, payerId))
          .toList();

  /// صندوق‌های پیش‌فرض همیشه‌باز (تا شورا ذخیره کند)
  static Future<void> seedDefaults() async {
    const defs = [
      ('khayrat', 'صندوق خیرات', 'کمک به نیازمندان — پرداخت همیشه باز است'),
      ('serfitre', 'صندوق سرفطره', 'صدقهٔ سرفطره — پرداخت همیشه باز است'),
      ('zekat', 'صندوق زکات', 'زکات مال — پرداخت همیشه باز است'),
    ];
    for (final (id, title, desc) in defs) {
      if (funds.any((f) => f.id == id)) continue;
      final f = FundDef(
        id: id,
        title: title,
        desc: desc,
        // صندوق‌های همیشه‌بازِ پیش‌فرض، «ماهیانه» نیستند؛ ماهیانه فقط
        // نوعِ صندوقِ قسطیِ شورایی است (پس‌انداز/سرمایه‌گذاری و...).
        kind: 'custom',
        alwaysOpen: true,
        gatewayOn: true,
        cardOn: true,
        payWindowDays: 30,
        allMembers: true,
        t: DateTime.now().millisecondsSinceEpoch,
      );
      funds.add(f);
      try {
        await saveFund(f);
      } catch (_) {}
    }
  }

  static final Set<String> _seenUrgentIds = {};

  /// اعلان آنی صندوق‌های فوری (اضطراری/تعذیه) در اولین دیدن
  static Future<void> _notifyUrgent() async {
    for (final f in funds) {
      if (!f.urgent || f.status != 'active') continue;
      if (!_seenUrgentIds.add(f.id)) continue;
      await Reminders.notifyNow(
          id: 7000 + (f.id.hashCode & 0x7fff),
          title: '🚨 صندوق فوری: ${f.title}',
          body: f.desc.isNotEmpty ? f.desc : 'اعلام فوری شورا — هرچه زودتر پرداخت کنید');
    }
  }

  /// یادآوری ماهانهٔ قسط برای ماه جاریِ صندوق‌های فعال
  static Future<void> _remindUnpaid() async {
    final n = DateTime.now();
    for (final f in funds) {
      if (f.status != 'active' || f.kind != 'monthly') continue;
      for (final p in activePeriods(f, now: n).take(1)) {
        final dl = payDeadline(f, p);
        if (dl.isAfter(n)) {
          await Reminders.at(
              id: 8000 + (f.id.hashCode & 0x3fff) + p.hashCode % 1000,
              title: 'یادآوری قسط: ${f.title}',
              body: '${faPeriodLabel(p)} — تا ${faJalaliDM(dl)} فرصت دارید',
              when: DateTime(dl.year, dl.month, dl.day, 9));
        }
      }
    }
  }

  /// قواعد صندوق: حذف خودکار عضوی که N قسط عقب انداخته (تاریخچه می‌ماند)
  static Future<void> autoRemoveMissed() async {
    for (final f in funds) {
      if (f.alwaysOpen) continue; // اختیاری: نه تعهدی دارد نه حذفی
      if (f.missLimit <= 0 || f.memberIds.isEmpty) continue;
      final n = DateTime.now();
      final toRemove = <String>[];
      for (final m in List.of(f.memberIds)) {
        if (overdueCount(f, m, now: n) >= f.missLimit) toRemove.add(m);
      }
      if (toRemove.isEmpty) continue;
      f.memberIds.removeWhere(toRemove.contains);
      try {
        await saveFund(f);
      } catch (_) {}
    }
  }

  /// آیا این کاربر مدیر این صندوق است؟ (شورا/مدیر سیستم یا مدیر منصوب)
  static bool isManager(FundDef f, String uid, {bool isAdmin = false}) {
    if (uid.isEmpty) return false;
    if (isAdmin || f.managerId == uid) return true;
    return f.managerIds.contains(uid);
  }

  /// تلنگر شورا: به همهٔ اعضایی که پرداخت نکرده‌اند یادآوری می‌رود
  /// (اعلان روی دستگاه‌ها هنگام همگام‌سازی بعدی برنامه).
  static Future<bool> nudge(FundDef f) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return ChatService.post('funds', {
      'ty': 'nudge',
      'id': 'nudge-${f.id}-$ts',
      'fund': f.id,
      't': ts,
    });
  }

  static final Set<String> _seenNudgeIds = {};

  static Future<void> _notifyNudge() async {
    final me = Session.myId;
    if (me.isEmpty) return;
    // آخرین تلنگر هر صندوق
    final latest = <String, Map<String, dynamic>>{};
    for (final n in nudges) {
      final fid = '${n['fund'] ?? ''}';
      if (fid.isEmpty) continue;
      final prev = latest[fid];
      if (prev == null ||
          ((n['t'] ?? 0) as num).toInt() > ((prev['t'] ?? 0) as num).toInt()) {
        latest[fid] = n;
      }
    }
    for (final entry in latest.entries) {
      final id = '${entry.value['id'] ?? ''}';
      if (!_seenNudgeIds.add(id)) continue; // هر تلنگر یک بار
      final f = funds.where((x) => x.id == entry.key).isEmpty
          ? null
          : funds.firstWhere((x) => x.id == entry.key);
      if (f == null || f.status != 'active' || f.alwaysOpen) continue;
      if (!(f.allMembers || f.memberIds.contains(me))) continue;
      if (unpaidPeriods(f, me).isEmpty) continue; // فقط بدهکاران
      await Reminders.notifyNow(
        id: 9100 + (id.hashCode & 0x6ff),
        title: 'تلنگر پرداخت: ${f.title}',
        body: 'پرداخت شما هنوز ثبت نشده است — لطفاً تسویه کنید.',
      );
    }
  }

  /// تأیید پرداخت کارت‌به‌کارت توسط شورا (pending → ok)
  static Future<bool> confirmPending(String paymentId) async {
    final i = payments.indexWhere((p) => p.id == paymentId);
    if (i < 0) return false;
    payments[i].status = 'ok';
    return savePayment(payments[i]);
  }

  static final Set<String> _seenReqIds = {};

  static Future<void> _notifyNew() async {
    for (final r in reqs) {
      if (_seenReqIds.contains(r.id)) continue;
      _seenReqIds.add(r.id);
      if (r.by.isEmpty) continue;
      await Reminders.notifyNow(
          id: 4000 + (r.id.hashCode & 0x7fff),
          title: 'درخواست پرداخت جدید',
          body: '${r.title} — ${r.amount > 0 ? '${r.amount} تومان' : 'مبلغ دلخواه'}');
      if (r.dueTs > 0) {
        final due = DateTime.fromMillisecondsSinceEpoch(r.dueTs);
        final dayBefore =
            DateTime(due.year, due.month, due.day - 1, 18);
        if (dayBefore.isAfter(DateTime.now())) {
          await Reminders.at(
              id: 5000 + (r.id.hashCode & 0x7fff),
              title: 'یادآوری پرداخت',
              body: 'فردا آخرین مهلت: ${r.title}',
              when: dayBefore);
        }
      }
    }
  }

  static Future<bool> saveFund(FundDef f) async {
    // شماره‌گذاری خودکار صندوق‌ها هنگام اولین ذخیره (برای جستجوی سریع)
    if (f.no <= 0) {
      var mx = 0;
      for (final x in funds) {
        if (x.no > mx) mx = x.no;
      }
      f.no = mx + 1;
    }
    f.t = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post('funds', {'ty': 'fund', ...f.toJson()});
    if (ok) {
      funds.removeWhere((x) => x.id == f.id);
      funds.add(f);
    }
    return ok;
  }

  static Future<bool> saveReq(PaymentReq r) async {
    r.t = DateTime.now().millisecondsSinceEpoch;
    final ok = await ChatService.post('funds', {'ty': 'req', ...r.toJson()});
    if (ok) {
      reqs.removeWhere((x) => x.id == r.id);
      reqs.add(r);
    }
    return ok;
  }

  static Future<bool> savePayment(PaymentRecord p) async {
    final ok = await ChatService.post('payments', {'ty': 'pay', ...p.toJson()});
    if (ok) {
      payments.removeWhere((x) => x.id == p.id);
      payments.add(p);
    }
    return ok;
  }

  static bool isEligible(FundDef f, String pid) {
    if (f.status != 'active') return false;
    if (f.managerId == pid) return false;
    if (f.allMembers) {
      return f.memberIds.isEmpty ? true : f.memberIds.contains(pid);
    }
    return f.memberIds.contains(pid);
  }

  static List<PaymentReq> reqsFor(FundDef f) =>
      reqs.where((r) => r.fundId == f.id).toList()
        ..sort((a, b) => b.t.compareTo(a.t));

  static List<PaymentRecord> paysFor(String fundId) =>
      payments.where((p) => p.fundId == fundId).toList()
        ..sort((a, b) => b.ts.compareTo(a.ts));

  static String exportCsv(String fundId) {
    final buf = StringBuffer('نام,شناسه فرد,مبلغ,کد پیگیری,تاریخ,وضعیت\n');
    for (final p in paysFor(fundId)) {
      final dt = DateTime.fromMillisecondsSinceEpoch(p.ts);
      final d = jalaliDate(dt);
      buf.writeln(
          'عضو ${p.payerId},${p.payerId},${p.amount},${p.refId},$d,${p.status == 'ok' ? 'موفق' : 'ناموفق'}');
    }
    return buf.toString();
  }
}
