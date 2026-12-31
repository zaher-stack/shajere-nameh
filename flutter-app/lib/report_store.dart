import 'dart:convert';
import 'i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReportItem {
  final String type;
  final String subject;
  final String note;
  final String ts;
  final bool sent;

  ReportItem({
    required this.type,
    required this.subject,
    required this.note,
    required this.ts,
    this.sent = false,
  });

  factory ReportItem.fromJson(Map<String, dynamic> j) => ReportItem(
        type: j['type'] as String,
        subject: j['subject'] as String,
        note: j['note'] as String,
        ts: j['ts'] as String,
        sent: j['sent'] == true,
      );

  Map<String, dynamic> toJson() =>
      {'type': type, 'subject': subject, 'note': note, 'ts': ts, 'sent': sent};
}

class ReportStore {
  static String _key(String personId) => 'reports_$personId';

  static Future<List<ReportItem>> load(String personId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(personId));
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => ReportItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  static Future<void> add(String personId, ReportItem item) async {
    final prefs = await SharedPreferences.getInstance();
    final items = await load(personId);
    items.insert(0, item);
    await prefs.setString(_key(personId), jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  static Future<void> markAllSent(String personId) async {
    final prefs = await SharedPreferences.getInstance();
    final items = await load(personId);
    final updated = items
        .map((e) => ReportItem(
            type: e.type, subject: e.subject, note: e.note, ts: e.ts, sent: true))
        .toList();
    await prefs.setString(_key(personId), jsonEncode(updated.map((e) => e.toJson()).toList()));
  }

  static Future<void> remove(String personId, int index) async {
    final prefs = await SharedPreferences.getInstance();
    final items = await load(personId);
    if (index >= 0 && index < items.length) {
      items.removeAt(index);
      await prefs.setString(
          _key(personId), jsonEncode(items.map((e) => e.toJson()).toList()));
    }
  }

  static String buildMessage(String reporterName, String phone, String birth,
      List<ReportItem> items) {
    final buf = StringBuffer();
    buf.writeln(trf('📋 گزارش از طرف: {0}', [reporterName]));
    if (phone.isNotEmpty) buf.writeln(trf('📱 شماره‌ی تماس: {0}', [phone]));
    if (birth.isNotEmpty) buf.writeln(trf('🎂 تاریخ تولد: {0}', [birth]));
    buf.writeln(trf('⏰ زمان: {0}', [DateTime.now().toString().substring(0, 16)]));
    buf.writeln('—————————————');
    for (final it in items.where((e) => !e.sent)) {
      final icon = it.type == 'member' ? '👤' : it.type == 'phone' ? '📱' : '⚠️';
      buf.writeln('$icon [${it.type == 'member' ? 'عضو جدید' : 'مشکل/اصلاح'}] ${it.subject}');
      if (it.note.isNotEmpty) buf.writeln('   ${it.note}');
    }
    buf.writeln('—————————————');
    buf.writeln(tr('(گزارش خودکار از برنامه‌ی شجره‌نامه‌ی بگ‌زاده‌ها)'));
    return buf.toString();
  }
}
