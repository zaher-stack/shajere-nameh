import 'package:flutter/material.dart';
import '../data.dart';

class EventsScreen extends StatelessWidget {
  const EventsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final events = AppData.instance.events;
    return Scaffold(
      appBar: AppBar(title: const Text('📅 برنامه‌ها و گردهمایی‌ها')),
      body: events.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'هنوز برنامه‌ای ثبت نشده است.\n\nبرنامه‌های گردهمایی و اطلاعیه‌های طایفه '
                  'در به‌روزرسانی‌های بعدی این‌جا نمایش داده می‌شود.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, height: 1.8),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: events.length,
              itemBuilder: (ctx, i) {
                final e = events[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${e['title']}',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text(
                          '${e['date'] ?? ''} ${e['place'] != null && (e['place'] as String).isNotEmpty ? '· ${e['place']}' : ''}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        if ((e['body'] as String).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('${e['body']}'),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
