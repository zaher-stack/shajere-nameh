import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../channels.dart';
import '../data.dart';
import '../funds.dart';
import '../payment_gateway.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';

class FundsScreen extends StatefulWidget {
  const FundsScreen({super.key});

  @override
  State<FundsScreen> createState() => _FundsScreenState();
}

class _FundsScreenState extends State<FundsScreen> {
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
            f.status == 'active' &&
            (f.channelIds.any(myChannels.contains) ||
                f.memberIds.contains(me) ||
                Session.isAdmin))
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('💰 صندوق‌های مالی'),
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
            const SizedBox(height: 12),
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
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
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
                      f.kind == 'monthly'
                          ? 'ماهیانه'
                          : f.kind == 'occasion'
                              ? 'مناسبتی'
                              : 'سفارشی',
                      style: const TextStyle(fontSize: 9.5)),
                ),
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
                child: Text(
                    'مبلغ: ${f.minAmount > 0 ? 'از ${f.minAmount}' : ''} ${f.maxAmount > 0 ? 'تا ${f.maxAmount}' : ''} تومان',
                    style:
                        const TextStyle(fontSize: 10, color: Brand.textMuted)),
              ),
            const SizedBox(height: 8),
            if (!eligible)
              const Text('شما واجد شرایط پرداخت در این صندوق نیستید.',
                  style: TextStyle(fontSize: 10.5, color: Brand.textMuted)),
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
                          Text('${r.amount} تومان',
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
                    ? 'بین $minA و $maxA'
                    : minA > 0
                        ? 'حداقل $minA'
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
              'مبلغ: $amount تومان\n\nدر نسخه‌ی نهایی، درگاه واقعی (${Gateway.label}) باز می‌شود.'),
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
