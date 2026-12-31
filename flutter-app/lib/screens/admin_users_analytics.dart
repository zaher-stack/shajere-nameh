import 'dart:convert';
import '../i18n.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../funds.dart';
import '../presence_service.dart';
import '../profile_photos.dart';
import '../theme.dart';
import '../view_scope.dart';
import 'person_screen.dart';

const _tNum = [FontFeature.tabularFigures()];

TextStyle _numStyle({
  double size = 13,
  FontWeight weight = FontWeight.bold,
  Color color = Brand.navy,
}) =>
    TextStyle(
      fontFamily: 'Vazirmatn',
      fontSize: size,
      fontWeight: weight,
      color: color,
      fontFeatures: _tNum,
    );

/// داشبورد پیشرفته و حرفه‌ای آمار حضور، قیف اختصاصی میرمحمد خان،
/// کاوش پله‌به‌پله شاخه‌ها (مرتب‌شده بر اساس درصد ورود) و امنیت چنددستگاهی با زنجیره دعوت.
class AdminPresenceAnalyticsPanel extends StatefulWidget {
  final PresenceAnalytics analytics;
  final bool refreshing;
  final VoidCallback onRefresh;
  final void Function(String filter) onPickFilter;

  const AdminPresenceAnalyticsPanel({
    super.key,
    required this.analytics,
    required this.refreshing,
    required this.onRefresh,
    required this.onPickFilter,
  });

  @override
  State<AdminPresenceAnalyticsPanel> createState() =>
      _AdminPresenceAnalyticsPanelState();
}

class _AdminPresenceAnalyticsPanelState
    extends State<AdminPresenceAnalyticsPanel> {
  int _rangeDays = 7; // 7 | 14 | 30
  int? _selectedDayIndex;
  bool _expandedCharts = true;
  final List<String> _branchPath = [PresenceService.rootAnchorId];
  // وضعیت پیگیری هشدارهای ورود چنددستگاهی: fingerprint -> 'pending' | 'done' (غایب => 'new')
  Map<String, String> _alertStates = {};
  String _alertFilter = 'open'; // open | new | pending | done

  static const _alertStatesKey = 'admin_multidev_states_v1';

  @override
  void initState() {
    super.initState();
    _loadAlertStates();
  }

  Future<void> _loadAlertStates() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_alertStatesKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _alertStates = decoded.map((k, v) => MapEntry(k, '$v'));
      });
    } catch (_) {}
  }

  Future<void> _setAlertState(String fp, String state) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() => _alertStates[fp] = state);
    await prefs.setString(_alertStatesKey, jsonEncode(_alertStates));
  }

  String _alertFingerprint(MultiDeviceAlert a) {
    final maxTs = a.devices.fold<int>(0, (m, d) => d.t > m ? d.t : m);
    return '${a.uid}|${a.devices.length}|$maxTs';
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.analytics;
    final series = a.lastDays(_rangeDays);
    final selected = (_selectedDayIndex != null &&
            _selectedDayIndex! >= 0 &&
            _selectedDayIndex! < series.length)
        ? series[_selectedDayIndex!]
        : null;

    final todayDelta =
        PresenceAnalytics.percentDelta(a.todayUnique, a.yesterdayUnique);
    final todayOpensDelta =
        PresenceAnalytics.percentDelta(a.todayOpens, a.yesterdayOpens);
    final weekDelta =
        PresenceAnalytics.percentDelta(a.weekUnique, a.prevWeekUnique);
    final weekOpensDelta =
        PresenceAnalytics.percentDelta(a.weekOpens, a.prevWeekOpens);
    final mmkAdoptionPct = a.mmkTotalCount > 0
        ? (a.mmkRegisteredCount / a.mmkTotalCount * 100.0)
        : 0.0;

    final currentAnchorId = _branchPath.last;
    final currentAnchorStats = PresenceService.statsForAnchor(currentAnchorId);
    final childBranches = PresenceService.childBranchStats(currentAnchorId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // کارت قهرمان وضعیت زنده کاربران
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF153243), Color(0xFF1E5F74), Color(0xFF2AABEE)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2AABEE).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                        Expanded(
                    child: Text(
                      tr('آمار زندهٔ کاربران و بازدیدها'),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: widget.onRefresh,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.refreshing)
                            const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          else
                            const Icon(Icons.refresh_rounded,
                                size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                                Text(tr('بروزرسانی'),
                              style:
                                  TextStyle(color: Colors.white, fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _heroMetric(
                    value: toFaDigits(a.registeredCount),
                    label: tr('کل نصب‌کرده‌ها'),
                    sub: trf('شاخه MMK: {0} (\u2066{1}%\u2069)', [toFaDigits(a.mmkRegisteredCount), mmkAdoptionPct.toStringAsFixed(1)]),
                    onTap: () => widget.onPickFilter('registered'),
                  ),
                  _heroMetric(
                    value: toFaDigits(a.onlineUsers.length),
                    label: tr('آنلاین الان'),
                    sub: tr('لحظه‌ای'),
                    dotColor: const Color(0xFF4ADE80),
                    onTap: () => widget.onPickFilter('online'),
                  ),
                  _heroMetric(
                    value: toFaDigits(a.todayUnique),
                    label: tr('بازدید امروز'),
                    sub: trf('{0} ورود', [toFaDigits(a.todayOpens)]),
                    onTap: () => widget.onPickFilter('today'),
                  ),
                  _heroMetric(
                    value: toFaDigits(a.weekUnique),
                    label: tr('۷ روز اخیر'),
                    sub: trf('{0} ورود', [toFaDigits(a.weekOpens)]),
                    onTap: () => widget.onPickFilter('week'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // کارت‌های مقایسه امروز/دیروز و هفته جاری/هفته قبل
        Row(
          children: [
            Expanded(
              child: _compareCard(
                title: tr('امروز در برابر دیروز'),
                primaryValue: trf('{0} نفر', [toFaDigits(a.todayUnique)]),
                prevLabel: trf('دیروز: {0} نفر', [toFaDigits(a.yesterdayUnique)]),
                deltaPct: todayDelta,
                secondary:
                    trf('{0} ورود (\u2066{1}\u2069)', [toFaDigits(a.todayOpens), _signedPct(todayOpensDelta)]),
                accent: const Color(0xFF2AABEE),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _compareCard(
                title: tr('این هفته در برابر هفته قبل'),
                primaryValue: trf('{0} نفر', [toFaDigits(a.weekUnique)]),
                prevLabel: trf('هفته قبل: {0} نفر', [toFaDigits(a.prevWeekUnique)]),
                deltaPct: weekDelta,
                secondary:
                    trf('{0} ورود (\u2066{1}\u2069)', [toFaDigits(a.weekOpens), _signedPct(weekOpensDelta)]),
                accent: const Color(0xFF10B981),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // نوار افراد آنلاین الان (با کلیک پروفایل کامل باز می‌شود)
        if (a.onlineUsers.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border:
                  Border.all(color: const Color(0xFF4ADE80).withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF22C55E),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      trf('کاربران آنلاین هم‌اکنون ({0})', [toFaDigits(a.onlineUsers.length)]),
                      style: _numStyle(size: 12.5),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: a.onlineUsers.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final r = a.onlineUsers[i];
                      final p = AppData.instance.byId(r.uid);
                      final name =
                          r.name.isNotEmpty ? r.name : (p?.displayName ?? r.uid);
                      return ActionChip(
                        avatar: UserAvatar(pid: r.uid, name: name, radius: 11),
                        label: Text(name, style: const TextStyle(fontSize: 11.5)),
                        backgroundColor: const Color(0xFFF0FDF4),
                        side: BorderSide(
                            color: const Color(0xFF22C55E).withValues(alpha: 0.35)),
                        onPressed: () =>
                            openView(context, PersonScreen(personId: r.uid)),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // دکمه باز/بسته‌کردن نمودارها و تحلیل‌ها
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _expandedCharts = !_expandedCharts),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Brand.navy.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.analytics_rounded, size: 18, color: Brand.navy),
                const SizedBox(width: 6),
                      Expanded(
                  child: Text(
                    tr('نمودارها، قیف میرمحمد خان، کاوش شاخه‌ها و امنیت چنددستگاهی'),
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.bold,
                      color: Brand.navy,
                    ),
                  ),
                ),
                Icon(
                  _expandedCharts
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: Brand.navy,
                ),
              ],
            ),
          ),
        ),

        if (_expandedCharts) ...[
          const SizedBox(height: 10),
          // ۱) نمودار مقایسه‌ای روند ۷ / ۱۴ / ۳۰ روز
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                          Expanded(
                      child: Text(
                        tr('روند بازدید و کاربران فعال'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Brand.navy,
                        ),
                      ),
                    ),
                    for (final d in const [7, 14, 30])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: ChoiceChip(
                          label: Text(trf('{0} روز', [toFaDigits(d)]),
                              style: _numStyle(
                                  size: 11, weight: FontWeight.w600)),
                          selected: _rangeDays == d,
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          selectedColor:
                              const Color(0xFF2AABEE).withValues(alpha: 0.2),
                          onSelected: (_) => setState(() {
                            _rangeDays = d;
                            _selectedDayIndex = null;
                          }),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _legendDot(const Color(0xFF2AABEE), tr('کاربران یکتا')),
                    const SizedBox(width: 12),
                    _legendDot(const Color(0xFF93C5FD), tr('کل ورودها')),
                    const Spacer(),
                    if (selected != null)
                      Text(
                        trf('{0}: {1} نفر · {2} ورود', [selected.shortLabel, toFaDigits(selected.uniqueUsers), toFaDigits(selected.totalOpens)]),
                        style: _numStyle(size: 11),
                      )
                    else
                            Text(
                        tr('برای جزئیات روی ستون بزنید'),
                        style: TextStyle(fontSize: 10, color: Brand.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 150,
                  child: LayoutBuilder(builder: (_, box) {
                    return GestureDetector(
                      onTapDown: (det) {
                        if (series.isEmpty) return;
                        final w = box.maxWidth;
                        final rel = (w - det.localPosition.dx) / w;
                        final idx = (rel * series.length)
                            .floor()
                            .clamp(0, series.length - 1);
                        setState(() => _selectedDayIndex = idx);
                      },
                      child: CustomPaint(
                        size: Size(box.maxWidth, 150),
                        painter: _TrendBarChartPainter(
                          points: series,
                          selectedIndex: _selectedDayIndex,
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ۲) نمودار ساعتی فعالیت
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                          Expanded(
                      child: Text(
                        tr('الگوی ساعتی فعالیت (۳۰ روز اخیر)'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Brand.navy,
                        ),
                      ),
                    ),
                    if (a.peakHour >= 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          trf('اوج: ساعت {0}', [toFaDigits(a.peakHour.toString().padLeft(2, '0'))]),
                          style: _numStyle(
                              size: 10.5, color: const Color(0xFF92400E)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 92,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _HourlyChartPainter(
                      buckets: a.hourlyBuckets,
                      peakHour: a.peakHour,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ۳) قیف عضویت اختصاصی فقط برای شاخهٔ میرمحمد خان
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                          Expanded(
                      child: Text(
                        tr('قیف عضویت و فعال‌بودن شاخهٔ میرمحمد خان'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Brand.navy,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child:       Text(
                        tr('فقط خط پدری میرمحمد خان'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _funnelRow(tr('کل اعضای شاخهٔ میرمحمد خان'), a.mmkTotalCount,
                    max(1, a.mmkTotalCount), const Color(0xFF64748B)),
                _funnelRow(tr('ثبت‌نام / وارد برنامه شده'), a.mmkRegisteredCount,
                    max(1, a.mmkTotalCount), const Color(0xFF0284C7)),
                _funnelRow(tr('فعال ۳۰ روز اخیر'), a.mmkMonthUnique,
                    max(1, a.mmkRegisteredCount), const Color(0xFF2AABEE)),
                _funnelRow(tr('فعال ۷ روز اخیر'), a.mmkWeekUnique,
                    max(1, a.mmkRegisteredCount), const Color(0xFF10B981)),
                _funnelRow(tr('بازدید امروز'), a.mmkTodayUnique,
                    max(1, a.mmkRegisteredCount), const Color(0xFFF59E0B)),
                _funnelRow(tr('آنلاین همین الان'), a.mmkOnlineCount,
                    max(1, a.mmkRegisteredCount), const Color(0xFF22C55E)),
                const Divider(height: 18),
                Row(
                  children: [
                    const Icon(Icons.help_outline_rounded,
                        size: 16, color: Brand.textMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        trf('{0} نفر از شاخهٔ میرمحمد خان هنوز وارد برنامه نشده‌اند (نامشخص)', [toFaDigits(a.mmkUnknownCount)]),
                        style: _numStyle(
                            size: 11.2,
                            weight: FontWeight.normal,
                            color: Brand.textMuted),
                      ),
                    ),
                    TextButton(
                      onPressed: () => widget.onPickFilter('unknown'),
                      child:       Text(tr('مشاهده'), style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ۴) کاوش پله‌به‌پله و رتبه‌بندی درصدی شاخه‌ها و زیرشاخه‌ها
          _buildBranchExplorer(currentAnchorStats, childBranches),
          const SizedBox(height: 10),

          // ۵) امنیت: بررسی کاربران چنددستگاهی و زنجیره دعوت
          _buildMultiDeviceCard(a.multiDeviceAlerts),
        ],
      ],
    );
  }

  Widget _buildBranchExplorer(
    BranchAdoptionStat anchor,
    List<BranchAdoptionStat> children,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_tree_rounded,
                  size: 18, color: Color(0xFF0284C7)),
              const SizedBox(width: 6),
                    Expanded(
                child: Text(
                  tr('مقایسه و کاوش پله‌به‌پلهٔ شاخه‌ها (بر اساس درصد ورود)'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Brand.navy,
                  ),
                ),
              ),
              if (_branchPath.length > 1)
                TextButton.icon(
                  onPressed: () => setState(() => _branchPath.removeLast()),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                  label:       Text(tr('پله قبل'), style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // مسیر نان (Breadcrumb)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _branchPath.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.chevron_left_rounded,
                          size: 15, color: Brand.textMuted),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => setState(() {
                      _branchPath.removeRange(i + 1, _branchPath.length);
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: i == _branchPath.length - 1
                            ? const Color(0xFF2AABEE).withValues(alpha: 0.16)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        _branchPath[i] == PresenceService.rootAnchorId
                            ? tr('میرمحمد خان')
                            : (AppData.instance.byId(_branchPath[i])?.displayName ??
                                _branchPath[i]),
                        style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: i == _branchPath.length - 1
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: Brand.navy,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          // خلاصه گره فعلی
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    trf('{0}: {1} از {2} نفر وارد برنامه شده‌اند', [anchor.name, toFaDigits(anchor.enteredCount), toFaDigits(anchor.totalDescendants)]),
                    style: _numStyle(size: 11.5),
                  ),
                ),
                Text(
                  '\u2066${anchor.percent.toStringAsFixed(1)}%\u2069',
                  style: _numStyle(
                      size: 12.5, color: const Color(0xFF0284C7)),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: tr('مشاهده پروفایل کامل'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: const Icon(Icons.person_outline_rounded,
                      size: 18, color: Color(0xFF0284C7)),
                  onPressed: () => openView(
                      context, PersonScreen(personId: anchor.personId)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (children.isEmpty)
                  Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  tr('این شخص زیرمجموعهٔ ثبت‌شده‌ای ندارد.'),
                  style: TextStyle(fontSize: 11.5, color: Brand.textMuted),
                ),
              ),
            )
          else
            for (var i = 0; i < min(children.length, 25); i++)
              _branchRow(i + 1, children[i]),
        ],
      ),
    );
  }

  Widget _branchRow(int rank, BranchAdoptionStat b) {
    final pct = b.percent;
    final barColor = rank == 1 && b.enteredCount > 0
        ? const Color(0xFF16A34A)
        : (pct >= 40
            ? const Color(0xFF2AABEE)
            : (pct > 0 ? const Color(0xFFF59E0B) : const Color(0xFFCBD5E1)));

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (b.directChildrenCount > 0) {
          setState(() => _branchPath.add(b.personId));
        } else {
          openView(context, PersonScreen(personId: b.personId));
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: rank <= 3 && b.enteredCount > 0
                        ? barColor.withValues(alpha: 0.16)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    toFaDigits(rank),
                    style: _numStyle(
                        size: 10.5,
                        color: rank <= 3 && b.enteredCount > 0
                            ? barColor
                            : Brand.textMuted),
                  ),
                ),
                const SizedBox(width: 8),
                UserAvatar(
                  pid: b.personId,
                  name: b.name,
                  radius: 14,
                  onTap: () =>
                      openView(context, PersonScreen(personId: b.personId)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.bold,
                          color: Brand.navy,
                        ),
                      ),
                      Text(
                        trf('{0} از {1} نفر{2}', [toFaDigits(b.enteredCount), toFaDigits(b.totalDescendants), b.onlineCount > 0 ? trf(' · {0} آنلاین', [toFaDigits(b.onlineCount)]) : '']),
                        style: _numStyle(
                            size: 10.5,
                            weight: FontWeight.normal,
                            color: Brand.textMuted),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: barColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '\u2066${pct.toStringAsFixed(1)}%\u2069',
                    style: _numStyle(size: 11, color: barColor),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  b.directChildrenCount > 0
                      ? Icons.chevron_left_rounded
                      : Icons.person_outline_rounded,
                  size: 18,
                  color: Brand.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: b.totalDescendants > 0
                    ? (b.enteredCount / b.totalDescendants).clamp(0.0, 1.0)
                    : 0,
                minHeight: 5,
                backgroundColor: barColor.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMultiDeviceCard(List<MultiDeviceAlert> alerts) {
    String stateOf(MultiDeviceAlert a) =>
        _alertStates[_alertFingerprint(a)] ?? 'new';
    final newCount = alerts.where((a) => stateOf(a) == 'new').length;
    final pendingCount = alerts.where((a) => stateOf(a) == 'pending').length;
    final doneCount = alerts.where((a) => stateOf(a) == 'done').length;
    final sorted = [...alerts]..sort((a, b) {
        int r(String s) => s == 'new' ? 0 : (s == 'pending' ? 1 : 2);
        return r(stateOf(a)).compareTo(r(stateOf(b)));
      });
    final shown = sorted.where((a) {
      final st = stateOf(a);
      if (_alertFilter == 'new') return st == 'new';
      if (_alertFilter == 'pending') return st == 'pending';
      if (_alertFilter == 'done') return st == 'done';
      return st != 'done';
    }).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: newCount > 0
              ? const Color(0xFFEF4444).withValues(alpha: 0.6)
              : (pendingCount > 0
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.5)
                  : Colors.black.withValues(alpha: 0.06)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.devices_other_rounded,
                size: 18,
                color: newCount > 0
                    ? const Color(0xFFDC2626)
                    : (alerts.isNotEmpty
                        ? const Color(0xFFD97706)
                        : const Color(0xFF16A34A)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trf('امنیت: ورود هم‌زمان از چند دستگاه ({0})', [toFaDigits(alerts.length)]),
                  style: _numStyle(size: 13),
                ),
              ),
              if (newCount > 0)
                Container(
                  margin: const EdgeInsets.only(left: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    trf('{0} جدید', [toFaDigits(newCount)]),
                    style: _numStyle(size: 9.8, color: const Color(0xFFB91C1C)),
                  ),
                ),
              if (pendingCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    trf('{0} پیگیری‌نشده', [toFaDigits(pendingCount)]),
                    style: _numStyle(size: 9.8, color: const Color(0xFFB45309)),
                  ),
                ),
            ],
          ),
          if (alerts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final f in [
                  ['open', tr('همه باز'), newCount + pendingCount],
                  ['new', tr('جدید'), newCount],
                  ['pending', tr('پیگیری‌نشده'), pendingCount],
                  ['done', tr('بررسی‌شده'), doneCount],
                ])
                  ChoiceChip(
                    label: Text(
                      '${f[1]} (${toFaDigits(f[2] as int)})',
                      style: _numStyle(size: 10.4, weight: FontWeight.w600),
                    ),
                    selected: _alertFilter == f[0],
                    selectedColor: f[0] == 'new'
                        ? const Color(0xFFFEE2E2)
                        : (f[0] == 'pending'
                            ? const Color(0xFFFEF3C7)
                            : (f[0] == 'done'
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFE0F2FE))),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        setState(() => _alertFilter = f[0] as String),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          if (alerts.isEmpty)
                  Text(
              tr('فعلاً هیچ کاربری با بیش از یک گوشی مجزا ثبت نشده است ✓'),
              style: TextStyle(fontSize: 11.5, color: Color(0xFF15803D)),
            )
          else if (shown.isEmpty)
                  Text(
              tr('موردی در این دسته‌بندی وجود ندارد ✓'),
              style: TextStyle(fontSize: 11.5, color: Color(0xFF15803D)),
            )
          else
            for (final alert in shown)
              Builder(builder: (_) {
                final fp = _alertFingerprint(alert);
                final st = stateOf(alert);
                final isNew = st == 'new';
                final isDone = st == 'done';
                final bg = isDone
                    ? const Color(0xFFF8FAFC)
                    : (isNew
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFFFFBEB));
                final brd = isDone
                    ? const Color(0xFFE2E8F0)
                    : (isNew
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFFCD34D));
                final tagBg = isDone
                    ? const Color(0xFFDCFCE7)
                    : (isNew
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFD97706));
                final tagTxt =
                    isDone ? tr('بررسی‌شده') : (isNew ? tr('جدید') : tr('پیگیری‌نشده'));
                final tagFg = isDone ? const Color(0xFF15803D) : Colors.white;
                return Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: brd, width: isNew ? 1.4 : 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () {
                          if (isNew) _setAlertState(fp, 'pending');
                          openView(context, PersonScreen(personId: alert.uid));
                        },
                        child: Row(
                          children: [
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: tagBg,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                tagTxt,
                                style: TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontSize: 9.8,
                                  fontWeight: FontWeight.bold,
                                  color: tagFg,
                                ),
                              ),
                            ),
                            UserAvatar(
                                pid: alert.uid, name: alert.name, radius: 15),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                alert.name,
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.bold,
                                  color: Brand.navy,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: alert.recentSimultaneous
                                    ? const Color(0xFFFEE2E2)
                                    : const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                trf('{0} دستگاه{1}', [toFaDigits(alert.devices.length), alert.recentSimultaneous ? tr(' هم‌زمان') : '']),
                                style: _numStyle(
                                  size: 10,
                                  color: alert.recentSimultaneous
                                      ? const Color(0xFFB91C1C)
                                      : const Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final d in alert.devices)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '• ${d.device.isEmpty ? 'دستگاه نامشخص' : d.device}  ·  ${d.city.isNotEmpty ? d.city : (d.ip.isNotEmpty ? d.ip : 'IP نامشخص')}  ·  ${FundRegistry.faJalaliDateTime(DateTime.fromMillisecondsSinceEpoch(d.t))}',
                                style: _numStyle(
                                    size: 10.5,
                                    weight: FontWeight.normal,
                                    color: Brand.navy),
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    trf('روش ورود: {0}', [d.em.isNotEmpty ? d.em : tr('ثبت‌شده قبلی')]),
                                    style: const TextStyle(
                                        fontSize: 10, color: Brand.textMuted),
                                  ),
                                  if (d.inv.isNotEmpty && d.inv != 'ADMIN')
                                    InkWell(
                                      onTap: () => openView(context,
                                          PersonScreen(personId: d.inv)),
                                      child: Text(
                                        trf('دعوت‌شده توسط: {0} ↗', [AppData.instance.byId(d.inv)?.displayName ?? d.inv]),
                                        style: const TextStyle(
                                          fontSize: 10.2,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0284C7),
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                    )
                                  else if (d.inv == 'ADMIN')
                                          Text(
                                      tr('دعوت‌شده توسط: مدیر برنامه'),
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF7C3AED)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          if (isNew)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: const Color(0xFFB45309),
                              ),
                              icon:
                                  const Icon(Icons.visibility_rounded, size: 15),
                              label:       Text(tr('دیدم (پیگیری‌نشده)'),
                                  style: TextStyle(
                                      fontSize: 10.6,
                                      fontWeight: FontWeight.bold)),
                              onPressed: () => _setAlertState(fp, 'pending'),
                            ),
                          if (!isDone)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: const Color(0xFF15803D),
                              ),
                              icon: const Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 15),
                              label:       Text(tr('بررسی و تأیید شد'),
                                  style: TextStyle(
                                      fontSize: 10.6,
                                      fontWeight: FontWeight.bold)),
                              onPressed: () => _setAlertState(fp, 'done'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
        ],
      ),
    );
  }

  Widget _heroMetric({
    required String value,
    required String label,
    required String sub,
    Color? dotColor,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (dotColor != null)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                          color: dotColor, shape: BoxShape.circle),
                    ),
                  Text(value,
                      style: _numStyle(size: 19, color: Colors.white)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 10.2),
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _numStyle(
                    size: 9.5,
                    weight: FontWeight.w500,
                    color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compareCard({
    required String title,
    required String primaryValue,
    required String prevLabel,
    required double deltaPct,
    required String secondary,
    required Color accent,
  }) {
    final up = deltaPct >= 0;
    final badgeBg = up ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);
    final badgeFg = up ? const Color(0xFF15803D) : const Color(0xFFB91C1C);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.5, color: Brand.textMuted)),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(primaryValue, style: _numStyle(size: 15)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '\u2066${up ? '▲' : '▼'} ${deltaPct.abs().toStringAsFixed(0)}%\u2069',
                  style: _numStyle(size: 10, color: badgeFg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(prevLabel,
              style: _numStyle(
                  size: 10,
                  weight: FontWeight.normal,
                  color: Brand.textMuted)),
          const SizedBox(height: 2),
          Text(
            secondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _numStyle(size: 10, weight: FontWeight.w600, color: accent),
          ),
        ],
      ),
    );
  }

  String _signedPct(double p) =>
      '${p >= 0 ? '+' : '-'}${p.abs().toStringAsFixed(0)}%';

  Widget _legendDot(Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration:
              BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 4),
        Text(label,
            style: const TextStyle(fontSize: 10.5, color: Brand.textMuted)),
      ],
    );
  }

  Widget _funnelRow(String label, int val, int base, Color color) {
    final ratio = (val / base).clamp(0.0, 1.0);
    final pct = (ratio * 100).toStringAsFixed(val > 0 && ratio < 0.01 ? 2 : 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 11.5, color: Brand.navy)),
              ),
              Text(
                trf('{0} نفر (\u2066{1}%\u2069)', [toFaDigits(val), pct]),
                style: _numStyle(size: 11),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio == 0 ? 0 : max(0.02, ratio),
              minHeight: 7,
              backgroundColor: color.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendBarChartPainter extends CustomPainter {
  final List<DailyVisitPoint> points;
  final int? selectedIndex;

  _TrendBarChartPainter({required this.points, this.selectedIndex});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const bottomPad = 24.0;
    const topPad = 12.0;
    final chartH = size.height - bottomPad - topPad;

    var maxVal = 1;
    for (final p in points) {
      if (p.totalOpens > maxVal) maxVal = p.totalOpens;
      if (p.uniqueUsers > maxVal) maxVal = p.uniqueUsers;
    }

    final gridPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = topPad + chartH * (i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final count = points.length;
    final slotW = size.width / count;
    final barW = max(3.0, slotW * 0.62);
    final labelStep = count <= 7 ? 1 : (count <= 14 ? 2 : 5);

    for (var i = 0; i < count; i++) {
      final p = points[i];
      final xCenter = size.width - (i + 0.5) * slotW;
      final isSel = selectedIndex == i;

      if (isSel) {
        final hl = Paint()
          ..color = const Color(0xFF2AABEE).withValues(alpha: 0.10);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
                xCenter - slotW * 0.45, topPad - 4, slotW * 0.9, chartH + 6),
            const Radius.circular(6),
          ),
          hl,
        );
      }

      final openH = (p.totalOpens / maxVal) * chartH;
      if (p.totalOpens > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(xCenter - barW / 2, topPad + chartH - openH, barW,
                max(3.0, openH)),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()..color = const Color(0xFF93C5FD),
        );
      }

      final uniqH = (p.uniqueUsers / maxVal) * chartH;
      if (p.uniqueUsers > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(
              xCenter - barW * 0.36,
              topPad + chartH - uniqH,
              max(2.0, barW * 0.72),
              max(3.0, uniqH),
            ),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()
            ..color =
                isSel ? const Color(0xFF0088CC) : const Color(0xFF2AABEE),
        );
      }

      if (i % labelStep == 0 || i == count - 1) {
        final tp = TextPainter(
          text: TextSpan(
            text: p.shortLabel,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 9,
              fontFeatures: _tNum,
              color: isSel ? Brand.navy : Brand.textMuted,
              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        tp.paint(
            canvas, Offset(xCenter - tp.width / 2, size.height - bottomPad + 6));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendBarChartPainter old) =>
      old.points != points || old.selectedIndex != selectedIndex;
}

class _HourlyChartPainter extends CustomPainter {
  final List<int> buckets;
  final int peakHour;

  _HourlyChartPainter({required this.buckets, required this.peakHour});

  @override
  void paint(Canvas canvas, Size size) {
    const bottomPad = 18.0;
    final chartH = size.height - bottomPad - 4;
    var maxVal = 1;
    for (final v in buckets) {
      if (v > maxVal) maxVal = v;
    }

    final slotW = size.width / 24;
    final barW = max(2.5, slotW * 0.65);
    for (var h = 0; h < 24; h++) {
      final v = buckets[h];
      final x = h * slotW + (slotW - barW) / 2;
      final bh = v > 0 ? max(4.0, (v / maxVal) * chartH) : 2.0;
      final isPeak = h == peakHour && v > 0;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, chartH - bh + 2, barW, bh),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()
          ..color = v == 0
              ? Colors.black.withValues(alpha: 0.06)
              : (isPeak
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFF2AABEE).withValues(alpha: 0.72)),
      );

      if (h % 6 == 0 || h == 23) {
        final tp = TextPainter(
          text: TextSpan(
            text: toFaDigits(h.toString().padLeft(2, '0')),
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 9,
              fontFeatures: _tNum,
              color: Brand.textMuted,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas,
            Offset(x + barW / 2 - tp.width / 2, size.height - bottomPad + 4));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyChartPainter old) =>
      old.buckets != buckets || old.peakHour != peakHour;
}
