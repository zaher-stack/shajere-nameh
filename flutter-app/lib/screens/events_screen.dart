import 'dart:async';
import '../i18n.dart';
import 'package:flutter/material.dart';
import '../chat.dart';
import '../data.dart';
import '../reminders.dart';
import '../theme.dart';
import '../view_scope.dart';

class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  List<Map<String, dynamic>> events = [];
  bool loading = true;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 40), (_) => _load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ChatService.sync('events', 'events_cache', 'k');
    final seen = {for (final e in list) '${e['k']}'};
    final merged = [...list];
    final built = AppData.instance.events;
    for (var i = 0; i < built.length; i++) {
      final e = built[i];
      final k = 'data$i';
      if (seen.contains(k)) continue;
      merged.add({
        'k': k,
        'ti': '${e['title'] ?? ''}',
        'wh': '${e['date'] ?? ''}',
        'pl': '${e['place'] ?? ''}',
        'de': '${e['desc'] ?? ''}',
        't': 0,
      });
    }
    merged.sort((a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    Reminders.scheduleList(merged);
    if (!mounted) return;
    setState(() {
      events = merged;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F1EC),
      body: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: Brand.gradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
            ),
            padding: EdgeInsets.fromLTRB(
                12, MediaQuery.of(context).padding.top + 8, 12, 14),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_forward_rounded,
                      color: Colors.white, size: 21),
                  onPressed: () => backView(context),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.event_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                      Expanded(
                  child: Text(tr('برنامه‌ها و گردهمایی‌ها'),
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : events.isEmpty
                    ?       Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            tr('هنوز برنامه‌ای ثبت نشده است.\nبرنامه‌های گردهمایی، مراسم و اطلاعیه‌های طایفه توسط مدیر اعلام و در همین‌جا نمایش داده می‌شود.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Brand.textMuted, height: 1.9, fontSize: 12.5),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: events.length,
                          itemBuilder: (ctx, i) {
                            final e = events[i];
                            final poster =
                                AppData.instance.byId('${e['i'] ?? ''}');
                            final dd =
                                Reminders.daysUntil('${e['wh'] ?? ''}');
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border:
                                    Border.all(color: const Color(0xFFE0DAD2)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEAF4F2),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                            Icons.calendar_month_rounded,
                                            size: 18,
                                            color: Brand.teal),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text('${e['ti'] ?? ''}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13.5)),
                                      ),
                                      if (dd != null && dd >= 0 && dd <= 30)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: dd <= 2
                                                ? Brand.coral
                                                : const Color(0xFFEAF4F2),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Text(
                                            dd == 0
                                                ? tr('امروز')
                                                : dd == 1
                                                    ? tr('فردا')
                                                    : trf('{0} روز دیگر', [dd]),
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: dd <= 2
                                                    ? Colors.white
                                                    : Brand.navy),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if ('${e['wh'] ?? ''}'.isNotEmpty)
                                    _infoRow(Icons.schedule_rounded,
                                        trf('زمان: {0}', [e['wh']])),
                                  if ('${e['pl'] ?? ''}'.isNotEmpty)
                                    _infoRow(Icons.place_rounded,
                                        trf('مکان: {0}', [e['pl']])),
                                  if ('${e['de'] ?? ''}'.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('${e['de']}',
                                          style: const TextStyle(
                                              fontSize: 12, height: 1.8)),
                                    ),
                                  const SizedBox(height: 6),
                                  Text(
                                    poster != null
                                        ? trf('اعلام‌شده توسط {0}', [poster.displayName])
                                        : tr('اعلام‌شده توسط مدیر طایفه'),
                                    style: const TextStyle(
                                        fontSize: 9.5, color: Brand.textMuted),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: Brand.textMuted),
          const SizedBox(width: 6),
          Expanded(
              child: Text(text,
                  style: const TextStyle(fontSize: 11.5, height: 1.7))),
        ],
      ),
    );
  }
}
