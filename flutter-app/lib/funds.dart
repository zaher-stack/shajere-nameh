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
  })  : channelIds = channelIds ?? [],
        memberIds = memberIds ?? [];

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
      );
}

class PaymentReq {
  String id;
  String fundId;
  String title;
  String desc;
  int amount;
  int dueTs;
  String by;
  int t;

  PaymentReq({
    required this.id,
    required this.fundId,
    required this.title,
    this.desc = '',
    this.kind = 'custom',
    this.amount = 0,
    this.minAmount = 0,
    this.maxAmount = 0,
    this.deadlineTs = 0,
    this.gatewayLink = '',
    this.dueTs = 0,
    this.by = '',
    this.t = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'fund': fundId,
        'title': title,
        'desc': desc,
        'kind': kind,
        'amount': amount,
        'min': minAmount,
        'max': maxAmount,
        'dl': deadlineTs,
        'gwlink': gatewayLink,
        'due': dueTs,
        'by': by,
        't': t,
      };

  static PaymentReq fromJson(Map<String, dynamic> j) => PaymentReq(
        id: '${j['id'] ?? ''}',
        fundId: '${j['fund'] ?? ''}',
        title: '${j['title'] ?? ''}',
        desc: '${j['desc'] ?? ''}',
        kind: '${j['kind'] ?? 'custom'}',
        amount: ((j['amount'] ?? 0) as num).toInt(),
        minAmount: ((j['min'] ?? 0) as num).toInt(),
        maxAmount: ((j['max'] ?? 0) as num).toInt(),
        deadlineTs: ((j['dl'] ?? 0) as num).toInt(),
        gatewayLink: '${j['gwlink'] ?? ''}',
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
  String status; // ok | failed

  PaymentRecord({
    required this.id,
    required this.reqId,
    required this.fundId,
    required this.payerId,
    required this.amount,
    this.refId = '',
    this.ts = 0,
    this.status = 'ok',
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
      );
}

class FundRegistry {
  static List<FundDef> funds = [];
  static List<PaymentReq> reqs = [];
  static List<PaymentRecord> payments = [];

  static Future<void> load() async {
    final f = await ChatService.syncLatest('funds', 'funds_cache', 'id');
    funds =
        f.where((m) => '${m['ty'] ?? ''}' == 'fund').map(FundDef.fromJson).toList();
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
