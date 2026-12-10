import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat.dart';
import '../data.dart';
import '../session.dart';
import '../theme.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  int channel = 0;
  final input = TextEditingController();
  final scroll = ScrollController();
  List<Map<String, dynamic>> items = [];
  bool sending = false;
  Timer? timer;

  static const channelNames = ['عمومی طایفه', 'شاخه‌ی من', 'یادداشت‌های من'];

  String get _chanId {
    if (channel == 0) return 'public';
    final me = AppData.instance.byId(Session.myId);
    return 'b${me?.subClanId ?? 0}';
  }

  String get _chanKey => channel == 0 ? 'chat_public' : 'chat_branch';

  @override
  void initState() {
    super.initState();
    _load();
    timer = Timer.periodic(const Duration(seconds: 25), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    List<Map<String, dynamic>> list;
    if (channel == 2) {
      list = await ChatService.loadLocal('local_notes');
    } else {
      list = await ChatService.sync(_chanId, _chanKey, 'k');
    }
    if (!mounted) return;
    setState(() => items = list);
  }

  Future<void> _send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    setState(() => sending = true);
    final me = AppData.instance.byId(Session.myId);
    final ts = DateTime.now().millisecondsSinceEpoch;
    if (channel == 2) {
      items = [
        {'k': '$ts', 'x': text, 't': ts, 'n': me?.displayName ?? 'من'},
        ...items,
      ];
      await ChatService.saveLocal('local_notes', items);
      input.clear();
      if (mounted) setState(() => sending = false);
      return;
    }
    final payload = {
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': me?.displayName ?? 'عضو',
      't': ts,
      'x': text,
    };
    final ok = await ChatService.post(_chanId, payload);
    input.clear();
    if (!mounted) return;
    setState(() => sending = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('ارسال نشد؛ اتصال اینترنت را بررسی کنید')));
    }
    await _load();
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
                12, MediaQuery.of(context).padding.top + 8, 12, 12),
            child: Column(
              children: [
                const Row(
                  children: [
                    Icon(Icons.forum_rounded, color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Text('گفتگوی خانواده',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < channelNames.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          setState(() => channel = i);
                          _load();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: channel == i
                                ? Colors.white
                                : Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            channelNames[i],
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: channel == i
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: channel == i ? Brand.navy : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        channel == 2
                            ? 'یادداشت‌های خانوادگی شما این‌جا نمایش داده می‌شود.\nخاطرات، نکات شجره و مطالب کوتاه را بنویسید.'
                            : 'هنوز پیامی در این گفتگو نیست.\nاولین پیام خانواده را شما بنویسید!',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Brand.textMuted, height: 1.9, fontSize: 12.5),
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final m = items[i];
                        final mine = m['i'] == Session.myId;
                        final ts = ((m['t'] ?? 0) as num).toInt();
                        final time = ts > 0
                            ? DateTime.fromMillisecondsSinceEpoch(ts)
                                .toString()
                                .substring(5, 16)
                                .replaceAll('T', ' ')
                            : ('${m['ts'] ?? ''}');
                        final text = '${m['x'] ?? m['body'] ?? ''}';
                        final sender = '${m['n'] ?? ''}';
                        return Align(
                          alignment:
                              mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(context).size.width * 0.75),
                            decoration: BoxDecoration(
                              color: mine ? Brand.teal : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: mine
                                  ? null
                                  : Border.all(color: const Color(0xFFE0DAD2)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!mine && sender.isNotEmpty)
                                  Text(sender,
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: Brand.navy)),
                                Text(text,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.7,
                                        color:
                                            mine ? Colors.white : Colors.black87)),
                                const SizedBox(height: 2),
                                Text(time,
                                    style: TextStyle(
                                        fontSize: 8.5,
                                        color: mine
                                            ? Colors.white70
                                            : Brand.textMuted)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          SafeArea(
            child: Container(
              margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: input,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: channel == 2
                            ? 'یادداشت جدید بنویسید…'
                            : 'پیام بنویسید…',
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide:
                              const BorderSide(color: Color(0xFFE0DAD2)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide:
                              const BorderSide(color: Color(0xFFE0DAD2)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _send,
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: const BoxDecoration(
                          color: Brand.navy, shape: BoxShape.circle),
                      child: sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send_rounded,
                              color: Colors.white, size: 19),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
