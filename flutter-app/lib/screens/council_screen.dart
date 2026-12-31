import 'dart:io';
import '../i18n.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../channels.dart';
import '../data.dart';
import '../funds.dart';
import '../person_pick.dart';
import '../privacy.dart';
import '../session.dart';
import '../theme.dart';
import '../view_scope.dart';
import '../voting.dart';
import 'channel_admin_screen.dart';

class CouncilScreen extends StatefulWidget {
  const CouncilScreen({super.key});

  @override
  State<CouncilScreen> createState() => _CouncilScreenState();
}

class _CouncilScreenState extends State<CouncilScreen> {
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await ChannelRegistry.ensureFresh();
    await FundRegistry.load();
    await VotingRegistry.load();
    await VotingRegistry.autoCloseDue();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.myId;
    final isAdmin = Session.isAdmin;
    final mine = ChannelRegistry.channels
        .where((c) => c.councilId == me || c.managerId == me || isAdmin)
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('🏛 داشبورد شورا')),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            _banner(),
            const SizedBox(height: 12),
            Row(
              children: [
                      Text(tr('کانال‌های من'),
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const Spacer(),
                if (isAdmin)
                  TextButton.icon(
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                    label:       Text(tr('کانال جدید'), style: TextStyle(fontSize: 11)),
                    onPressed: () async {
                      openView(context, const ChannelAdminScreen());
                      _refresh();
                    },
                  ),
              ],
            ),
            if (mine.isEmpty)
                    Padding(
                padding: EdgeInsets.all(20),
                child: Text(tr('هنوز کانالی به شما سپرده نشده است.'),
                    style: TextStyle(color: Brand.textMuted)),
              ),
            for (final c in mine) _channelCard(c),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _banner() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: Brand.gradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance_rounded,
              color: Colors.white, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                      Text(tr('پنل مدیریت شورا'),
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                    trf('{0} کانال زیرنظر شما · {1} صندوق مالی', [ChannelRegistry.channels.where((c) => c.councilId == Session.myId).length, FundRegistry.funds.where((f) => f.managerId == Session.myId).length]),
                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _channelCard(ChannelDef c) {
    final members = ChannelRegistry.memberIds(c);
    final funds =
        FundRegistry.funds.where((f) => f.channelIds.contains(c.id)).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: Brand.teal.withOpacity(0.13),
                      borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.campaign_rounded,
                      color: Brand.teal, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(c.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                ),
                Text(trf('{0} عضو', [members.length]),
                    style:
                        const TextStyle(fontSize: 10.5, color: Brand.textMuted)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _miniBtn(Icons.people_rounded, tr('اعضا'), () {
                  openView(context, _MembersScreen(channel: c));
                }),
                const SizedBox(width: 6),
                _miniBtn(Icons.account_balance_wallet_rounded,
                    trf('صندوق‌ها ({0})', [funds.length]), () {
                  openView(context, _FundsScreen(channel: c));
                }),
                const SizedBox(width: 6),
                _miniBtn(Icons.how_to_vote_rounded, tr('رأی‌گیری'), () {
                  openView(context, _VotingScreen(channel: c));
                }),
                const Spacer(),
                if (Session.isAdmin)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_rounded,
                        size: 17, color: Brand.textMuted),
                    onPressed: () async {
                      openView(context,
                          ChannelAdminScreen(existing: c));
                      _refresh();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniBtn(IconData ic, String t, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: const Color(0xFFF0EDE7),
            borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Icon(ic, size: 13, color: Brand.navy),
            const SizedBox(width: 4),
            Text(t, style: const TextStyle(fontSize: 10.5, color: Brand.navy)),
          ],
        ),
      ),
    );
  }
}

// ---------------- Members ----------------
class _MembersScreen extends StatefulWidget {
  final ChannelDef channel;
  const _MembersScreen({required this.channel});

  @override
  State<_MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<_MembersScreen> {
  bool selectMode = false;
  final Set<String> selected = {};

  Future<void> _remove(Iterable<String> ids) async {
    final c = widget.channel;
    setState(() {
      for (final id in ids) {
        c.excluded.add(id);
        c.included.remove(id);
        c.joined.remove(id);
        c.excludedSubtrees.add(id);
      }
      selected.clear();
    });
    await ChannelRegistry.save(c);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final data = AppData.instance;
    final members = ChannelRegistry.memberIds(c).toList()
      ..sort((a, b) => (data.byId(a)?.displayName ?? a)
          .compareTo(data.byId(b)?.displayName ?? b));
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('اعضای {0}', [c.name])),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              selectMode = !selectMode;
              selected.clear();
            }),
            child: Text(selectMode ? tr('لغو انتخاب') : tr('انتخاب'),
                style: const TextStyle(fontSize: 11)),
          ),
          IconButton(
            icon: const Icon(Icons.person_add_rounded),
            onPressed: () async {
              final id = await showPersonPicker(context, title: tr('افزودن عضو'));
              if (id != null) {
                setState(() {
                  c.included.add(id);
                  c.excluded.remove(id);
                });
                await ChannelRegistry.save(c);
              }
            },
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: members.length,
        itemBuilder: (ctx, i) {
          final id = members[i];
          final p = data.byId(id);
          final role = id == c.councilId
              ? tr('شورا')
              : id == c.managerId
                  ? tr('مدیر')
                  : tr('عضو');
          final isSel = selected.contains(id);
          return Card(
            margin: const EdgeInsets.only(bottom: 6),
            color: isSel ? const Color(0xFFEAF4F2) : null,
            child: ListTile(
              dense: true,
              leading: selectMode
                  ? Checkbox(
                      value: isSel,
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          selected.add(id);
                        } else {
                          selected.remove(id);
                        }
                      }),
                    )
                  : CircleAvatar(
                      backgroundColor: Brand.teal.withOpacity(0.13),
                      child: Text(p?.displayName.characters.first ?? '؟',
                          style: const TextStyle(color: Brand.navy)),
                    ),
              title: Text(
                  displayNameFor(
                      p ??
                          Person(
                              id: id,
                              name: id,
                              given: '',
                              surnameNow: '',
                              surnameAtBirth: '',
                              nickname: '',
                              gender: '',
                              deceased: false,
                              fatherId: '',
                              motherId: '',
                              partnerId: '',
                              partnerName: '',
                              birthYear: '',
                              birthPlace: '',
                              bio: '',
                              mobile: '',
                              address: '',
                              profession: ''),
                      myId: Session.myId,
                      isAdmin: Session.isAdmin),
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.bold)),
              subtitle: Text(role, style: const TextStyle(fontSize: 10)),
              trailing: selectMode
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.remove_circle_outline_rounded,
                          size: 18, color: Brand.coral),
                      onPressed: () => _remove([id]),
                    ),
              onTap: selectMode
                  ? () => setState(() {
                        if (isSel) {
                          selected.remove(id);
                        } else {
                          selected.add(id);
                        }
                      })
                  : null,
            ),
          );
        },
      ),
      bottomNavigationBar: selectMode && selected.isNotEmpty
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.coral,
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  icon: const Icon(Icons.delete_rounded),
                  label: Text(trf('حذف {0} نفر از کانال', [selected.length])),
                  onPressed: () => _remove([...selected]),
                ),
              ),
            )
          : null,
    );
  }
}

// ---------------- Funds ----------------
class _FundsScreen extends StatefulWidget {
  final ChannelDef channel;
  const _FundsScreen({required this.channel});

  @override
  State<_FundsScreen> createState() => _FundsScreenState();
}

class _FundsScreenState extends State<_FundsScreen> {
  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final funds = FundRegistry.funds
        .where((f) => f.channelIds.contains(c.id) || f.alwaysOpen)
        .toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('صندوق‌های {0}', [c.name])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 12)),
            icon: const Icon(Icons.add_card_rounded),
            label:       Text(tr('صندوق مالی جدید')),
            onPressed: () async {
              openView(context, FundEditScreen(channel: c));
              setState(() {});
            },
          ),
          const SizedBox(height: 10),
          for (final f in funds) _fundTile(f),
          if (funds.isEmpty)
                  Padding(
              padding: EdgeInsets.all(20),
              child: Text(tr('هنوز صندوقی تعریف نشده است.'),
                  style: TextStyle(color: Brand.textMuted)),
            ),
        ],
      ),
    );
  }

  Widget _fundTile(FundDef f) {
    final pays = FundRegistry.paysFor(f.id);
    final total = pays.fold<int>(0, (a, b) => a + b.amount);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        shape: const Border(),
        title: Text(f.title,
            style:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
        subtitle: Text(
            trf('مبلغ پیشنهادی: {0} · {1} پرداخت · {2} تومان', [f.amount == 0 ? tr('آزاد') : trf('{0} تومان', [f.amount]), pays.length, total]),
            style: const TextStyle(fontSize: 10.5)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    _miniA(Icons.request_page_rounded, tr('درخواست پرداخت'), () {
                      openView(context, _ReqEditScreen(fund: f));
                    }),
                    const SizedBox(width: 6),
                    _miniA(Icons.receipt_long_rounded, tr('پرداخت‌ها'), () {
                      openView(context, _PaymentsScreen(fund: f));
                    }),
                    const SizedBox(width: 6),
                    _miniA(Icons.file_download_done_rounded, tr('خروجی CSV'), () {
                      Share.share(FundRegistry.exportCsv(f.id));
                    }),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _miniA(Icons.people_rounded, tr('اعضا و معوقات'), () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => FundMembersScreen(fund: f)));
                      if (mounted) setState(() {});
                    }),
                    const SizedBox(width: 6),
                    _miniA(Icons.grid_on_rounded, tr('گزارش ماهانه'), () {
                      openView(context, FundReportScreen(fund: f));
                    }),
                    const SizedBox(width: 6),
                    _miniA(Icons.settings_rounded, tr('ویرایش شرایط'), () {
                      openView(context,
                          FundEditScreen(channel: widget.channel, existing: f));
                    }),
                  ],
                ),
                if (!f.alwaysOpen && f.status == 'active') ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _miniA(Icons.notification_important_rounded,
                          tr('تلنگر به بدهکاران'), () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title:       Text(tr('تلنگر پرداخت')),
                            content: Text(
                                trf('به همهٔ اعضای بدهکار «{0}» اعلان ارسال شود؟', [f.title])),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child:       Text(tr('انصراف'))),
                              ElevatedButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child:       Text(tr('ارسال تلنگر'))),
                            ],
                          ),
                        );
                        if (ok == true) {
                          final sent = await FundRegistry.nudge(f);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(sent
                                    ? tr('تلنگر ارسال شد — برای بدهکاران اعلان می‌رود')
                                    : tr('ارسال تلنگر نشد'))));
                          }
                        }
                      }),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                for (final r in FundRegistry.reqsFor(f).take(3))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.payments_rounded,
                        size: 16, color: Brand.teal),
                    title: Text(r.title,
                        style: const TextStyle(fontSize: 11.5)),
                    subtitle: Text(trf('{0} تومان', [r.amount]),
                        style: const TextStyle(fontSize: 10)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniA(IconData ic, String t, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
              color: const Color(0xFFF0EDE7),
              borderRadius: BorderRadius.circular(10)),
          child: Column(
            children: [
              Icon(ic, size: 15, color: Brand.navy),
              const SizedBox(height: 2),
              Text(t,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 9, color: Brand.navy)),
            ],
          ),
        ),
      ),
    );
  }
}

class FundEditScreen extends StatefulWidget {
  final ChannelDef? channel; // خالی = ویرایش مستقل برای مدیر صندوق
  final FundDef? existing;
  const FundEditScreen({this.channel, this.existing});

  @override
  State<FundEditScreen> createState() => FundEditScreenState();
}

class FundEditScreenState extends State<FundEditScreen> {
  late FundDef fund;
  final titleCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final amountCtrl = TextEditingController();
  final minCtrl = TextEditingController();
  final maxCtrl = TextEditingController();
  final linkCtrl = TextEditingController();
  final cardCtrl = TextEditingController();
  int deadlineDays = 30;

  /// ماه‌های پیشنهادی برای تیک شورا: ۶ ماه گذشته تا ۳ ماه آینده
  List<String> get _monthOptions {
    final n = DateTime.now();
    final out = <String>[];
    for (var i = -6; i <= 3; i++) {
      var yy = n.year;
      var mm = n.month + i;
      while (mm > 12) {
        mm -= 12;
        yy++;
      }
      while (mm < 1) {
        mm += 12;
        yy--;
      }
      out.add('$yy-${'$mm'.padLeft(2, '0')}');
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    fund = widget.existing ??
        FundDef(
            id: newId('fd'),
            title: '',
            channelIds:
                widget.channel == null ? <String>[] : [widget.channel!.id],
            managerId: Session.myId);
    titleCtrl.text = fund.title;
    descCtrl.text = fund.desc;
    amountCtrl.text = fund.amount == 0 ? '' : '${fund.amount}';
    minCtrl.text = fund.minAmount == 0 ? '' : '${fund.minAmount}';
    maxCtrl.text = fund.maxAmount == 0 ? '' : '${fund.maxAmount}';
    linkCtrl.text = fund.gatewayLink;
    cardCtrl.text = fund.cardNumber;
    deadlineDays = fund.payWindowDays > 0 ? fund.payWindowDays : 30;
  }

  @override
  void dispose() {
    titleCtrl.dispose();
    descCtrl.dispose();
    amountCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
    linkCtrl.dispose();
    cardCtrl.dispose();
    super.dispose();
  }

  Widget _kindChip(String label, String value) {
    final sel = fund.kind == value;
    return GestureDetector(
      onTap: () => setState(() => fund.kind = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
            color: sel ? Brand.teal : const Color(0xFFF0EDE7),
            borderRadius: BorderRadius.circular(16)),
        child: Text(label,
            style: TextStyle(
                fontSize: 11,
                color: sel ? Colors.white : Colors.black87,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      ),
    );
  }

  String _nameOf(String id) {
    final p = AppData.instance.byId(id);
    return p == null ? id : p.name;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('صندوق مالی')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.status != 'closed',
            title:       Text(tr('صندوق فعال است (در لیست اعضا دیده شود)'),
                style: TextStyle(fontSize: 12)),
            subtitle: fund.status == 'closed'
                ?       Text(tr('غیرفعال — فقط مدیران می‌بینند'),
                    style: TextStyle(fontSize: 10))
                : null,
            onChanged: (v) =>
                setState(() => fund.status = v ? 'active' : 'closed'),
          ),
          TextField(
              controller: titleCtrl,
              decoration:       InputDecoration(labelText: tr('عنوان صندوق'))),
          const SizedBox(height: 10),
          TextField(
              controller: descCtrl,
              maxLines: 2,
              decoration:       InputDecoration(labelText: tr('توضیحات'))),
          const SizedBox(height: 10),
          const SizedBox(height: 10),
                Text(tr('نوع صندوق:'), style: TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              _kindChip(tr('ماهیانه'), 'monthly'),
              _kindChip(tr('مناسبتی'), 'occasion'),
              _kindChip(tr('سفارشی'), 'custom'),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration:       InputDecoration(
                  labelText: tr('مبلغ پیشنهادی (تومان) — خالی = دلخواه'))),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                    controller: minCtrl,
                    keyboardType: TextInputType.number,
                    decoration:       InputDecoration(labelText: tr('کف مبلغ (تومان)'))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                    controller: maxCtrl,
                    keyboardType: TextInputType.number,
                    decoration:       InputDecoration(labelText: tr('سقف مبلغ (تومان)'))),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
                    Text(tr('مهلت پرداخت هر قسط:'),
                  style: TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              DropdownButton<int>(
                value: const [3, 5, 7, 10, 15, 30, 90].contains(deadlineDays)
                    ? deadlineDays
                    : 10,
                items:       [
                  DropdownMenuItem(value: 3, child: Text(tr('۳ روز'))),
                  DropdownMenuItem(value: 5, child: Text(tr('۵ روز'))),
                  DropdownMenuItem(value: 7, child: Text(tr('۷ روز'))),
                  DropdownMenuItem(value: 10, child: Text(tr('۱۰ روز'))),
                  DropdownMenuItem(value: 15, child: Text(tr('۱۵ روز'))),
                  DropdownMenuItem(value: 30, child: Text(tr('۳۰ روز'))),
                  DropdownMenuItem(value: 90, child: Text(tr('۹۰ روز'))),
                ],
                onChanged: (v) => setState(() => deadlineDays = v ?? 10),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
                    Text(tr('روز شروع دورهٔ ماه:'),
                  style: TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              DropdownButton<int>(
                value: fund.monthStartDay.clamp(1, 28),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('۱')),
                  DropdownMenuItem(value: 5, child: Text('۵')),
                  DropdownMenuItem(value: 10, child: Text('۱۰')),
                  DropdownMenuItem(value: 15, child: Text('۱۵')),
                  DropdownMenuItem(value: 20, child: Text('۲۰')),
                  DropdownMenuItem(value: 25, child: Text('۲۵')),
                ],
                onChanged: (v) => setState(() => fund.monthStartDay = v ?? 1),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.gatewayOn,
            title:       Text(tr('پرداخت اینترنتی (درگاه) فعال'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.gatewayOn = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.cardOn,
            title:       Text(tr('پرداخت کارت به کارت فعال'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.cardOn = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.allowLate,
            title:       Text(tr('پرداخت خارج از مهلت مجاز باشد (اجازهٔ شورا)'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.allowLate = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.alwaysOpen,
            title:       Text(tr('صندوق اختیاری (همیشه‌باز — بدون قسط و مهلت)'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.alwaysOpen = v),
          ),
          if (fund.kind == 'occasion')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: fund.mandatory,
              title:       Text(
                  tr('پرداخت اجباری (تعهد اعضا) — خاموش = اختیاریِ یک‌بارمصرف'),
                  style: TextStyle(fontSize: 12)),
              onChanged: (v) => setState(() => fund.mandatory = v),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: fund.urgent,
            title:       Text(tr('فوری (اضطراری/تعزیه) — اعلان آنی برای همه'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.urgent = v),
          ),
          Row(
            children: [
                    Text(tr('حذف خودکار بعد از:'),
                  style: TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              DropdownButton<int>(
                value: const [0, 1, 2, 3, 6].contains(fund.missLimit)
                    ? fund.missLimit
                    : 0,
                items:       [
                  DropdownMenuItem(value: 0, child: Text(tr('بدون حذف'))),
                  DropdownMenuItem(value: 1, child: Text(tr('۱ قسط'))),
                  DropdownMenuItem(value: 2, child: Text(tr('۲ قسط'))),
                  DropdownMenuItem(value: 3, child: Text(tr('۳ قسط'))),
                  DropdownMenuItem(value: 6, child: Text(tr('۶ قسط'))),
                ],
                onChanged: (v) => setState(() => fund.missLimit = v ?? 0),
              ),
                    Text(tr('عقب‌افتاده'), style: TextStyle(fontSize: 12)),
            ],
          ),
          const SizedBox(height: 8),
                Text(tr('ماه‌های فعال (خالی = هر ماه):'),
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _monthOptions)
                FilterChip(
                  label: Text(FundRegistry.faPeriodLabel(p),
                      style: const TextStyle(fontSize: 11)),
                  selected: fund.activeMonths.contains(p),
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      fund.activeMonths.add(p);
                    } else {
                      fund.activeMonths.remove(p);
                    }
                    fund.activeMonths.sort();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
              controller: linkCtrl,
              decoration:       InputDecoration(
                  labelText: tr('لینک درگاه پرداخت اختصاصی (اختیاری)'))),
          const SizedBox(height: 10),
          TextField(
              controller: cardCtrl,
              decoration:       InputDecoration(
                  labelText: tr('شماره کارت به کارت شورا'))),
          const SizedBox(height: 14),
          SwitchListTile(
            value: fund.allMembers,
            title:       Text(tr('همه‌ی اعضای کانال واجد شرایط پرداخت‌اند'),
                style: TextStyle(fontSize: 12)),
            onChanged: (v) => setState(() => fund.allMembers = v),
          ),
          if (!fund.allMembers)
            OutlinedButton.icon(
              icon: const Icon(Icons.playlist_add_check_rounded),
              label: Text(
                  trf('اعضای واجد شرایط ({0} نفر)', [fund.memberIds.length])),
              onPressed: () async {
                final id = await showPersonPicker(context,
                    title: tr('افزودن فرد واجد شرایط'));
                if (id != null) setState(() => fund.memberIds.add(id));
              },
            ),
          const SizedBox(height: 12),
                Text(
              tr('مدیران صندوق — امکانات کنترل این صندوق در پنل آن‌ها فعال می‌شود:'),
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          if (fund.managerId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(trf('• {0} (سازنده)', [_nameOf(fund.managerId)]),
                  style: const TextStyle(fontSize: 11.5)),
            ),
          for (final mid in fund.managerIds)
            Row(
              children: [
                Expanded(
                    child: Text('• ${_nameOf(mid)}',
                        style: const TextStyle(fontSize: 11.5))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () =>
                      setState(() => fund.managerIds.remove(mid)),
                ),
              ],
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt_rounded, size: 18),
            label:
                      Text(tr('افزودن مدیر صندوق'), style: TextStyle(fontSize: 12)),
            onPressed: () async {
              final id =
                  await showPersonPicker(context, title: tr('افزودن مدیر صندوق'));
              if (id != null && !fund.managerIds.contains(id)) {
                setState(() => fund.managerIds.add(id));
              }
            },
          ),
          if (fund.status == 'active' && !fund.alwaysOpen) ...[
            const SizedBox(height: 12),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFB45309),
                  padding: const EdgeInsets.symmetric(vertical: 11)),
              icon: const Icon(Icons.notification_important_rounded, size: 16),
              label:
                        Text(tr('تلنگر به بدهکاران'), style: TextStyle(fontSize: 12)),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title:       Text(tr('تلنگر پرداخت')),
                    content: Text(
                        trf('به همهٔ اعضای بدهکار «{0}» اعلان ارسال شود؟', [fund.title])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child:       Text(tr('انصراف'))),
                      ElevatedButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child:       Text(tr('ارسال تلنگر'))),
                    ],
                  ),
                );
                if (ok == true) {
                  final sent = await FundRegistry.nudge(fund);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(sent
                          ? tr('تلنگر ارسال شد — برای بدهکاران اعلان می‌رود')
                          : tr('ارسال تلنگر نشد'))));
                }
              },
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 13)),
            icon: const Icon(Icons.save_rounded),
            label:       Text(tr('ذخیره‌ی صندوق')),
            onPressed: () async {
              fund.title = titleCtrl.text.trim();
              fund.desc = descCtrl.text.trim();
              fund.amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
              fund.minAmount = int.tryParse(minCtrl.text.trim()) ?? 0;
              fund.maxAmount = int.tryParse(maxCtrl.text.trim()) ?? 0;
              fund.gatewayLink = linkCtrl.text.trim();
              fund.cardNumber = cardCtrl.text.trim();
              fund.payWindowDays = deadlineDays;
              fund.deadlineTs = DateTime.now()
                  .add(Duration(days: deadlineDays))
                  .millisecondsSinceEpoch;
              final ch = widget.channel;
              if (ch != null && !fund.channelIds.contains(ch.id)) {
                fund.channelIds.add(ch.id);
              }
              final ok = await FundRegistry.saveFund(fund);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? tr('صندوق ذخیره شد ✓') : tr('ذخیره نشد'))));
              if (ok) backView(context);
            },
          ),
        ],
      ),
    );
  }
}

class _ReqEditScreen extends StatefulWidget {
  final FundDef fund;
  const _ReqEditScreen({required this.fund});

  @override
  State<_ReqEditScreen> createState() => _ReqEditScreenState();
}

class _ReqEditScreenState extends State<_ReqEditScreen> {
  final titleCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final amountCtrl = TextEditingController();
  final minCtrl = TextEditingController();
  final maxCtrl = TextEditingController();

  @override
  void dispose() {
    titleCtrl.dispose();
    descCtrl.dispose();
    amountCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('درخواست پرداخت جدید')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          TextField(
              controller: titleCtrl,
              decoration:       InputDecoration(labelText: tr('عنوان (مثلاً: هزینه‌ی مراسم)'))),
          const SizedBox(height: 10),
          TextField(
              controller: descCtrl,
              maxLines: 2,
              decoration:       InputDecoration(labelText: tr('توضیحات'))),
          const SizedBox(height: 10),
          TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration:       InputDecoration(labelText: tr('مبلغ (تومان)'))),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 13)),
            icon: const Icon(Icons.send_rounded),
            label:       Text(tr('ثبت درخواست و نمایش به اعضا')),
            onPressed: () async {
              final r = PaymentReq(
                id: newId('rq'),
                fundId: widget.fund.id,
                title: titleCtrl.text.trim(),
                desc: descCtrl.text.trim(),
                amount: int.tryParse(amountCtrl.text.trim()) ?? 0,
                by: Session.myId,
              );
              final ok = await FundRegistry.saveReq(r);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? tr('درخواست ثبت شد ✓') : tr('ثبت نشد'))));
              if (ok) backView(context);
            },
          ),
        ],
      ),
    );
  }
}

class _PaymentsScreen extends StatelessWidget {
  final FundDef fund;
  const _PaymentsScreen({required this.fund});

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final pays = FundRegistry.paysFor(fund.id);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('پرداخت‌های {0}', [fund.title])),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            onPressed: () => Share.share(FundRegistry.exportCsv(fund.id)),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: pays.length,
        itemBuilder: (ctx, i) {
          final p = pays[i];
          final dt = DateTime.fromMillisecondsSinceEpoch(p.ts);
          return Card(
            child: ListTile(
              dense: true,
              leading: Icon(
                  p.status == 'ok'
                      ? Icons.check_circle_rounded
                      : Icons.error_rounded,
                  color: p.status == 'ok' ? Brand.teal : Brand.coral),
              title: Text(
                  displayNameFor(data.byId(p.payerId) ?? Person(
                      id: p.payerId, name: p.payerId, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                      myId: Session.myId, isAdmin: Session.isAdmin),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold)),
              subtitle: Text(
                  trf('{0} تومان · کد {1}\n{2}', [p.amount, p.refId, FundRegistry.faJalaliDate(dt)]),
                  style: const TextStyle(fontSize: 10)),
            ),
          );
        },
      ),
    );
  }
}

// ---------------- Voting ----------------
class _VotingScreen extends StatefulWidget {
  final ChannelDef channel;
  const _VotingScreen({required this.channel});

  @override
  State<_VotingScreen> createState() => _VotingScreenState();
}

class _VotingScreenState extends State<_VotingScreen> {
  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final list = VotingRegistry.forChannel(widget.channel.id);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('رأی‌گیری‌های {0}', [widget.channel.name])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 12)),
            icon: const Icon(Icons.how_to_vote_rounded),
            label:       Text(tr('انتخابات جدید (تعیین شورا)')),
            onPressed: () async {
              openView(
                  context, _ElectionEditScreen(channel: widget.channel));
              setState(() {});
            },
          ),
          const SizedBox(height: 10),
          for (final e in list)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(e.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                              color: e.status == 'open'
                                  ? Brand.teal.withOpacity(0.15)
                                  : const Color(0xFFEFEFEF),
                              borderRadius: BorderRadius.circular(10)),
                          child: Text(e.status == 'open' ? tr('در جریان') : tr('بسته'),
                              style: const TextStyle(fontSize: 9.5)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final c in e.candidateIds)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                  displayNameFor(data.byId(c) ?? Person(
                                      id: c, name: c, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                                      myId: Session.myId,
                                      isAdmin: Session.isAdmin),
                                  style: const TextStyle(fontSize: 11)),
                            ),
                            Text(trf('{0} رأی', [e.tally()[c] ?? 0]),
                                style: const TextStyle(
                                    fontSize: 10, color: Brand.textMuted)),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (e.status == 'open')
                          TextButton(
                            onPressed: () async {
                              await VotingRegistry.close(e);
                              setState(() {});
                              ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                      content: Text(
                                          tr('رأی‌گیری بسته و شورا تعیین شد ✓'))));
                            },
                            child:       Text(tr('بستن و اعلام نتیجه'),
                                style: TextStyle(fontSize: 11)),
                          ),
                        if (e.status == 'closed' && e.winner() != null)
                          Text(
                              trf('شورای منتخب: {0}', [displayNameFor(data.byId(e.winner()!) ?? Person(id: e.winner()!, name: '', given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''), myId: Session.myId, isAdmin: Session.isAdmin)]),
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Brand.teal)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ElectionEditScreen extends StatefulWidget {
  final ChannelDef channel;
  const _ElectionEditScreen({required this.channel});

  @override
  State<_ElectionEditScreen> createState() => _ElectionEditScreenState();
}

class _ElectionEditScreenState extends State<_ElectionEditScreen> {
  final titleCtrl = TextEditingController();
  final List<String> cands = [];
  int deadlineDays = 3;

  @override
  void dispose() {
    titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title:       Text(tr('انتخابات جدید')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          TextField(
              controller: titleCtrl,
              decoration:       InputDecoration(labelText: tr('عنوان انتخابات'))),
          const SizedBox(height: 10),
          Row(
            children: [
                    Text(tr('مهلت رأی‌گیری:'), style: TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              DropdownButton<int>(
                value: deadlineDays,
                items:       [
                  DropdownMenuItem(value: 1, child: Text(tr('۱ روز'))),
                  DropdownMenuItem(value: 3, child: Text(tr('۳ روز'))),
                  DropdownMenuItem(value: 7, child: Text(tr('۷ روز'))),
                ],
                onChanged: (v) => setState(() => deadlineDays = v ?? 3),
              ),
            ],
          ),
          const SizedBox(height: 12),
                Text(tr('کاندیداها:'),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in cands)
                Chip(
                  label: Text(
                      displayNameFor(data.byId(id) ?? Person(
                          id: id, name: id, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''),
                          myId: Session.myId, isAdmin: Session.isAdmin),
                      style: const TextStyle(fontSize: 11)),
                  onDeleted: () => setState(() => cands.remove(id)),
                ),
              ActionChip(
                avatar: const Icon(Icons.person_add_rounded, size: 16),
                label:       Text(tr('افزودن کاندیدا')),
                onPressed: () async {
                  final id = await showPersonPicker(context);
                  if (id != null && !cands.contains(id)) {
                    setState(() => cands.add(id));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: Brand.navy,
                padding: const EdgeInsets.symmetric(vertical: 13)),
            icon: const Icon(Icons.how_to_vote_rounded),
            label:       Text(tr('شروع رأی‌گیری')),
            onPressed: () async {
              if (cands.length < 2) {
                ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
                    content: Text(tr('حداقل دو کاندیدا لازم است'))));
                return;
              }
              final e = Election(
                id: newId('el'),
                channelId: widget.channel.id,
                title: titleCtrl.text.trim().isEmpty
                    ? tr('انتخاب شورا')
                    : titleCtrl.text.trim(),
                candidateIds: cands,
                deadline: DateTime.now()
                    .add(Duration(days: deadlineDays))
                    .millisecondsSinceEpoch,
                createdBy: Session.myId,
              );
              final ok = await VotingRegistry.save(e);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? tr('رأی‌گیری آغاز شد ✓') : tr('ثبت نشد'))));
              if (ok) backView(context);
            },
          ),
        ],
      ),
    );
  }
}

/// اعضا و معوقات صندوق: هر عضو با تعداد قسط عقب‌افتاده، جزئیات با
/// تأیید پرداخت‌های کارتی، افزودن عضو با سه روش (از گذشته / از این به بعد /
/// تیک دستی ماه‌ها) و حذف عضو بدون حذف تاریخچهٔ پرداخت‌ها.
class FundMembersScreen extends StatefulWidget {
  final FundDef fund;
  const FundMembersScreen({required this.fund});

  @override
  State<FundMembersScreen> createState() => FundMembersScreenState();
}

class FundMembersScreenState extends State<FundMembersScreen> {
  FundDef get f => widget.fund;

  String _nameOf(String id) =>
      AppData.instance.byId(id)?.displayName ?? id;

  Future<void> _save() async {
    await FundRegistry.saveFund(f);
    if (mounted) setState(() {});
  }

  Future<void> _addMember() async {
    final id = await showPersonPicker(context, title: tr('افزودن عضو'));
    if (id == null || !mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title:       Text(tr('تعهد پرداخت از چه زمانی؟')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child:       Text(tr('از گذشته — همهٔ ماه‌های فعال')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'now'),
            child:       Text(tr('از این به بعد — ماه‌های گذشته حساب نمی‌شود')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'manual'),
            child:       Text(tr('دستی — خودم ماه‌ها را تیک می‌زنم')),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (!f.memberIds.contains(id)) f.memberIds.add(id);
    if (choice == 'all') {
      f.memberFrom[id] = '';
    } else if (choice == 'now') {
      f.memberFrom[id] = FundRegistry.periodOf(DateTime.now());
    } else {
      final ticks = <String>[];
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final sel = <String>{};
          return AlertDialog(
            title:       Text(tr('ماه‌هایی که قسط دارد')),
            content: SizedBox(
              width: 320,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in FundRegistry.activePeriods(f).reversed)
                    StatefulBuilder(
                      builder: (c2, setS2) => CheckboxListTile(
                        dense: true,
                        title: Text(FundRegistry.faPeriodLabel(p),
                            style: const TextStyle(fontSize: 13)),
                        value: sel.contains(p),
                        onChanged: (v) => setS2(
                            () => v == true ? sel.add(p) : sel.remove(p)),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child:       Text(tr('انصراف'))),
              ElevatedButton(
                  onPressed: () {
                    ticks.addAll(sel);
                    Navigator.pop(ctx, true);
                  },
                  child:       Text(tr('تأیید'))),
            ],
          );
        },
      );
      if (ok != true) return;
      f.memberFrom[id] = 'manual:${ticks.join(',')}';
    }
    await _save();
  }

  Future<void> _removeMember(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('حذف عضو؟')),
        content:       Text(
            tr('عضو از لیست فعال خارج می‌شود، اما تاریخچهٔ پرداخت‌های او باقی می‌ماند.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child:       Text(tr('انصراف'))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child:       Text(tr('حذف'))),
        ],
      ),
    );
    if (ok != true) return;
    f.memberIds.remove(id);
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final tracked = f.memberIds;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('اعضا و معوقات — {0}', [f.title])),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addMember,
        icon: const Icon(Icons.person_add_rounded),
        label:       Text(tr('افزودن عضو')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (f.allMembers && tracked.isEmpty)
                  Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                  tr('همهٔ اعضای کانال واجد شرایط‌اند. برای گزارش قسطی، اعضا را اضافه کنید.'),
                  style: TextStyle(fontSize: 12, height: 1.8)),
            ),
          for (final id in tracked) _memberTile(id),
          const SizedBox(height: 60),
        ],
      ),
    );
  }

  Widget _memberTile(String id) {
    final overdue = FundRegistry.overdueCount(f, id);
    final pend = FundRegistry.obligatedPeriods(f, id)
        .where((p) => FundRegistry.pendingFor(f.id, p, id) != null)
        .length;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFEAF4F2),
          child: Text(_nameOf(id).characters.first,
              style: const TextStyle(color: Brand.teal, fontSize: 13)),
        ),
        title: Text(_nameOf(id),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)),
        subtitle: Text(
          [
            if (overdue > 0) trf('{0} قسط عقب افتاده', [overdue]),
            if (pend > 0) trf('{0} پرداخت در انتظار تأیید', [pend]),
            if (overdue == 0 && pend == 0) tr('وضعیت مرتب'),
          ].join(' · '),
          style: TextStyle(
              fontSize: 11,
              color: overdue > 0 ? const Color(0xFFC0392B) : Brand.textMuted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (overdue > 0 || pend > 0)
              const Icon(Icons.chevron_left_rounded, color: Brand.textMuted),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, size: 19),
              tooltip: tr('حذف عضو (تاریخچه می‌ماند)'),
              onPressed: () => _removeMember(id),
            ),
          ],
        ),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => _MemberDrillScreen(fund: f, memberId: id)));
          if (mounted) setState(() {});
        },
      ),
    );
  }
}

/// جزئیات قسط‌های یک عضو + تأیید پرداخت‌های کارتی
class _MemberDrillScreen extends StatefulWidget {
  final FundDef fund;
  final String memberId;
  const _MemberDrillScreen({required this.fund, required this.memberId});

  @override
  State<_MemberDrillScreen> createState() => _MemberDrillScreenState();
}

class _MemberDrillScreenState extends State<_MemberDrillScreen> {
  FundDef get f => widget.fund;
  String get p => widget.memberId;

  String _nameOf(String id) =>
      AppData.instance.byId(id)?.displayName ?? id;

  @override
  Widget build(BuildContext context) {
    final periods = FundRegistry.obligatedPeriods(f, p).reversed.toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('اقساط {0}', [_nameOf(p)])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final period in periods) _row(period),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _row(String period) {
    final paid = FundRegistry.isPaid(f.id, period, p);
    final pend = FundRegistry.pendingFor(f.id, period, p);
    final overdue = !paid &&
        pend == null &&
        DateTime.now().isAfter(FundRegistry.payDeadline(f, period));
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        leading: Icon(
          paid
              ? Icons.check_circle_rounded
              : pend != null
                  ? Icons.hourglass_top_rounded
                  : overdue
                      ? Icons.error_outline_rounded
                      : Icons.radio_button_unchecked_rounded,
          size: 18,
          color: paid
              ? Brand.teal
              : pend != null
                  ? const Color(0xFFE67E22)
                  : overdue
                      ? const Color(0xFFC0392B)
                      : Brand.textMuted,
        ),
        title: Text(FundRegistry.faPeriodLabel(period),
            style: const TextStyle(fontSize: 13)),
        subtitle: Text(
          paid
              ? tr('پرداخت شده')
              : pend != null
                  ? trf('گزارش کارت‌به‌کارت — {0} تومان', [pend.amount])
                  : overdue
                      ? tr('عقب افتاده')
                      : tr('پرداخت‌نشده'),
          style: const TextStyle(fontSize: 11),
        ),
        trailing: pend != null
            ? ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Brand.teal, padding:
                        const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6)),
                onPressed: () async {
                  await FundRegistry.confirmPending(pend.id);
                  if (mounted) setState(() {});
                },
                child:       Text(tr('تأیید'), style: TextStyle(fontSize: 11)),
              )
            : null,
      ),
    );
  }
}

/// گزارش ماهانه: جدول اعضا × وضعیت قسط، خروجی تصویری (PNG) و CSV
class FundReportScreen extends StatefulWidget {
  final FundDef fund;
  const FundReportScreen({required this.fund});

  @override
  State<FundReportScreen> createState() => FundReportScreenState();
}

class FundReportScreenState extends State<FundReportScreen> {
  final GlobalKey _tblKey = GlobalKey();
  late String period;
  FundDef get f => widget.fund;

  @override
  void initState() {
    super.initState();
    final ps = FundRegistry.activePeriods(f);
    period = ps.isNotEmpty ? ps.first : FundRegistry.periodOf(DateTime.now());
  }

  String _nameOf(String id) =>
      AppData.instance.byId(id)?.displayName ?? id;

  String _statusOf(String id) {
    if (FundRegistry.isPaid(f.id, period, id)) return 'paid';
    if (FundRegistry.pendingFor(f.id, period, id) != null) return 'pending';
    if (FundRegistry.obligatedPeriods(f, id).contains(period)) return 'unpaid';
    return 'none';
  }

  Future<void> _sharePng() async {
    await WidgetsBinding.instance.endOfFrame;
    final object = _tblKey.currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary || object.size.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(      SnackBar(
          content: Text(tr('جدول برای خروجی آماده نیست'))));
      return;
    }
    final image = await object.toImage(pixelRatio: 1.6);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File(
        '${dir.path}/report-${f.id}-$period.png');
    await file.writeAsBytes(bytes.buffer.asUint8List());
    await Share.shareXFiles([XFile(file.path)],
        text: trf('گزارش {0} — {1}', [f.title, FundRegistry.faPeriodLabel(period)]));
  }

  void _shareCsv() {
    final buf = StringBuffer(tr('نام,ماه,وضعیت\n'));
    for (final id in f.memberIds) {
      final st = switch (_statusOf(id)) {
        'paid' => tr('پرداخت شده'),
        'pending' => tr('در انتظار تأیید'),
        'unpaid' => tr('پرداخت نشده'),
        _ => tr('نامتعهد'),
      };
      buf.writeln('${_nameOf(id)},${FundRegistry.faPeriodLabel(period)},$st');
    }
    Share.share(buf.toString());
  }

  @override
  Widget build(BuildContext context) {
    final periods = FundRegistry.activePeriods(f);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('گزارش ماهانه — {0}', [f.title])),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (periods.isNotEmpty)
            DropdownButton<String>(
              value: periods.contains(period) ? period : periods.first,
              isExpanded: true,
              items: [
                for (final p in periods)
                  DropdownMenuItem(
                      value: p,
                      child: Text(FundRegistry.faPeriodLabel(p))),
              ],
              onChanged: (v) => setState(() => period = v ?? period),
            ),
          const SizedBox(height: 10),
          if (f.memberIds.isEmpty)
                  Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                  tr('هنوز عضوی برای گزارش تیک نخورده است؛ از «اعضا و معوقات» اضافه کنید.'),
                  style: TextStyle(fontSize: 12, height: 1.8)),
            ),
          if (f.memberIds.isNotEmpty)
            RepaintBoundary(
              key: _tblKey,
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(trf('گزارش {0}', [f.title]),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                    Text(FundRegistry.faPeriodLabel(period),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 12, color: Brand.textMuted)),
                    const SizedBox(height: 10),
                          Row(
                      children: [
                        Expanded(
                            flex: 3,
                            child: Text(tr('نام عضو'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12))),
                        Expanded(
                            child: Text(tr('وضعیت'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12))),
                      ],
                    ),
                    const Divider(),
                    for (final id in f.memberIds)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                                flex: 3,
                                child: Text(_nameOf(id),
                                    style: const TextStyle(fontSize: 12.5))),
                            Expanded(
                              child: Text(
                                switch (_statusOf(id)) {
                                  'paid' => tr('پرداخت ✓'),
                                  'pending' => tr('در انتظار'),
                                  'unpaid' => tr('پرداخت نشده'),
                                  _ => '—',
                                },
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: switch (_statusOf(id)) {
                                      'paid' => Brand.teal,
                                      'pending' => const Color(0xFFE67E22),
                                      'unpaid' => const Color(0xFFC0392B),
                                      _ => Brand.textMuted,
                                    }),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.navy,
                      padding: const EdgeInsets.symmetric(vertical: 11)),
                  icon: const Icon(Icons.image_rounded, size: 17),
                  label:       Text(tr('ارسال تصویر گزارش'),
                      style: TextStyle(fontSize: 12)),
                  onPressed: _sharePng,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.teal,
                      padding: const EdgeInsets.symmetric(vertical: 11)),
                  icon: const Icon(Icons.table_chart_rounded, size: 17),
                  label:       Text(tr('خروجی CSV'), style: TextStyle(fontSize: 12)),
                  onPressed: _shareCsv,
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}
