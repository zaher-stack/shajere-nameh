import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../channels.dart';
import '../chat.dart';
import '../funds.dart';
import '../voting.dart';
import '../privacy.dart';
import 'funds_screen.dart';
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
  bool recording = false;
  final recorder = AudioRecorder();
  Timer? timer;

  List<Map<String, String>> chans = [];

  Future<void> _loadChannels() async {
    await ChannelRegistry.ensureFresh();
    final me = AppData.instance.byId(Session.myId);
    final list = <Map<String, String>>[
      {'id': 'public', 'name': 'عمومی طایفه'},
      {'id': 'b${me?.subClanId ?? 0}', 'name': 'شاخه‌ی من'},
      {'id': 'local', 'name': 'یادداشت‌های من'},
    ];
    if (ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin)) {
      list.add(
          {'id': ChannelRegistry.councilChannelId, 'name': 'شوراها'});
    }
    for (final c in ChannelRegistry.visibleFor(
        Session.myId, Session.isAdmin)) {
      if (c.id == ChannelRegistry.councilChannelId) continue;
      list.add({'id': c.id, 'name': c.name});
    }
    if (channel >= list.length) channel = 0;
    chans = list;
  }

  String get _chanId =>
      chans.isEmpty ? 'public' : chans[channel]['id'] ?? 'public';

  String get _chanKey =>
      _chanId == 'local' ? 'local_notes' : 'chat_${_chanId}';

  @override
  void initState() {
    super.initState();
    _loadChannels().then((_) => _load());
    timer = Timer.periodic(const Duration(seconds: 25), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    scroll.dispose();
    recorder.dispose();
    super.dispose();
  }

  Future<void> _sendImage() async {
    final src = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('انتخاب از گالری'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('گرفتن عکس با دوربین'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    final picked = await ImagePicker().pickImage(
        source: src == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1280,
        imageQuality: 72);
    if (picked == null) return;
    await _sendMedia(File(picked.path), 'img');
  }

  bool _recBusy = false;

  Future<void> _toggleRecord() async {
    if (_recBusy || sending) return;
    _recBusy = true;
    try {
      await _toggleRecordInner();
    } finally {
      _recBusy = false;
    }
  }

  Future<void> _toggleRecordInner() async {
    if (recording) {
      final path = await recorder.stop();
      setState(() => recording = false);
      if (path != null) await _sendMedia(File(path), 'aud');
      return;
    }
    if (!await recorder.hasPermission()) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = await ChatService.mediaPath('aud_${ts}_${Session.myId}.m4a');
    await recorder.start(const RecordConfig(), path: path);
    setState(() => recording = true);
  }

  Future<void> _sendMedia(File file, String kind) async {
    if (sending) return;
    setState(() => sending = true);
    final me = AppData.instance.byId(Session.myId);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = kind == 'img' ? 'jpg' : 'm4a';
    final name = '${kind}_${ts}_${Session.myId}.$ext';
    final dest = await ChatService.mediaPath(name);
    await file.copy(dest);
    final payload = <String, dynamic>{
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': me?.displayName ?? 'عضو',
      't': ts,
      'x': input.text.trim().isEmpty
          ? (kind == 'img' ? '[تصویر]' : '[پیام صوتی]')
          : input.text.trim(),
      if (kind == 'img') 'img': name,
      if (kind == 'aud') 'aud': name,
    };
    input.clear();
    if (_chanId == 'local') {
      items = [payload, ...items];
      await ChatService.saveLocal('local_notes', items);
    } else {
      final bytes = await file.readAsBytes();
      final ok =
          await ChatService.postWithFile(_chanId, payload, bytes, name);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('ارسال نشد؛ اتصال اینترنت را بررسی کنید')));
      }
    }
    if (!mounted) return;
    setState(() => sending = false);
    await _load();
  }

  Future<void> _load({bool silent = false}) async {
    await _loadChannels();
    List<Map<String, dynamic>> list;
    if (_chanId == 'local') {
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
    if (_chanId == 'local') {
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

  Widget _channelExtras() {
    if (_chanId == 'local' || _chanId == 'public' || _chanId.startsWith('b')) {
      return const SizedBox.shrink();
    }
    final data = AppData.instance;
    final ch = ChannelRegistry.channels
        .where((c) => c.id == _chanId)
        .toList();
    final openCh = ChannelRegistry.joinableFor(Session.myId)
        .where((c) => c.id == _chanId)
        .toList();
    if (ch.isEmpty && openCh.isEmpty) return const SizedBox.shrink();
    final c = ch.isNotEmpty ? ch.first : openCh.first;
    final elections =
        VotingRegistry.forChannel(c.id).where((e) => e.status == 'open').toList();
    final reqs = FundRegistry.reqs
        .where((r) =>
            FundRegistry.funds.any((f) =>
                f.id == r.fundId && f.channelIds.contains(c.id)) &&
            FundRegistry.payments.where((p) =>
                p.reqId == r.id && p.payerId == Session.myId).isEmpty)
        .toList();
    final isMember = ChannelRegistry.isMember(c, Session.myId);
    return Container(
      color: const Color(0xFFF4F1EC),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        children: [
          if (!isMember && c.mode == 'open')
            Card(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.group_add_rounded,
                    color: Brand.teal),
                title: Text('به «${c.name}» بپیوندید',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold)),
                trailing: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Brand.teal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6)),
                  onPressed: () async {
                    await ChannelRegistry.join(c, Session.myId);
                    _load();
                  },
                  child: const Text('عضویت', style: TextStyle(fontSize: 11)),
                ),
              ),
            ),
          for (final e in elections)
            Card(
              color: const Color(0xFFFFF6EC),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('🗳 ${e.title}',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final cand in e.candidateIds)
                          ActionChip(
                            label: Text(
                                '${displayNameFor(data.byId(cand) ?? Person(id: cand, name: cand, given: '', surnameNow: '', surnameAtBirth: '', nickname: '', gender: '', deceased: false, fatherId: '', motherId: '', partnerId: '', partnerName: '', birthYear: '', birthPlace: '', bio: '', mobile: '', address: '', profession: ''), myId: Session.myId, isAdmin: Session.isAdmin)} (${e.tally()[cand] ?? 0})',
                                style: const TextStyle(fontSize: 10)),
                            onPressed: isMember
                                ? () async {
                                    await VotingRegistry.vote(
                                        e, Session.myId, cand);
                                    _load();
                                  }
                                : null,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          for (final r in reqs)
            Card(
              color: const Color(0xFFEAF4F2),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.payments_rounded,
                    color: Brand.teal),
                title: Text('💰 ${r.title}',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.bold)),
                subtitle: Text('${r.amount} تومان',
                    style: const TextStyle(fontSize: 10)),
                trailing: const Icon(Icons.chevron_left_rounded, size: 16),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const FundsScreen())),
              ),
            ),
        ],
      ),
    );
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
                SizedBox(
                  height: 30,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < chans.length; i++) ...[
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
                              chans[i]['name'] ?? '',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: channel == i
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color:
                                    channel == i ? Brand.navy : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          _channelExtras(),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _chanId == 'local'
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
                                if ('${m['img'] ?? ''}'.isNotEmpty) ...[
                                  _MediaImage(
                                      name: '${m['img']}',
                                      url: '${m['aurl'] ?? ''}'),
                                  const SizedBox(height: 4),
                                ],
                                if ('${m['aud'] ?? ''}'.isNotEmpty) ...[
                                  _AudioBubble(
                                      name: '${m['aud']}',
                                      url: '${m['aurl'] ?? ''}',
                                      mine: mine),
                                  const SizedBox(height: 4),
                                ],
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
                        hintText: _chanId == 'local'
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
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _sendImage,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: Brand.teal.withOpacity(0.15),
                          shape: BoxShape.circle),
                      child: const Icon(Icons.photo_rounded,
                          color: Brand.teal, size: 20),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _toggleRecord,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: recording
                              ? Brand.coral
                              : Brand.teal.withOpacity(0.15),
                          shape: BoxShape.circle),
                      child: Icon(
                          recording ? Icons.stop_rounded : Icons.mic_rounded,
                          color: recording ? Colors.white : Brand.teal,
                          size: 20),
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


class _MediaImage extends StatelessWidget {
  final String name;
  final String url;
  const _MediaImage({required this.name, required this.url});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: ChatService.ensureMedia(name, url),
      builder: (ctx, snap) {
        final path = snap.data;
        if (path == null) {
          return Container(
            height: 90,
            width: 180,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.black12,
              borderRadius: BorderRadius.circular(10),
            ),
            child: snap.connectionState == ConnectionState.waiting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('تصویر در دسترس نیست',
                    style: TextStyle(fontSize: 10.5)),
          );
        }
        return GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              backgroundColor: Colors.black,
              insetPadding: const EdgeInsets.all(8),
              child: GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: InteractiveViewer(
                  child: Image.file(File(path), fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(File(path),
                height: 160, width: 200, fit: BoxFit.cover),
          ),
        );
      },
    );
  }
}

class _AudioBubble extends StatefulWidget {
  final String name;
  final String url;
  final bool mine;
  const _AudioBubble(
      {required this.name, required this.url, required this.mine});

  @override
  State<_AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends State<_AudioBubble> {
  final player = AudioPlayer();
  bool playing = false;

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (playing) {
      await player.stop();
      setState(() => playing = false);
      return;
    }
    final path = await ChatService.ensureMedia(widget.name, widget.url);
    if (path == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('فایل صوتی در دسترس نیست')));
      }
      return;
    }
    await player.play(DeviceFileSource(path));
    setState(() => playing = true);
    player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _toggle,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(playing ? Icons.pause_circle_rounded : Icons.play_circle_rounded,
              size: 30,
              color: widget.mine ? Colors.white : Brand.teal),
          const SizedBox(width: 6),
          Text(
            playing ? 'در حال پخش…' : 'پیام صوتی',
            style: TextStyle(
                fontSize: 11.5,
                color: widget.mine ? Colors.white : Brand.navy),
          ),
        ],
      ),
    );
  }
}
