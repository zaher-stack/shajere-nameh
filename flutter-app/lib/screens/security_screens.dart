import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../notif.dart';
import '../funds.dart';
import '../privacy.dart';
import '../session.dart';
import '../sessions.dart';
import '../notify_admin.dart';
import '../theme.dart';
import '../view_scope.dart';

/// تنظیمات صدا و نوتیفیکیشن
class NotifSettingsScreen extends StatefulWidget {
  const NotifSettingsScreen({super.key});

  @override
  State<NotifSettingsScreen> createState() => _NotifSettingsScreenState();
}

class _NotifSettingsScreenState extends State<NotifSettingsScreen> {
  @override
  void initState() {
    super.initState();
    // مقدار واقعی ذخیره‌شده را تازه بخوان تا وضعیت قبلی کاربر نمایش داده شود
    NotifService.loadSettings().then((_) {
      if (mounted) setState(() {});
    });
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
        title: const Text('🔔 صدا و نوتیفیکیشن'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _box([
            SwitchListTile(
              value: NotifService.enabled,
              title: const Text('دریافت نوتیفیکیشن',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              subtitle: const Text(
                  'اعلان پیام‌های جدید روی گوشی نمایش داده شود',
                  style: TextStyle(fontSize: 11)),
              onChanged: (v) async {
                setState(() => NotifService.enabled = v);
                await NotifService.saveSettings();
              },
            ),
            const Divider(),
            SwitchListTile(
              value: NotifService.sound,
              title: const Text('صدای اعلان',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              subtitle: const Text('زنگ هشدار هنگام دریافت پیام',
                  style: TextStyle(fontSize: 11)),
              onChanged: NotifService.enabled
                  ? (v) async {
                      setState(() => NotifService.sound = v);
                      await NotifService.saveSettings();
                    }
                  : null,
            ),
          ]),
          const SizedBox(height: 12),
          _box([
            const Text('گفتگوهای بی‌صدا',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: Brand.navy)),
            const SizedBox(height: 8),
            if (MuteStore.ids.isEmpty)
              const Text('فعلاً هیچ گفتگویی سکوت نشده است.',
                  style: TextStyle(fontSize: 11, color: Brand.textMuted))
            else
              for (final id in MuteStore.ids)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_off_rounded,
                      size: 17, color: Brand.textMuted),
                  title: Text(_label(id),
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: TextButton(
                    child: const Text('فعال‌کردن اعلان',
                        style: TextStyle(fontSize: 10.5)),
                    onPressed: () async {
                      await MuteStore.toggle(id);
                      setState(() {});
                    },
                  ),
                ),
          ]),
        ],
      ),
    );
  }

  String _label(String id) {
    if (id == 'public') return 'عمومی طایفه';
    if (id.startsWith('dm_')) return 'چت شخصی';
    return 'کانال/گروه $id';
  }

  Widget _box(List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8E2D8))),
        child: Material(
          color: Colors.transparent,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      );
}

/// نشست‌های فعال (امنیت حساب)
class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<UserSession> mine = [];
  List<Map<String, dynamic>> serverSessions = [];
  String currentHash = '';
  bool loading = true;
  String myDu = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Session.load();
      if (Session.sessionId.isNotEmpty) Sessions.currentId = Session.sessionId;
      myDu = await Sessions.deviceId();
      final l = await Sessions.of(Session.myId)
          .timeout(const Duration(seconds: 20));
      List<Map<String, dynamic>> srv = [];
      String ch = '';
      try {
        final apiBase = ChatBackendConfig.resolvedApiBase();
        if (apiBase != null && Session.myId.isNotEmpty) {
          final headers = Session.authHeaders();
          final resp = await http
              .get(Uri.parse('$apiBase/my/sessions'), headers: headers)
              .timeout(const Duration(seconds: 8));
          if (resp.statusCode == 200) {
            final j = jsonDecode(resp.body) as Map<String, dynamic>;
            ch = '${j['current_hash'] ?? ''}';
            srv = ((j['sessions'] as List?) ?? [])
                .whereType<Map<String, dynamic>>()
                .where((r) => r['revoked'] != true)
                .toList();
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        mine = l;
        serverSessions = srv;
        currentHash = ch;
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => loading = false);
    }
  }

  Future<void> _revokeServerSession(String tokenHash) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      if (apiBase == null) return;
      final headers = Session.authHeaders(jsonContent: true);
      final resp = await http
          .post(
            Uri.parse('$apiBase/my/sessions/revoke'),
            headers: headers,
            body: jsonEncode({'token_hash': tokenHash}),
          )
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      if (resp.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('نشست انتخاب‌شده با موفقیت ابطال شد ✓')),
        );
        await _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ابطال نشست انجام نشد.')),
        );
      }
    } catch (_) {}
  }

  /// هر دستگاه = یک ردیف (رکوردهای هم‌شناسه گروه می‌شوند)
  List<List<UserSession>> _groups() {
    final map = <String, List<UserSession>>{};
    for (final s in mine) {
      // یک ردیف برای هر اسم دستگاه (نسخه‌های قدیمی du خالی/متفاوت دارند؛
      // یک گوشی نباید دو ردیف شود — درخواست کاربر: اسم‌های مشابه یکی شوند)
      final key = s.device;
      map.putIfAbsent(key, () => []).add(s);
    }
    final groups = map.values.toList();
    for (final g in groups) {
      g.sort((a, b) => b.t.compareTo(a.t));
    }
    groups.sort((a, b) => a.first.t.compareTo(b.first.t));
    return groups;
  }

  bool _isCurrent(List<UserSession> g) {
    if (g.any((s) => s.id == Sessions.currentId)) return true;
    final du = g.first.du;
    return du.isNotEmpty && du == myDu;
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
        title: const Text('🔐 نشست‌های فعال'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: const Color(0xFFEAF4F2),
                        borderRadius: BorderRadius.circular(12)),
                    child: const Text(
                        'هر ورود به برنامه در این‌جا ثبت می‌شود: چه دستگاهی، در چه زمان و مکانی. اگر ورود ناشناسی دیدید، فوراً به مدیر اطلاع دهید.',
                        style: TextStyle(fontSize: 11, height: 1.8)),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Brand.navy,
                        padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: const Icon(Icons.campaign_rounded, size: 18),
                    label: const Text('اطلاع به مدیر درباره‌ی نشست‌های من',
                        style: TextStyle(fontSize: 12)),
                    onPressed: () async {
                      final det = mine
                          .take(5)
                          .map((s) =>
                              '• ${s.device} — ${s.city.isEmpty ? s.ip : s.city} (${_fmt(s.t)})')
                          .join('\n');
                      final ok = await sendToAdmin(
                          'گزارش نشست‌های ${mine.isNotEmpty ? mine.first.name : Session.myId}',
                          'کاربر درخواست بررسی نشست‌هایش را دارد:\n$det',
                          uid: Session.myId);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(ok
                              ? 'گزارش برای مدیر ارسال شد ✓'
                              : 'ارسال ممکن نشد')));
                    },
                  ),
                  const SizedBox(height: 12),
                  if (serverSessions.length >= 2)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3CD),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFFD166)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              color: Color(0xFFB45309)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'هشدار امنیتی: ${serverSessions.length} دستگاه به‌صورت هم‌زمان روی حساب شما فعال است!',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF92400E)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (serverSessions.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text('نشست‌های فعال ثبت‌شده روی سرور',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Brand.navy)),
                    ),
                    for (final s in serverSessions)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(
                            s['token_hash'] == currentHash
                                ? Icons.verified_user_rounded
                                : Icons.devices_other_rounded,
                            color: s['token_hash'] == currentHash
                                ? Brand.teal
                                : Brand.coral,
                          ),
                          title: Text(
                            '${s['device_label'] ?? ''}'.trim().isNotEmpty
                                ? '${s['device_label']}'
                                : 'دستگاه ثبت‌شده',
                            style: const TextStyle(fontSize: 12),
                          ),
                          subtitle: Text(
                            'IP: ${s['ip'] ?? '—'} · آخرین فعالیت: ${_fmt(((s['last_seen_ms'] ?? 0) as num).toInt())}',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          trailing: s['token_hash'] == currentHash
                              ? const Text('فعلی',
                                  style: TextStyle(
                                      fontSize: 10.5, color: Brand.teal))
                              : TextButton(
                                  onPressed: () => _revokeServerSession(
                                      '${s['token_hash'] ?? ''}'),
                                  child: const Text('ابطال',
                                      style: TextStyle(
                                          fontSize: 11, color: Colors.red)),
                                ),
                        ),
                      ),
                    const SizedBox(height: 10),
                  ],
                  for (final g in _groups())
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                            _isCurrent(g)
                                ? Icons.phone_android_rounded
                                : Icons.devices_other_rounded,
                            color: _isCurrent(g)
                                ? Brand.teal
                                : Brand.textMuted),
                        title: Text(g.first.device,
                            style: const TextStyle(fontSize: 12)),
                        subtitle: Text(
                            'آخرین ورود: ${_fmt(g.first.t)}'
                            '${g.length > 1 ? '  ·  ${g.length} ورود ثبت‌شده' : ''}',
                            style: const TextStyle(fontSize: 10.5)),
                        trailing: _isCurrent(g)
                            ? const Text('دستگاه فعلی شما',
                                style:
                                    TextStyle(fontSize: 10, color: Brand.teal))
                            : const Icon(Icons.chevron_left_rounded,
                                color: Brand.textMuted),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => DeviceLoginsScreen(
                                    records: g,
                                    isCurrent: _isCurrent(g),
                                    du: g.first.du)),
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  if (mine.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('هنوز نشستی ثبت نشده است.',
                          style: TextStyle(color: Brand.textMuted)),
                    ),
                ],
              ),
      ),
    );
  }

  String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return FundRegistry.faJalaliDateTime(d);
  }
}

/// جزئیات یک دستگاه: همهٔ زمان‌های ورود + غیرفعال‌سازی (به‌جز دستگاه فعلی)
class DeviceLoginsScreen extends StatelessWidget {
  final List<UserSession> records;
  final bool isCurrent;
  final String du;
  const DeviceLoginsScreen(
      {super.key,
      required this.records,
      required this.isCurrent,
      this.du = ''});

  String _fmt(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return FundRegistry.faJalaliDateTime(d);
  }

  @override
  Widget build(BuildContext context) {
    final device = records.isNotEmpty ? records.first.device : 'دستگاه';
    final who = records.isNotEmpty && records.first.name.isNotEmpty
        ? records.first.name
        : Session.myId;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('📱 جزئیات دستگاه'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: const Color(0xFFEAF4F2),
                borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(device,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Brand.navy)),
                const SizedBox(height: 4),
                Text(
                    '${records.length} ورود ثبت شده — آخرین ورود: ${_fmt(records.first.t)}',
                    style:
                        const TextStyle(fontSize: 11, color: Brand.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('زمان‌های ورود:',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Brand.navy)),
          const SizedBox(height: 6),
          for (final s in records)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading:
                    const Icon(Icons.login_rounded, size: 16, color: Brand.teal),
                title: Text(_fmt(s.t),
                    style: const TextStyle(fontSize: 11.5)),
                subtitle: Text(s.city.isEmpty ? s.ip : '${s.city} (${s.ip})',
                    style: const TextStyle(fontSize: 10)),
              ),
            ),
          const SizedBox(height: 16),
          if (isCurrent)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF6EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Brand.coral.withOpacity(0.4))),
              child: const Text(
                  'این گوشیِ خود شماست؛ گزینهٔ غیرفعال‌سازی برای دستگاه فعلی در دسترس نیست.',
                  style: TextStyle(
                      fontSize: 11.5, height: 1.8, color: Brand.navy)),
            )
          else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    padding: const EdgeInsets.symmetric(vertical: 12)),
                icon: const Icon(Icons.block_rounded, size: 18),
                label: const Text('غیرفعال کردن این گوشی',
                    style: TextStyle(fontSize: 12)),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('غیرفعال کردن دستگاه'),
                      content: Text(
                          'گوشی «$device» از این پس امکان ورود نخواهد داشت. مطمئنید؟'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('انصراف')),
                        ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('غیرفعال شود')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await Blocklist.block(device, Session.myId,
                      du: du.isNotEmpty ? du : device);
                  await sendToAdmin('غیرفعال‌سازی دستگاه توسط کاربر',
                      'کاربر «$who» دستگاه «$device» را غیرفعال کرد.',
                      uid: Session.myId);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('دستگاه غیرفعال شد ✓')));
                    Navigator.pop(context);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// نمای مدیریتی نشست‌های فعال سرور (PostgreSQL user_sessions) با تشخیص چنددستگاهی و ابطال لحظه‌ای
class ServerAdminSessionsScreen extends StatefulWidget {
  const ServerAdminSessionsScreen({super.key});

  @override
  State<ServerAdminSessionsScreen> createState() =>
      _ServerAdminSessionsScreenState();
}

class _ServerAdminSessionsScreenState extends State<ServerAdminSessionsScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> sessions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      final prefs = await SharedPreferences.getInstance();
      final tok = prefs.getString('admin_email_token') ?? '';
      if (apiBase == null || tok.isEmpty) {
        if (!mounted) return;
        setState(() {
          loading = false;
          error = 'ابتدا در پنل مدیریت احراز هویت کنید.';
        });
        return;
      }
      final resp = await http
          .get(
            Uri.parse('$apiBase/admin/sessions'),
            headers: {'x-admin-token': tok},
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        final rows = ((j['sessions'] as List?) ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        setState(() {
          sessions = rows;
          loading = false;
        });
      } else {
        setState(() {
          loading = false;
          error = 'دریافت نشست‌ها ناموفق بود (کد ${resp.statusCode}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'خطای شبکه در ارتباط با سرور.';
      });
    }
  }

  Future<void> _revoke({String? tokenHash, String? userId}) async {
    try {
      final apiBase = ChatBackendConfig.resolvedApiBase();
      final prefs = await SharedPreferences.getInstance();
      final tok = prefs.getString('admin_email_token') ?? '';
      if (apiBase == null || tok.isEmpty) return;
      final resp = await http
          .post(
            Uri.parse('$apiBase/admin/sessions/revoke'),
            headers: {
              'Content-Type': 'application/json',
              'x-admin-token': tok,
            },
            body: jsonEncode({
              if (tokenHash != null && tokenHash.isNotEmpty)
                'token_hash': tokenHash,
              if (userId != null && userId.isNotEmpty) 'user_id': userId,
              'reason': 'admin_revoke',
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (resp.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('نشست با موفقیت ابطال شد ✓')),
        );
        await _load();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ابطال ناموفق (کد ${resp.statusCode})')),
        );
      }
    } catch (_) {}
  }

  String _fmt(int ms) => ms > 0
      ? FundRegistry.faJalaliDateTime(DateTime.fromMillisecondsSinceEpoch(ms))
      : '—';

  @override
  Widget build(BuildContext context) {
    final activeByUser = <String, List<Map<String, dynamic>>>{};
    for (final s in sessions) {
      if (s['revoked'] == true) continue;
      final uid = '${s['user_id'] ?? ''}';
      activeByUser.putIfAbsent(uid, () => []).add(s);
    }
    final multiCount =
        activeByUser.values.where((list) => list.length >= 2).length;
    final activeTotal =
        sessions.where((s) => s['revoked'] != true).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () => backView(context),
        ),
        title: const Text('🛡 نشست‌های فعال سرور'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(error!, textAlign: TextAlign.center),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: multiCount > 0
                              ? const Color(0xFFFFF3CD)
                              : const Color(0xFFEAF4F2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'نشست‌های فعال: $activeTotal · کاربران چنددستگاهی: $multiCount\n'
                          '(توجه: کاربرانی که قبل از نسخه‌ی 1.16.77 وارد شده‌اند تا ورود مجدد توکن نشست جدید ندارند.)',
                          style: const TextStyle(fontSize: 11.5, height: 1.7),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (sessions.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              'هنوز هیچ توکن نشستی در سرور ثبت نشده است.',
                              style: TextStyle(color: Brand.textMuted),
                            ),
                          ),
                        ),
                      for (final e in activeByUser.entries) ...[
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        AppData.instance.persons[e.key]
                                                ?.displayName ??
                                            e.key,
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    if (e.value.length >= 2)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFDC2626),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          '${e.value.length} دستگاه هم‌زمان',
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    if (e.value.length >= 2)
                                      TextButton(
                                        onPressed: () =>
                                            _revoke(userId: e.key),
                                        child: const Text('ابطال همه',
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                color: Colors.red)),
                                      ),
                                  ],
                                ),
                                const Divider(height: 12),
                                for (final s in e.value)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                        Icons.phone_android_rounded,
                                        color: Brand.teal,
                                        size: 20),
                                    title: Text(
                                      '${s['device_label'] ?? ''}'
                                              .trim()
                                              .isNotEmpty
                                          ? '${s['device_label']}'
                                          : 'دستگاه نامشخص',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    subtitle: Text(
                                      'IP: ${s['ip'] ?? '—'} · روش: ${s['entry_method'] ?? '—'}\nآخرین فعالیت: ${_fmt(((s['last_seen_ms'] ?? 0) as num).toInt())}',
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                    trailing: TextButton(
                                      onPressed: () => _revoke(
                                          tokenHash:
                                              '${s['token_hash'] ?? ''}'),
                                      child: const Text('ابطال',
                                          style: TextStyle(
                                              fontSize: 11, color: Colors.red)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }
}
