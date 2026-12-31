import 'dart:convert';
import '../i18n.dart';
import 'package:flutter/material.dart';
import '../net_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat_transport.dart';
import '../server_clock.dart';
import '../session.dart';
import '../channels.dart';
import '../data.dart';
import '../theme.dart';

/// صفحه مدیریت حافظه سرور، سهمیه رسانه‌ها، فشرده‌سازی بدون اتلاف و هشدارها.
class AdminStorageScreen extends StatefulWidget {
  const AdminStorageScreen({super.key});

  @override
  State<AdminStorageScreen> createState() => _AdminStorageScreenState();
}

class _AdminStorageScreenState extends State<AdminStorageScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _data = {};

  final _maxFileCtl = TextEditingController();
  final _maxTotalCtl = TextEditingController();
  final _compPctCtl = TextEditingController();
  final _alertPctCtl = TextEditingController();
  bool _allowVideo = true;
  bool _allowVoice = true;
  bool _allowFiles = true;
  bool _autoCompress = true;

  // مجوزهای گروهی رسانه/تماس: برای هر دسته مشخص می‌شود کاربران عادی چه دسترسی‌ای دارند
  // و شوراها: همه / فقط منتخب‌ها (council_ids) / هیچ‌کدام. مدیر همیشه مجاز است.
  static const List<String> _policyCats = [
    'img',
    'vid',
    'aud',
    'fil',
    'call_aud',
    'call_vid',
  ];
  final Map<String, Map<String, dynamic>> _mediaPolicy = {};
  List<String> _councilMemberIds = [];

  @override
  void initState() {
    super.initState();
    for (final c in _policyCats) {
      _mediaPolicy[c] = {
        'normal': true,
        'council': 'all',
        'council_ids': <String>[],
      };
    }
    _load();
  }

  @override
  void dispose() {
    _maxFileCtl.dispose();
    _maxTotalCtl.dispose();
    _compPctCtl.dispose();
    _alertPctCtl.dispose();
    super.dispose();
  }

  String _apiBase() {
    final raw = ChatBackendConfig.resolvedApiBase() ?? 'https://shajare.payeshschool.ir/api';
    return raw.endsWith('/api') ? raw : '$raw/api';
  }

  static const String _chatApiKey = String.fromEnvironment('CHAT_API_KEY');

  Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    final tok = (prefs.getString('admin_email_token') ?? '').trim();
    return {
      'Content-Type': 'application/json',
      'X-User-Id': Session.myId,
      if (tok.isNotEmpty) 'x-admin-token': tok,
      if (_chatApiKey.isNotEmpty) 'Authorization': 'Bearer $_chatApiKey',
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Net.client.get(Uri.parse('${_apiBase()}/admin/storage'), headers: await _headers())
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final s = (j['settings'] as Map?)?.cast<String, dynamic>() ?? {};
      _maxFileCtl.text = '${s['max_media_mb'] ?? 25}';
      _maxTotalCtl.text = '${s['max_total_media_mb'] ?? 8192}';
      _compPctCtl.text = '${s['compress_threshold_pct'] ?? 70}';
      _alertPctCtl.text = '${s['alert_threshold_pct'] ?? 80}';
      _allowVideo = s['allow_video'] != false;
      _allowVoice = s['allow_voice'] != false;
      _allowFiles = s['allow_files'] != false;
      _autoCompress = s['auto_compress'] != false;
      final mp = (s['media_policy'] as Map?) ?? {};
      for (final c in _policyCats) {
        final p = (mp[c] as Map?)?.cast<String, dynamic>() ?? {};
        _mediaPolicy[c] = {
          'normal': p['normal'] != false,
          'council': (p['council'] as String?) ?? 'all',
          'council_ids': ((p['council_ids'] as List?) ?? const [])
              .map((e) => '$e')
              .toList(),
        };
      }
      final cm = ((s['council_member_ids'] as List?) ?? const [])
          .map((e) => '$e')
          .toList();
      _councilMemberIds =
          cm.isNotEmpty ? cm : ChannelRegistry.allCouncilIds().toList();
      if (mounted) {
        setState(() {
          _data = j;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = trf('خطا در دریافت وضعیت حافظه سرور: {0}', [e]);
          _loading = false;
        });
      }
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _busy = true);
    try {
      final body = {
        'max_media_mb': int.tryParse(_maxFileCtl.text.trim()) ?? 25,
        'max_total_media_mb': int.tryParse(_maxTotalCtl.text.trim()) ?? 8192,
        'compress_threshold_pct': int.tryParse(_compPctCtl.text.trim()) ?? 70,
        'alert_threshold_pct': int.tryParse(_alertPctCtl.text.trim()) ?? 80,
        'allow_video': _allowVideo,
        'allow_voice': _allowVoice,
        'allow_files': _allowFiles,
        'auto_compress': _autoCompress,
        'media_policy': {
          for (final c in _policyCats)
            c: {
              'normal': _mediaPolicy[c]?['normal'] != false,
              'council': _mediaPolicy[c]?['council'] ?? 'all',
              'council_ids': (_mediaPolicy[c]?['council_ids'] as List?) ?? const [],
            },
        },
        // اسنپ‌شات تازهٔ اعضای همه شوراها تا حالت «همهٔ شوراها» همیشه دقیق بماند
        'council_member_ids': ChannelRegistry.allCouncilIds().toList(),
      };
      final res = await Net.client.post(Uri.parse('${_apiBase()}/admin/settings'),
              headers: await _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('تنظیمات رسانه و فشرده‌سازی با موفقیت ذخیره شد.'))),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trf('ذخیره نشد: {0}', [e]))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runCompress() async {
    setState(() => _busy = true);
    try {
      final res = await Net.client.post(Uri.parse('${_apiBase()}/admin/compress'), headers: await _headers())
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final comp = (j['compressed'] as num?)?.toInt() ?? 0;
      final savedKb = (((j['saved_bytes'] as num?)?.toInt() ?? 0) / 1024).toStringAsFixed(1);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trf('فشرده‌سازی بدون اتلاف انجام شد: {0} پیام فشرده شد ({1} KB آزاد شد). هیچ پیامی حذف نشد.', [comp, savedKb]),
            ),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trf('خطا: {0}', [e]))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _ackAlert(String id) async {
    try {
      await Net.client.post(Uri.parse('${_apiBase()}/admin/alerts/$id/ack'), headers: await _headers());
      await _load();
    } catch (_) {}
  }

  String _policyLabel(String cat) => switch (cat) {
        'img' => tr('ارسال عکس'),
        'vid' => tr('ارسال ویدیو'),
        'aud' => tr('ارسال پیام صوتی'),
        'fil' => tr('ارسال فایل و سند'),
        'call_aud' => tr('تماس صوتی'),
        'call_vid' => tr('تماس تصویری'),
        _ => cat,
      };

  Widget _policyRow(String cat) {
    final pol = _mediaPolicy[cat]!;
    final mode = '${pol['council']}';
    final selected =
        ((pol['council_ids'] as List?) ?? const []).cast<String>().toSet();
    // اعضای شورا + هر منتخبی که قبلاً ثبت شده (حتی اگر شورایش عوض شده باشد)
    final memberSet = <String>{..._councilMemberIds};
    for (final p in _mediaPolicy.values) {
      memberSet.addAll(((p['council_ids'] as List?) ?? const []).cast<String>());
    }
    memberSet.addAll(ChannelRegistry.allCouncilIds());
    final members = memberSet.toList()..sort();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_policyLabel(cat),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
                    Text(tr('کاربران عادی'), style: TextStyle(fontSize: 12)),
              const SizedBox(width: 4),
              Switch(
                value: pol['normal'] == true,
                onChanged: (v) => setState(() => pol['normal'] = v),
              ),
            ],
          ),
          Row(
            children: [
                    Text(tr('شوراها:'), style: TextStyle(fontSize: 12)),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<String>(
                  value: const ['all', 'selected', 'none'].contains(mode)
                      ? mode
                      : 'all',
                  isExpanded: true,
                  items:       [
                    DropdownMenuItem(value: 'all', child: Text(tr('همه اعضای شوراها'))),
                    DropdownMenuItem(
                        value: 'selected', child: Text(tr('فقط افراد منتخب شورا'))),
                    DropdownMenuItem(value: 'none', child: Text(tr('هیچ‌کدام'))),
                  ],
                  onChanged: (v) => setState(() => pol['council'] = v ?? 'all'),
                ),
              ),
            ],
          ),
          if (mode == 'selected') ...[
            const SizedBox(height: 6),
            if (members.isEmpty)
                    Text(tr('عضو شورایی پیدا نشد؛ اول کانال‌های شورا را بررسی کنید.'),
                  style: TextStyle(fontSize: 12))
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final pid in members)
                    FilterChip(
                      label: Text(
                        AppData.instance.byId(pid)?.displayName ?? pid,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: selected.contains(pid),
                      onSelected: (on) => setState(() {
                        final ids = (((pol['council_ids'] as List?) ?? const [])
                            .cast<String>()
                            .toList());
                        if (on) {
                          if (!ids.contains(pid)) ids.add(pid);
                        } else {
                          ids.remove(pid);
                        }
                        pol['council_ids'] = ids;
                      }),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  String _fmtBytes(num bytes) {
    final b = bytes.toDouble();
    if (b >= 1024 * 1024 * 1024) return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(2)} MB';
    if (b >= 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${b.toInt()} B';
  }

  @override
  Widget build(BuildContext context) {
    final disk = (_data['disk'] as Map?)?.cast<String, dynamic>() ?? {};
    final db = (_data['db'] as Map?)?.cast<String, dynamic>() ?? {};
    final media = (_data['media'] as Map?)?.cast<String, dynamic>() ?? {};
    final alerts = (_data['alerts'] as List?) ?? [];
    final usedPct = ((disk['used_pct'] as num?)?.toDouble() ?? 0).clamp(0.0, 100.0);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title:       Text(tr('حافظه سرور و محدودیت رسانه‌ها')),
          actions: [
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child:       Text(tr('تلاش مجدد'))),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      // کارت وضعیت دیسک و دیتابیس
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.storage_rounded,
                                    color: usedPct >= 80 ? Colors.red : Brand.teal,
                                  ),
                                  const SizedBox(width: 8),
                                        Expanded(
                                    child: Text(tr('فضای دیسک سرور'),
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                  ),
                                  Text(
                                    trf('{0}% پر', [ServerClock.faDigits(usedPct.toStringAsFixed(1))]),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: usedPct >= 80 ? Colors.red : Brand.teal,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: usedPct / 100.0,
                                  minHeight: 12,
                                  backgroundColor: Colors.grey.shade200,
                                  color: usedPct >= 90
                                      ? Colors.red
                                      : (usedPct >= 75 ? Colors.orange : Colors.teal),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 12,
                                runSpacing: 6,
                                children: [
                                  _statChip(tr('کل'), _fmtBytes(disk['total_bytes'] ?? 0)),
                                  _statChip(tr('مصرف‌شده'), _fmtBytes(disk['used_bytes'] ?? 0)),
                                  _statChip(tr('آزاد'), _fmtBytes(disk['free_bytes'] ?? 0)),
                                  _statChip(tr('پیام‌ها'), '${db['message_count'] ?? 0}'),
                                  _statChip(tr('فشرده‌شده'), '${db['compressed_count'] ?? 0}'),
                                  _statChip(tr('حجم دیتابیس'), _fmtBytes(db['db_bytes'] ?? 0)),
                                  _statChip(tr('فایل‌های رسانه'), '${media['count'] ?? 0} (${_fmtBytes(media['total_bytes'] ?? 0)})'),
                                ],
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _busy ? null : _runCompress,
                                icon: const Icon(Icons.compress_rounded),
                                label:       Text(tr('فشرده‌سازی بدون اتلاف پیام‌های قدیمی')),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tr('تضمین: هیچ پیام و هیچ رسانه‌ای هرگز حذف نمی‌شود؛ فقط در صورت پر شدن فضا به‌صورت بدون اتلاف فشرده می‌شوند و به شما هشدار ارتقای حافظه نمایش داده می‌شود.'),
                                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // تنظیمات محدودیت رسانه‌ها
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                    Text(tr('محدودیت رسانه‌ها و آستانه‌ها'),
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _maxFileCtl,
                                      keyboardType: TextInputType.number,
                                      decoration:       InputDecoration(
                                        labelText: tr('حداکثر هر فایل (MB)'),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _maxTotalCtl,
                                      keyboardType: TextInputType.number,
                                      decoration:       InputDecoration(
                                        labelText: tr('سقف کل رسانه (MB)'),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _compPctCtl,
                                      keyboardType: TextInputType.number,
                                      decoration:       InputDecoration(
                                        labelText: tr('آستانه فشرده‌سازی (%)'),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _alertPctCtl,
                                      keyboardType: TextInputType.number,
                                      decoration:       InputDecoration(
                                        labelText: tr('آستانه هشدار مدیر (%)'),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SwitchListTile(
                                title:       Text(tr('اجازه ارسال ویدیو')),
                                value: _allowVideo,
                                onChanged: (v) => setState(() => _allowVideo = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title:       Text(tr('اجازه ارسال ویس / صوت')),
                                value: _allowVoice,
                                onChanged: (v) => setState(() => _allowVoice = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title:       Text(tr('اجازه ارسال فایل و سند')),
                                value: _allowFiles,
                                onChanged: (v) => setState(() => _allowFiles = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title:       Text(tr('فشرده‌سازی خودکار بدون اتلاف هنگام پر شدن')),
                                value: _autoCompress,
                                onChanged: (v) => setState(() => _autoCompress = v),
                                dense: true,
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : _saveSettings,
                                  icon: const Icon(Icons.save_rounded),
                                  label:       Text(tr('ذخیره تنظیمات در سرور')),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // مجوز رسانه/تماس به‌تفکیک گروه (عادی/شورا/منتخب) — مدیر همیشه مجاز است
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                    Text(tr('مجوز ارسال رسانه و تماس (به‌تفکیک گروه)'),
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 15)),
                              const SizedBox(height: 4),
                                    Text(
                                tr('برای هر مورد، دسترسی کاربران عادی و شوراها جداگانه تنظیم می‌شود؛ شوراها می‌توانند «همه» باشند یا فقط افراد منتخب از بین همه شوراها. مدیر همیشه و در همه شرایط مجاز است. برای اعمال، دکمهٔ «ذخیره تنظیمات در سرور» در کارت بالا را بزنید.'),
                                style: TextStyle(fontSize: 12),
                              ),
                              for (final c in _policyCats) _policyRow(c),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // هشدارهای فضای حافظه
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                    Text(tr('هشدارهای حافظه و ارتقا'),
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                              const SizedBox(height: 8),
                              if (alerts.isEmpty)
                                Text(tr('هیچ هشدار فعالی وجود ندارد — حافظه سرور سالم است.'),
                                    style: TextStyle(color: Colors.green.shade700, fontSize: 13))
                              else
                                for (final raw in alerts)
                                  _alertTile((raw as Map).cast<String, dynamic>()),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _statChip(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Brand.teal.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text('$k: $v', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );

  Widget _alertTile(Map<String, dynamic> a) {
    final level = '${a['level'] ?? 'info'}';
    final acked = a['acked'] == true;
    final ms = (a['created_ms'] as num?)?.toInt() ?? 0;
    final color = level == 'critical'
        ? Colors.red
        : (level == 'warn' ? Colors.orange : Colors.teal);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withOpacity(acked ? 0.04 : 0.11),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            level == 'critical' ? Icons.error : (level == 'warn' ? Icons.warning : Icons.info),
            color: color,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${a['message'] ?? ''}', style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 3),
                Text(ServerClock.faDateTime(ms),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
              ],
            ),
          ),
          if (!acked)
            TextButton(
              onPressed: () => _ackAlert('${a['id']}'),
              child:       Text(tr('تأیید')),
            ),
        ],
      ),
    );
  }
}
