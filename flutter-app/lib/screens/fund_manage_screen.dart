import 'package:flutter/material.dart';
import '../i18n.dart';
import '../data.dart';
import '../funds.dart';
import '../theme.dart';
import '../view_scope.dart';
import 'council_screen.dart'
    show FundEditScreen, FundMembersScreen, FundReportScreen;

/// پنل مدیریت صندوق — برای شورا و هر «مدیر صندوق»ی که شورا اضافه کرده.
/// امکانات: فعال/غیرفعال، تلنگر به بدهکاران، ویرایش شرایط (شامل مدیران)،
/// اعضا و معوقات، گزارش ماهانه.
class FundManageScreen extends StatefulWidget {
  final String fundId;
  const FundManageScreen({super.key, required this.fundId});

  @override
  State<FundManageScreen> createState() => _FundManageScreenState();
}

class _FundManageScreenState extends State<FundManageScreen> {
  FundDef? _f;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      await FundRegistry.load();
    } catch (_) {}
    if (!mounted) return;
    FundDef? found;
    for (final x in FundRegistry.funds) {
      if (x.id == widget.fundId) {
        found = x;
        break;
      }
    }
    setState(() {
      _f = found;
      _loading = false;
    });
  }

  Future<void> _toggleStatus(FundDef f) async {
    final next = f.status == 'active' ? 'closed' : 'active';
    final ok = await FundRegistry.saveFund(f..status = next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok
            ? (next == 'active'
                ? tr('صندوق فعال شد ✓')
                : tr('صندوق غیرفعال شد — فقط مدیران می‌بینند'))
            : tr('ذخیره نشد'))));
    await _refresh();
  }

  Future<void> _nudge(FundDef f) async {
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
    if (ok != true) return;
    final sent = await FundRegistry.nudge(f);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(sent
            ? tr('تلنگر ارسال شد — برای بدهکاران اعلان می‌رود')
            : tr('ارسال تلنگر نشد'))));
  }

  String _nameOf(String id) {
    final p = AppData.instance.byId(id);
    return p == null ? id : p.name;
  }

  Widget _menuTile(IconData icon, String title, String subtitle,
      VoidCallback onTap) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: Brand.navy),
        title: Text(title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle,
            style: const TextStyle(fontSize: 10.5, height: 1.6)),
        trailing: const Icon(Icons.chevron_left_rounded),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: Text(trf('مدیریت: {0}', [f?.title ?? tr('صندوق')])),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : f == null
              ?       Center(child: Text(tr('صندوق یافت نشد')))
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: f.status == 'active'
                                ? const Color(0xFFEAF4F2)
                                : const Color(0xFFF0EDE7),
                            borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          children: [
                            Icon(
                              f.status == 'active'
                                  ? Icons.check_circle_rounded
                                  : Icons.pause_circle_rounded,
                              color: f.status == 'active'
                                  ? Brand.teal
                                  : Brand.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      f.status == 'active'
                                          ? tr('صندوق فعال')
                                          : tr('صندوق غیرفعال'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                  Text(
                                      f.alwaysOpen
                                          ? tr('اختیاری — بدون قسط و بدون عقب‌افتادگی')
                                          : f.kind == 'monthly'
                                              ? tr('ماهیانه — قسط عقب‌افتاده فقط برای همین نوع')
                                              : f.kind == 'occasion'
                                                  ? f.mandatory
                                                      ? tr('مناسبتیِ اجباری (یک‌بارمصرف)')
                                                      : tr('مناسبتیِ اختیاری (یک‌بارمصرف)')
                                                  : tr('سفارشی'),
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Brand.textMuted)),
                                ],
                              ),
                            ),
                            Switch(
                              value: f.status == 'active',
                              onChanged: (_) => _toggleStatus(f),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (f.status == 'active' && !f.alwaysOpen)
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFB45309),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11)),
                            icon: const Icon(
                                Icons.notification_important_rounded,
                                size: 16),
                            label:       Text(tr('تلنگر به بدهکاران'),
                                style: TextStyle(fontSize: 12)),
                            onPressed: () => _nudge(f),
                          ),
                        ),
                      const SizedBox(height: 6),
                      _menuTile(
                          Icons.settings_rounded,
                          tr('ویرایش شرایط پرداخت'),
                          tr('عنوان، مبلغ، نوع، مهلت‌ها، اجباری/اختیاری، مدیران صندوق و فعال/غیرفعال'),
                          () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    FundEditScreen(existing: f)));
                        await _refresh();
                      }),
                      _menuTile(
                          Icons.people_rounded,
                          tr('اعضا و معوقات'),
                          tr('لیست اعضای واجد شرایط، وضعیت پرداخت و قسط‌های عقب‌افتاده'),
                          () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => FundMembersScreen(fund: f)));
                        await _refresh();
                      }),
                      _menuTile(
                          Icons.assessment_rounded,
                          tr('گزارش ماهانه'),
                          tr('خروجی تصویری (PNG) و فایل اکسل (CSV) از پرداخت‌ها'),
                          () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => FundReportScreen(fund: f)));
                        await _refresh();
                      }),
                      if (f.managerIds.isNotEmpty || f.managerId.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            trf('مدیران این صندوق: {0}', [[
                              if (f.managerId.isNotEmpty)
                                _nameOf(f.managerId),
                              ...f.managerIds.map(_nameOf),
                            ].join('، ')]),
                            style: const TextStyle(
                                fontSize: 10.5, color: Brand.textMuted),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}
