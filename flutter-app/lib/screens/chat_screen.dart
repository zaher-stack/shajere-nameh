import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data.dart';
import '../theme.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  int channel = 0;
  final input = TextEditingController();
  List<Map<String, String>> notes = [];
  String? serverUrl;

  static const channelNames = ['عمومی طایفه', 'شاخه‌ی من', 'یادداشت‌های من'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('local_notes');
    setState(() {
      serverUrl = prefs.getString('server_url');
      if (raw != null) {
        notes = (jsonDecode(raw) as List)
            .map((e) => Map<String, String>.from(e as Map))
            .toList();
      }
    });
  }

  Future<void> _send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    if (channel == 2) {
      final prefs = await SharedPreferences.getInstance();
      setState(() {
        notes.insert(0, {
          'body': text,
          'ts': DateTime.now()
              .toString()
              .substring(0, 16)
              .replaceAll('T', ' '),
        });
        input.clear();
      });
      await prefs.setString('local_notes', jsonEncode(notes));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLocal = channel == 2;
    final serverReady = (serverUrl ?? '').isNotEmpty;
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 44, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('💬 گفتگوی خانواده',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var i = 0; i < channelNames.length; i++)
                    GestureDetector(
                      onTap: () => setState(() => channel = i),
                      child: Container(
                        margin: const EdgeInsetsDirectional.only(end: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: channel == i
                              ? Colors.white
                              : Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          channelNames[i],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: channel == i ? Brand.navy : Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: isLocal
              ? notes.isEmpty
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('📝', style: TextStyle(fontSize: 42)),
                          SizedBox(height: 10),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 40),
                            child: Text(
                              'یادداشت‌های خانوادگی شما این‌جا نمایش داده می‌شود.\n'
                              'خاطرات، نکات شجره و مطالب کتاب را این‌جا ثبت کنید.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Brand.textMuted, height: 1.9),
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: notes.length,
                      itemBuilder: (ctx, i) {
                        final n = notes[i];
                        return Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(ctx).size.width * 0.78),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: const [
                                BoxShadow(
                                    color: Colors.black12, blurRadius: 4)
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(n['body'] ?? '',
                                    style: const TextStyle(height: 1.7)),
                                const SizedBox(height: 4),
                                Text(n['ts'] ?? '',
                                    style: const TextStyle(
                                        fontSize: 9.5,
                                        color: Brand.textMuted)),
                              ],
                            ),
                          ),
                        );
                      },
                    )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Brand.teal.withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.forum_rounded,
                              size: 42, color: Brand.teal),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'گفتگوی گروهی خانواده',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          serverReady
                              ? 'اتصال به سرور خانواده…'
                              : 'به‌محض فعال‌شدن سرور خانواده، گفتگوی گروهی '
                                  'به‌صورت خودکار در همین‌جا فعال می‌شود؛ '
                                  'نیازی به نسخه‌ی جدید نیست.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Brand.textMuted, height: 1.9, fontSize: 13),
                        ),
                        if (!serverReady) ...[
                          const SizedBox(height: 16),
                          const Chip(
                              label: Text('در انتظار فعال‌سازی سرور')),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
        SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            color: Colors.white,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    enabled: isLocal,
                    decoration: InputDecoration(
                      hintText: isLocal
                          ? 'یادداشت جدید بنویسید…'
                          : 'پس از فعال‌شدن سرور، این‌جا پیام بنویسید…',
                      hintStyle: const TextStyle(fontSize: 12.5),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  backgroundColor: isLocal ? Brand.navy : Colors.grey,
                  child: IconButton(
                    icon: const Icon(Icons.send_rounded,
                        color: Colors.white, size: 20),
                    onPressed: isLocal ? _send : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
