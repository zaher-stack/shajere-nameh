import 'chat.dart';
import 'reminders.dart';

class FundDef {
  String id;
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
  bool alwaysOpen; // صندوق همیشه‌باز (خیرات، سرفطره، زکات)
  bool urgent; // فوری (اضطراری/تعذیه) — اعلان آنی برای همه
  List<String> activeMonths; // ماه‌های فعال به کلید YYYY-MM؛ خالی = هر ماه
  Map<String, String> memberFrom; // شروع تعهد هر عضو: '' همه | YYYY-MM | manual:a,b

  FundDef({
    required this.id,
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
    List<String>? activeMonths,
    Map<String, String>? memberFrom,
  })  : channelIds = channelIds ?? [],
        memberIds = memberIds ?? [],
        activeMonths = activeMonths ?? [],
        memberFrom = memberFrom ?? {};

  Map<String, dynamic> toJson() => {
        'id': id,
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
        'am': activeMonths,
        'mfrom': memberFrom,
      };

  static FundDef fromJson(Map<String, dynamic> j) => FundDef(
        id: '${j['id'] ?? ''}',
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
        activeMonths:
            List<String>.from((j['am'] as List?)?.map((e) => '$e') ?? []),
        memberFrom: j['mfrom'] is Map
            ? (j['mfrom'] as Map).map((k, v) => MapEntry('$k', '$v'))
            : <String, String>{},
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
    final p = await ChatService.syncLatest('payments', 'payments_cache', 'id');
    payments = p
        .where((m) => '${m['ty'] ?? ''}' == 'pay')
        .map(PaymentRecord.fromJson)
        .toList();
    await _notifyNew();
    await _notifyUrgent();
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

  /// تبدیل تاریخ میلادی به شمسی (برای برچسب ماه‌ها)
  static List<int> _toJalali(DateTime g) {
    final gy = g.year;
    final gm = g.month;
    final gd = g.day;
    const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    final gy2 = gm > 2 ? gy + 1 : gy;
    var days = 355666 +
        (365 * gy) +
        ((gy2 + 3) ~/ 4) -
        ((gy2 + 99) ~/ 100) +
        ((gy2 + 399) ~/ 400) +
        gd +
        gdm[gm - 1];
    var jy = -1595 + (33 * (days ~/ 10631));
    days = days % 10631;
    if (days > 385) {
      jy += (days - 386) ~/ 30615;
      days = (days - 386) % 30615;
    }
    final jm = 1 + (days ~/ 31);
    return [jy, jm];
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

  /// تعداد قسط‌های عقب‌افتادهٔ یک عضو
  static int overdueCount(FundDef f, String payerId, {DateTime? now}) {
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
        kind: 'monthly',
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
              body: '${faPeriodLabel(p)} — تا ${dl.day}/${dl.month} فرصت دارید',
              when: DateTime(dl.year, dl.month, dl.day, 9));
        }
      }
    }
  }

  /// قواعد صندوق: حذف خودکار عضوی که N قسط عقب انداخته (تاریخچه می‌ماند)
  static Future<void> autoRemoveMissed() async {
    for (final f in funds) {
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
      final d =
          '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}';
      buf.writeln(
          'عضو ${p.payerId},${p.payerId},${p.amount},${p.refId},$d,${p.status == 'ok' ? 'موفق' : 'ناموفق'}');
    }
    return buf.toString();
  }
}
