import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../chat_transport.dart';
import '../server_clock.dart';
import '../session.dart';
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

  @override
  void initState() {
    super.initState();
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
      final res = await http
          .get(Uri.parse('${_apiBase()}/admin/storage'), headers: await _headers())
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
      if (mounted) {
        setState(() {
          _data = j;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'خطا در دریافت وضعیت حافظه سرور: $e';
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
      };
      final res = await http
          .post(Uri.parse('${_apiBase()}/admin/settings'),
              headers: await _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تنظیمات رسانه و فشرده‌سازی با موفقیت ذخیره شد.')),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ذخیره نشد: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runCompress() async {
    setState(() => _busy = true);
    try {
      final res = await http
          .post(Uri.parse('${_apiBase()}/admin/compress'), headers: await _headers())
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final comp = (j['compressed'] as num?)?.toInt() ?? 0;
      final savedKb = (((j['saved_bytes'] as num?)?.toInt() ?? 0) / 1024).toStringAsFixed(1);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'فشرده‌سازی بدون اتلاف انجام شد: $comp پیام فشرده شد ($savedKb KB آزاد شد). هیچ پیامی حذف نشد.',
            ),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطا: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _ackAlert(String id) async {
    try {
      await http.post(Uri.parse('${_apiBase()}/admin/alerts/$id/ack'), headers: await _headers());
      await _load();
    } catch (_) {}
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
          title: const Text('حافظه سرور و محدودیت رسانه‌ها'),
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
                          FilledButton(onPressed: _load, child: const Text('تلاش مجدد')),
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
                                  const Expanded(
                                    child: Text('فضای دیسک سرور',
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                  ),
                                  Text(
                                    '${ServerClock.faDigits(usedPct.toStringAsFixed(1))}% پر',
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
                                  _statChip('کل', _fmtBytes(disk['total_bytes'] ?? 0)),
                                  _statChip('مصرف‌شده', _fmtBytes(disk['used_bytes'] ?? 0)),
                                  _statChip('آزاد', _fmtBytes(disk['free_bytes'] ?? 0)),
                                  _statChip('پیام‌ها', '${db['message_count'] ?? 0}'),
                                  _statChip('فشرده‌شده', '${db['compressed_count'] ?? 0}'),
                                  _statChip('حجم دیتابیس', _fmtBytes(db['db_bytes'] ?? 0)),
                                  _statChip('فایل‌های رسانه', '${media['count'] ?? 0} (${_fmtBytes(media['total_bytes'] ?? 0)})'),
                                ],
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _busy ? null : _runCompress,
                                icon: const Icon(Icons.compress_rounded),
                                label: const Text('فشرده‌سازی بدون اتلاف پیام‌های قدیمی'),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'تضمین: هیچ پیام و هیچ رسانه‌ای هرگز حذف نمی‌شود؛ فقط در صورت پر شدن فضا به‌صورت بدون اتلاف فشرده می‌شوند و به شما هشدار ارتقای حافظه نمایش داده می‌شود.',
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
                              const Text('محدودیت رسانه‌ها و آستانه‌ها',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _maxFileCtl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'حداکثر هر فایل (MB)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _maxTotalCtl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'سقف کل رسانه (MB)',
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
                                      decoration: const InputDecoration(
                                        labelText: 'آستانه فشرده‌سازی (%)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _alertPctCtl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'آستانه هشدار مدیر (%)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SwitchListTile(
                                title: const Text('اجازه ارسال ویدیو'),
                                value: _allowVideo,
                                onChanged: (v) => setState(() => _allowVideo = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title: const Text('اجازه ارسال ویس / صوت'),
                                value: _allowVoice,
                                onChanged: (v) => setState(() => _allowVoice = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title: const Text('اجازه ارسال فایل و سند'),
                                value: _allowFiles,
                                onChanged: (v) => setState(() => _allowFiles = v),
                                dense: true,
                              ),
                              SwitchListTile(
                                title: const Text('فشرده‌سازی خودکار بدون اتلاف هنگام پر شدن'),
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
                                  label: const Text('ذخیره تنظیمات در سرور'),
                                ),
                              ),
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
                              const Text('هشدارهای حافظه و ارتقا',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                              const SizedBox(height: 8),
                              if (alerts.isEmpty)
                                Text('هیچ هشدار فعالی وجود ندارد — حافظه سرور سالم است.',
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
              child: const Text('تأیید'),
            ),
        ],
      ),
    );
  }
}
