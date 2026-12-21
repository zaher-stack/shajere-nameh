import 'package:flutter/material.dart';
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
                ? 'صندوق فعال شد ✓'
                : 'صندوق غیرفعال شد — فقط مدیران می‌بینند')
            : 'ذخیره نشد')));
    await _refresh();
  }

  Future<void> _nudge(FundDef f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تلنگر پرداخت'),
        content: Text(
            'به همهٔ اعضای بدهکار «${f.title}» اعلان ارسال شود؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ارسال تلنگر')),
        ],
      ),
    );
    if (ok != true) return;
    final sent = await FundRegistry.nudge(f);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(sent
            ? 'تلنگر ارسال شد — برای بدهکاران اعلان می‌رود'
            : 'ارسال تلنگر نشد')));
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
        title: Text('مدیریت: ${f?.title ?? 'صندوق'}'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : f == null
              ? const Center(child: Text('صندوق یافت نشد'))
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
                                          ? 'صندوق فعال'
                                          : 'صندوق غیرفعال',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                  Text(
                                      f.alwaysOpen
                                          ? 'اختیاری — بدون قسط و بدون عقب‌افتادگی'
                                          : f.kind == 'monthly'
                                              ? 'ماهیانه — قسط عقب‌افتاده فقط برای همین نوع'
                                              : f.kind == 'occasion'
                                                  ? f.mandatory
                                                      ? 'مناسبتیِ اجباری (یک‌بارمصرف)'
                                                      : 'مناسبتیِ اختیاری (یک‌بارمصرف)'
                                                  : 'سفارشی',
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
                            label: const Text('تلنگر به بدهکاران',
                                style: TextStyle(fontSize: 12)),
                            onPressed: () => _nudge(f),
                          ),
                        ),
                      const SizedBox(height: 6),
                      _menuTile(
                          Icons.settings_rounded,
                          'ویرایش شرایط پرداخت',
                          'عنوان، مبلغ، نوع، مهلت‌ها، اجباری/اختیاری، مدیران صندوق و فعال/غیرفعال',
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
                          'اعضا و معوقات',
                          'لیست اعضای واجد شرایط، وضعیت پرداخت و قسط‌های عقب‌افتاده',
                          () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => FundMembersScreen(fund: f)));
                        await _refresh();
                      }),
                      _menuTile(
                          Icons.assessment_rounded,
                          'گزارش ماهانه',
                          'خروجی تصویری (PNG) و فایل اکسل (CSV) از پرداخت‌ها',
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
                            'مدیران این صندوق: ${[
                              if (f.managerId.isNotEmpty)
                                _nameOf(f.managerId),
                              ...f.managerIds.map(_nameOf),
                            ].join('، ')}',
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
