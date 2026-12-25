import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../channels.dart';
import '../data.dart';
import '../funds.dart';
import '../payment_gateway.dart';
import '../privacy.dart';
import '../server_clock.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import 'fund_manage_screen.dart';

/// عدد فارسی با جداکنندهٔ هزارگان: ۲,۰۰۰,۰۰۰
String _faNum(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(_faDigit(s.codeUnitAt(i)));
  }
  return b.toString();
}

String _faDigit(int c) => String.fromCharCode(0x06F0 + (c - 0x30));

/// مبلغ به حروف: «دو میلیون تومان» (تا میلیارد)
String _faWords(int n) {
  if (n <= 0) return 'صفر تومان';
  const ones = ['', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه'];
  const tens = ['', 'ده', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود'];
  const hunds = ['', 'صد', 'دویست', 'سیصد', 'چهارصد', 'پانصد', 'ششصد', 'هفتصد', 'هشتصد', 'نهصد'];
  String three(int x) {
    final h = x ~/ 100, t = (x % 100) ~/ 10, o = x % 10;
    final parts = <String>[
      if (h > 0) hunds[h],
      if (t > 0 && o == 0) tens[t],
      if (t > 0 && o > 0) '${tens[t]} و ${ones[o]}',
      if (t == 0 && o > 0) ones[o],
    ];
    return parts.join(' و ');
  }

  var rest = n;
  final chunks = <String>[];
  const units = [(1000000000, 'میلیارد'), (1000000, 'میلیون'), (1000, 'هزار')];
  for (final (div, name) in units) {
    if (rest >= div) {
      chunks.add('${three(rest ~/ div)} $name');
      rest %= div;
    }
  }
  if (rest > 0) chunks.add(three(rest));
  return '${chunks.join(' و ')} تومان';
}

class FundsScreen extends StatefulWidget {
  const FundsScreen({super.key});

  @override
  State<FundsScreen> createState() => _FundsScreenState();
}

class _FundsScreenState extends State<FundsScreen> {
  String _q = ''; // جستجوی صندوق بر اساس نام یا شماره

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await ChannelRegistry.ensureFresh();
    await FundRegistry.load();
    await Gateway.load();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.myId;
    final myChannels = ChannelRegistry.channels
        .where((c) => ChannelRegistry.isMember(c, me) || Session.isAdmin)
        .map((c) => c.id)
        .toSet();
    final funds = FundRegistry.funds
        .where((f) =>
            // مدیر صندوق همیشه صندوق‌های خودش را می‌بیند (حتی غیرفعال)
            (f.status == 'active' ||
                FundRegistry.isManager(f, me,
                    isAdmin: Session.isAdmin)) &&
            (f.alwaysOpen ||
                f.channelIds.any(myChannels.contains) ||
                f.memberIds.contains(me) ||
                Session.isAdmin ||
                FundRegistry.isManager(f, me, isAdmin: Session.isAdmin)))
        .where((f) {
          final q = _q.trim();
          if (q.isEmpty) return true;
          if (f.title.contains(q)) return true;
          if (f.desc.contains(q)) return true;
          final n = int.tryParse(q);
          if (n != null && f.no == n) return true; // جستجو با شمارهٔ صندوق
          return false;
        })
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('💰 صندوق‌های مالی'),
            if (FundRegistry.hasDueFor(me)) ...[
              const SizedBox(width: 7),
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                    color: Color(0xFFE53935), shape: BoxShape.circle),
              ),
            ],
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: const Color(0xFFEAF4F2),
                  borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet_rounded,
                      color: Brand.teal),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        'درگاه پرداخت فعال: ${Gateway.label} — پرداخت‌های شما بلافاصله برای شورا گزارش می‌شود.',
                        style: const TextStyle(fontSize: 11, height: 1.7)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'جستجوی صندوق با نام یا شماره…',
                hintStyle: const TextStyle(fontSize: 12),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                filled: true,
                fillColor: Colors.white,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (funds.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('فعلاً درخواست پرداختی برای شما ثبت نشده است.',
                    style: TextStyle(color: Brand.textMuted)),
              ),
            for (final f in funds) _fundCard(f),
          ],
        ),
      ),
    );
  }

  Widget _fundCard(FundDef f) {
    final reqs = FundRegistry.reqsFor(f);
    final eligible = FundRegistry.isEligible(f, Session.myId);
    // صندوقِ باز و پرداخت‌نشدهٔ همین کاربر: برجسته‌تر از بقیه نمایش داده شود
    final due = FundRegistry.dueFor(f, Session.myId);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: due ? 3 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: due
            ? const BorderSide(color: Color(0xFFE53935), width: 1.4)
            : BorderSide(color: Colors.grey.shade300, width: 0.6),
      ),
      color: due ? const Color(0xFFFFF6F5) : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (FundRegistry.dueFor(f, Session.myId)) ...[
                  Container(
                    width: 9,
                    height: 9,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: const BoxDecoration(
                        color: Color(0xFFE53935), shape: BoxShape.circle),
                  ),
                ],
                if (f.no > 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    margin: const EdgeInsets.only(left: 5),
                    decoration: BoxDecoration(
                        color: const Color(0xFF1D3557),
                        borderRadius: BorderRadius.circular(8)),
                    child: Text('صندوق ${ServerClock.faDigits(f.no.toString().padLeft(2, '0'))}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
                Expanded(
                  child: Text(f.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                      color: const Color(0xFFEAF4F2),
                      borderRadius: BorderRadius.circular(10)),
                  child: Text(
                      f.alwaysOpen
                          ? 'همیشه باز'
                          : f.kind == 'monthly'
                              ? 'ماهیانه'
                              : f.kind == 'occasion'
                                  ? 'مناسبتی'
                                  : 'سفارشی',
                      style: const TextStyle(fontSize: 9.5)),
                ),
                if (FundRegistry.isManager(f, Session.myId,
                    isAdmin: Session.isAdmin)) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                        color: const Color(0xFFFFE9D6),
                        borderRadius: BorderRadius.circular(10)),
                    child: const Text('مدیر صندوق',
                        style: TextStyle(
                            fontSize: 9.5, color: Color(0xFFB45309))),
                  ),
                ],
              ],
            ),
            if (f.desc.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(f.desc,
                  style: const TextStyle(fontSize: 11, height: 1.7)),
            ],
            if (f.minAmount > 0 || f.maxAmount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'مبلغ: ${f.minAmount > 0 ? 'از ${_faNum(f.minAmount)}' : ''} ${f.maxAmount > 0 ? 'تا ${_faNum(f.maxAmount)}' : ''} تومان',
                        style: const TextStyle(
                            fontSize: 10, color: Brand.textMuted)),
                    if (f.amount > 0)
                      Text(_faWords(f.amount),
                          style: const TextStyle(
                              fontSize: 9.5, color: Brand.textMuted)),
                  ],
                ),
              ),
            if (FundRegistry.isManager(f, Session.myId,
                isAdmin: Session.isAdmin)) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.navy,
                      padding: const EdgeInsets.symmetric(vertical: 9)),
                  icon: const Icon(Icons.settings_rounded, size: 15),
                  label: const Text('مدیریت صندوق',
                      style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                FundManageScreen(fundId: f.id)));
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (!eligible)
              const Text('شما واجد شرایط پرداخت در این صندوق نیستید.',
                  style: TextStyle(fontSize: 10.5, color: Brand.textMuted)),
            if (eligible &&
                (f.kind == 'monthly' ||
                    f.alwaysOpen ||
                    FundRegistry.obligatedPeriods(f, Session.myId)
                        .isNotEmpty)) ...[
              Builder(builder: (ctx) {
                final overdue = FundRegistry.overdueCount(f, Session.myId);
                return Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Brand.teal,
                            padding:
                                const EdgeInsets.symmetric(vertical: 10)),
                        icon: const Icon(Icons.calendar_month_rounded,
                            size: 16),
                        label: const Text('ماه‌ها و پرداخت اقساط',
                            style: TextStyle(fontSize: 12)),
                        onPressed: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => FundDetailScreen(fund: f)));
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                    if (overdue > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                            color: const Color(0xFFFFE1DC),
                            borderRadius: BorderRadius.circular(10)),
                        child: Text('$overdue قسط عقب افتاده',
                            style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFFC0392B),
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ],
                );
              }),
              const SizedBox(height: 8),
            ],
            for (final r in reqs)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: const Color(0xFFF7F4EF),
                    borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.title,
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold)),
                          Text(
                              r.amount > 0
                                  ? '${_faNum(r.amount)} تومان — ${_faWords(r.amount)}'
                                  : 'مبلغ دلخواه',
                              style: const TextStyle(
                                  fontSize: 11, color: Brand.teal)),
                        ],
                      ),
                    ),
                    if (eligible)
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Brand.coral,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8)),
                        onPressed: () => _pay(f, r),
                        child: const Text('پرداخت',
                            style: TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pay(FundDef f, PaymentReq r) async {
    var amount = r.amount > 0 ? r.amount : f.amount;
    final minA = r.minAmount > 0 ? r.minAmount : f.minAmount;
    final maxA = r.maxAmount > 0 ? r.maxAmount : f.maxAmount;
    if (amount == 0 && (minA > 0 || maxA > 0)) {
      final ctrl = TextEditingController(text: '${minA > 0 ? minA : ''}');
      final entered = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('مبلغ پرداخت (تومان)'),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                hintText: minA > 0 && maxA > 0
                    ? 'بین ${_faNum(minA)} و ${_faNum(maxA)}'
                    : minA > 0
                        ? 'حداقل ${_faNum(minA)}'
                        : 'مبلغ دلخواه'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            ElevatedButton(
                onPressed: () => Navigator.pop(
                    ctx, int.tryParse(ctrl.text.trim()) ?? 0),
                child: const Text('تأیید')),
          ],
        ),
      );
      if (entered == null || entered <= 0) return;
      if ((minA > 0 && entered < minA) || (maxA > 0 && entered > maxA)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('مبلغ خارج از بازه‌ی مجاز است')));
        return;
      }
      amount = entered;
    }
    if (amount <= 0) amount = 1000;
    final orderId = newId('ord');
    if (f.gatewayLink.isNotEmpty) {
      final res = await Gateway.requestViaLink(
          link: f.gatewayLink, amountToman: amount, orderId: orderId);
      if (res == null) return;
      await launchUrl(Uri.parse(res['url']!),
          mode: LaunchMode.externalApplication);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('پرداخت انجام شد؟'),
          content:
              const Text('پس از پرداخت در درگاه، «تأیید» را بزنید.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('تأیید')),
          ],
        ),
      );
      if (confirmed == true) {
        await _record(f, r, amount, res['ref']!, true);
      }
      return;
    }
    if (Gateway.config.provider == 'mock') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('درگاه پرداخت آزمایشی'),
          content: Text(
              'مبلغ: ${_faNum(amount)} تومان\n${_faWords(amount)}\n\nدر نسخه‌ی نهایی، درگاه واقعی (${Gateway.label}) باز می‌شود.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('پرداخت موفق')),
          ],
        ),
      );
      if (ok != true) return;
      await _record(f, r, amount, 'MOCK-$orderId', true);
      return;
    }
    final res = await Gateway.request(
        amountToman: amount, orderId: orderId, desc: r.title);
    if (res == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('درگاه پرداخت در دسترس نیست')));
      return;
    }
    final url = Uri.parse(res['url']!);
    await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پرداخت انجام شد؟'),
        content: const Text(
            'اگر پرداخت را در درگاه کامل کردید، «تأیید» را بزنید تا گزارش برای شورا ثبت شود.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأیید')),
        ],
      ),
    );
    if (confirmed != true) return;
    final verified = await Gateway.verify(
        amountToman: amount, ref: res['ref']!, orderId: orderId);
    await _record(f, r, amount, res['ref']!, verified);
  }

  Future<void> _record(
      FundDef f, PaymentReq r, int amount, String ref, bool ok) async {
    final p = PaymentRecord(
      id: newId('pm'),
      reqId: r.id,
      fundId: f.id,
      payerId: Session.myId,
      amount: amount,
      refId: ref,
      ts: DateTime.now().millisecondsSinceEpoch,
      status: ok ? 'ok' : 'failed',
    );
    await FundRegistry.savePayment(p);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? 'پرداخت ثبت شد و گزارش برای شورا ارسال شد ✓'
            : 'پرداخت تأیید نشد؛ در صورت کسر وجه با شورا تماس بگیرید')));
    setState(() {});
  }
}

/// جزئیات صندوق برای عضو: ماه‌های فعال، قسط‌های پرداخت‌شده کم‌رنگ،
/// قسط‌های قابل پرداخت با دکمه، و پرداخت از طریق درگاه یا کارت به کارت.
class FundDetailScreen extends StatefulWidget {
  final FundDef fund;
  const FundDetailScreen({super.key, required this.fund});

  @override
  State<FundDetailScreen> createState() => _FundDetailScreenState();
}

class _FundDetailScreenState extends State<FundDetailScreen> {
  FundDef get f => widget.fund;

  Future<void> _refresh() async {
    await FundRegistry.load();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final periods = FundRegistry.activePeriods(f);
    final obligated =
        FundRegistry.obligatedPeriods(f, Session.myId).toSet();
    final eligible = FundRegistry.isEligible(f, Session.myId) ||
        f.alwaysOpen ||
        Session.isAdmin;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text('💰 ${f.title}'),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (f.desc.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: const Color(0xFFEAF4F2),
                    borderRadius: BorderRadius.circular(14)),
                child: Text(f.desc,
                    style: const TextStyle(fontSize: 12, height: 1.8)),
              ),
            const SizedBox(height: 8),
            Text(
              'درگاه: ${Gateway.label}${f.cardOn && f.cardNumber.isNotEmpty ? ' · کارت به کارت فعال' : ''}',
              style: const TextStyle(fontSize: 11, color: Brand.textMuted),
            ),
            const SizedBox(height: 10),
            if (!eligible)
              const Text('شما واجد شرایط پرداخت در این صندوق نیستید.',
                  style: TextStyle(color: Brand.textMuted)),
            if (f.alwaysOpen) _freePayCard(eligible),
            if (!f.alwaysOpen && periods.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('هنوز ماه فعالی ثبت نشده است.',
                    style: TextStyle(color: Brand.textMuted)),
              ),
            if (!f.alwaysOpen)
              for (final p in periods) _monthTile(p, eligible, obligated),
          ],
        ),
      ),
    );
  }

  /// صندوق اختیاری: بدون قسط و مهلت — پرداخت دلخواه در هر زمان
  Widget _freePayCard(bool eligible) {
    final mine = FundRegistry.payments
        .where((p) =>
            p.fundId == f.id &&
            p.payerId == Session.myId &&
            p.status == 'ok')
        .toList()
      ..sort((a, b) => b.ts.compareTo(a.ts));
    final last = mine.isEmpty ? null : mine.first;
    final total =
        mine.fold<int>(0, (s, p) => s + p.amount);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('پرداخت دلخواه',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
            const SizedBox(height: 4),
            const Text(
              'صندوق اختیاری است: بدون قسط، بدون مهلت و بدون سقف — هر وقت '
              'خواستید هر مبلغی را بپردازید.',
              style: TextStyle(fontSize: 11, height: 1.7),
            ),
            if (last != null) ...[
              const SizedBox(height: 6),
              Text(
                'آخرین پرداخت شما: ${_faNum(last.amount)} تومان'
                '${mine.length > 1 ? ' · ${mine.length} پرداخت مجموع ${_faNum(total)} تومان' : ''}',
                style: const TextStyle(fontSize: 10.5, color: Brand.teal),
              ),
            ],
            const SizedBox(height: 10),
            if (!eligible)
              const Text('شما واجد شرایط پرداخت نیستید.',
                  style: TextStyle(fontSize: 11, color: Brand.textMuted))
            else
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.coral,
                      padding: const EdgeInsets.symmetric(vertical: 10)),
                  icon: const Icon(Icons.favorite_rounded, size: 16),
                  label: const Text('پرداخت دلخواه',
                      style: TextStyle(fontSize: 12)),
                  onPressed: _payFree,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _payFree() async {
    final ctrl = TextEditingController(
        text: f.amount > 0 ? '${f.amount}' : (f.minAmount > 0 ? '${f.minAmount}' : ''));
    final entered = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مبلغ پرداخت (تومان)'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
              hintText: f.minAmount > 0 && f.maxAmount > 0
                  ? 'بین ${_faNum(f.minAmount)} و ${_faNum(f.maxAmount)}'
                  : f.minAmount > 0
                      ? 'حداقل ${_faNum(f.minAmount)}'
                      : 'مبلغ دلخواه'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('انصراف')),
          ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, int.tryParse(ctrl.text.trim()) ?? 0),
              child: const Text('تأیید')),
        ],
      ),
    );
    if (entered == null || entered <= 0) return;
    if ((f.minAmount > 0 && entered < f.minAmount) ||
        (f.maxAmount > 0 && entered > f.maxAmount)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('مبلغ خارج از بازهٔ مجاز است')));
      return;
    }
    if (!mounted) return;
    await _showMethodSheet('', entered);
  }

  Widget _monthTile(
      String period, bool eligible, Set<String> obligated) {
    final label = FundRegistry.faPeriodLabel(period);
    final mine = obligated.contains(period);
    final paid = FundRegistry.isPaid(f.id, period, Session.myId);
    final pend = FundRegistry.pendingFor(f.id, period, Session.myId);
    final payable = mine &&
        eligible &&
        !paid &&
        pend == null &&
        FundRegistry.canPay(f, period);
    final started =
        !DateTime.now().isBefore(FundRegistry.periodStart(f, period));
    final overdue = mine &&
        !paid &&
        pend == null &&
        DateTime.now().isAfter(FundRegistry.payDeadline(f, period));

    return Opacity(
      opacity: paid ? 0.55 : 1.0,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                paid
                    ? Icons.check_circle_rounded
                    : pend != null
                        ? Icons.hourglass_top_rounded
                        : overdue
                            ? Icons.error_outline_rounded
                            : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: paid
                    ? Brand.teal
                    : pend != null
                        ? const Color(0xFFE67E22)
                        : overdue
                            ? const Color(0xFFC0392B)
                            : Brand.navy,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13.5)),
                    Text(
                      !mine
                          ? 'خارج از تعهد شما'
                          : paid
                              ? 'پرداخت شده ✓'
                              : pend != null
                                  ? 'گزارش شده — در انتظار تأیید شورا'
                                  : !started
                                      ? 'هنوز شروع نشده'
                                      : overdue
                                          ? 'مهلت گذشته${f.allowLate ? ' (با اجازهٔ شورا قابل پرداخت)' : ''}'
                                          : 'قسط پرداخت‌نشده',
                      style: TextStyle(
                          fontSize: 11,
                          color: paid
                              ? Brand.teal
                              : overdue
                                  ? const Color(0xFFC0392B)
                                  : Brand.textMuted),
                    ),
                  ],
                ),
              ),
              if (payable)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.coral,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8)),
                  onPressed: () => _payPeriod(period),
                  child: const Text('پرداخت', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _payPeriod(String period) async {
    var amount = f.amount;
    final minA = f.minAmount;
    final maxA = f.maxAmount;
    if (amount == 0 && (minA > 0 || maxA > 0)) {
      final ctrl = TextEditingController(text: '${minA > 0 ? minA : ''}');
      final entered = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('مبلغ قسط (تومان)'),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                hintText: minA > 0 && maxA > 0
                    ? 'بین ${_faNum(minA)} و ${_faNum(maxA)}'
                    : minA > 0
                        ? 'حداقل ${_faNum(minA)}'
                        : 'مبلغ دلخواه'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            ElevatedButton(
                onPressed: () =>
                    Navigator.pop(ctx, int.tryParse(ctrl.text.trim()) ?? 0),
                child: const Text('تأیید')),
          ],
        ),
      );
      if (entered == null || entered <= 0) return;
      if ((minA > 0 && entered < minA) || (maxA > 0 && entered > maxA)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('مبلغ خارج از بازهٔ مجاز است')));
        return;
      }
      amount = entered;
    }
    if (amount <= 0) amount = 1000;
    if (!mounted) return;
    await _showMethodSheet(period, amount);
  }

  Future<void> _showMethodSheet(String period, int amount) async {
    final methods = <Widget>[];
    {
      if (f.gatewayOn) {
        methods.add(ListTile(
          leading: const Icon(Icons.account_balance_rounded, color: Brand.teal),
          title: Text('پرداخت اینترنتی — ${Gateway.label}',
              style: const TextStyle(fontSize: 13.5)),
          subtitle: const Text('موفقیت پرداخت از گزارش درگاه تأیید می‌شود',
              style: TextStyle(fontSize: 11)),
          onTap: () {
            Navigator.pop(context);
            _gatewayPay(period, amount);
          },
        ));
      }
      if (f.cardOn && f.cardNumber.isNotEmpty) {
        methods.add(ListTile(
          leading:
              const Icon(Icons.credit_card_rounded, color: Brand.navy),
          title: const Text('کارت به کارت',
              style: TextStyle(fontSize: 13.5)),
          subtitle: const Text('شماره کارت شورا را می‌گیرید و پرداخت می‌کنید',
              style: TextStyle(fontSize: 11)),
          onTap: () {
            Navigator.pop(context);
            _cardPay(period, amount);
          },
        ));
      }
    }
    if (methods.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('روش پرداختی برای این صندوق فعال نیست')));
      return;
    }
    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'پرداخت ${period.isEmpty ? 'دلخواه' : FundRegistry.faPeriodLabel(period)} — ${_faNum(amount)} تومان',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  Text(_faWords(amount),
                      style: const TextStyle(
                          fontSize: 11, color: Brand.textMuted)),
                ],
              ),
            ),
            ...methods,
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> _gatewayPay(String period, int amount) async {
    final orderId = newId('ord');
    final desc = period.isEmpty
        ? f.title
        : '${f.title} — ${FundRegistry.faPeriodLabel(period)}';
    Map<String, String>? res;
    if (f.gatewayLink.isNotEmpty) {
      res = await Gateway.requestViaLink(
          link: f.gatewayLink, amountToman: amount, orderId: orderId);
    } else if (Gateway.config.provider == 'mock') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('درگاه پرداخت آزمایشی'),
          content: Text(
              'مبلغ: ${_faNum(amount)} تومان\n${_faWords(amount)}\n\nدر نسخهٔ نهایی، درگاه واقعی (${Gateway.label}) باز می‌شود.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('پرداخت موفق')),
          ],
        ),
      );
      if (ok != true) return;
      await _record(period, amount, 'MOCK-$orderId', 'ok');
      return;
    } else {
      res = await Gateway.request(
          amountToman: amount, orderId: orderId, desc: desc);
    }
    if (res == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('درگاه پرداخت در دسترس نیست')));
      }
      return;
    }
    await launchUrl(Uri.parse(res['url']!),
        mode: LaunchMode.externalApplication);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پرداخت انجام شد؟'),
        content: const Text(
            'پس از پرداخت در درگاه، «بررسی موفقیت» را بزنید تا نتیجه از گزارش درگاه تأیید شود.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('بررسی موفقیت')),
        ],
      ),
    );
    if (confirmed != true) return;
    final verified = await Gateway.verify(
        amountToman: amount, ref: res['ref']!, orderId: orderId);
    await _record(period, amount, res['ref']!, verified ? 'ok' : 'failed');
  }

  Future<void> _cardPay(String period, int amount) async {
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پرداخت کارت به کارت'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('مبلغ: ${_faNum(amount)} تومان'),
            Text(_faWords(amount),
                style: const TextStyle(fontSize: 12, color: Brand.textMuted)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: const Color(0xFFF0EDE7),
                  borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  Expanded(
                    child: Text(f.cardNumber,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: f.cardNumber));
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                            content: Text('شماره کارت کپی شد ✓')));
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const Text('پس از واریز، «پرداخت کردم» را بزنید تا برای شورا گزارش شود.',
                style: TextStyle(fontSize: 11, color: Brand.textMuted)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('پرداخت کردم')),
        ],
      ),
    );
    if (done != true) return;
    await _record(period, amount, 'CARD-${newId('c')}', 'pending');
  }

  Future<void> _record(
      String period, int amount, String ref, String status) async {
    final p = PaymentRecord(
      id: newId('pm'),
      reqId: '',
      fundId: f.id,
      payerId: Session.myId,
      amount: amount,
      refId: ref,
      ts: DateTime.now().millisecondsSinceEpoch,
      status: status,
      period: period,
    );
    await FundRegistry.savePayment(p);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(switch (status) {
          'ok' => 'پرداخت ثبت شد و گزارش برای شورا ارسال شد ✓',
          'pending' => 'گزارش پرداخت ثبت شد؛ پس از تأیید شورا پرداخت‌شده حساب می‌شود',
          _ => 'پرداخت تأیید نشد؛ در صورت کسر وجه با شورا تماس بگیرید',
        })));
    setState(() {});
  }
}
