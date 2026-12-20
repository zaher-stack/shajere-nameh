import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../channels.dart';
import '../chat.dart';
import '../funds.dart';
import '../voting.dart';
import '../privacy.dart';
import '../profile_photos.dart';
import '../notif.dart';
import '../person_pick.dart';
import 'package:file_picker/file_picker.dart';
import 'channel_admin_screen.dart';
import 'channel_sheet.dart';
import '../view_scope.dart';
import 'person_screen.dart';
import '../reminders.dart';
import 'funds_screen.dart';
import '../data.dart';
import '../session.dart';
import '../theme.dart';

class ChatScreen extends StatefulWidget {
  final String? dmPerson;
  const ChatScreen({super.key, this.dmPerson});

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
  String? editingId;
  String? dmWith;
  List<String> myDms = [];
  final recorder = AudioRecorder();
  Timer? timer;

  List<Map<String, String>> chans = [];

  final Map<String, List<Map<String, dynamic>>> _dmMsgs = {};

  Future<void> _loadChannels() async {
    await ChannelRegistry.ensureFresh();
    myDms = await DmStore.list();
    for (final pid in myDms) {
      final key = 'chat_${dmChannelId(Session.myId, pid)}';
      try {
        _dmMsgs[key] = await ChatService.loadLocal(key);
      } catch (_) {}
    }
    final list = <Map<String, String>>[
      {'id': 'public', 'name': 'عمومی طایفه'},
    ];
    if (ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin)) {
      list.add({'id': ChannelRegistry.councilChannelId, 'name': 'شوراها'});
    }
    for (final c in ChannelRegistry.visibleFor(
        Session.myId, Session.isAdmin)) {
      if (c.id == ChannelRegistry.councilChannelId) continue;
      list.add({'id': c.id, 'name': c.name});
    }
    list.add({'id': '__dm__', 'name': 'چت شخصی'});
    if (channel >= list.length) channel = 0;
    chans = list;
  }

  bool get _dmTab =>
      chans.isNotEmpty && chans[channel]['id'] == '__dm__';

  String get _chanId => dmWith != null
      ? dmChannelId(Session.myId, dmWith!)
      : (chans.isEmpty ? 'public' : chans[channel]['id'] ?? 'public');

  String get _chanKey =>
      _chanId == 'local' ? 'local_notes' : 'chat_${_chanId}';

  @override
  void initState() {
    super.initState();
    dmWith = widget.dmPerson;
    _loadChannels().then((_) => _load());
    timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    scroll.dispose();
    recorder.dispose();
    super.dispose();
  }

  Future<void> _sendImage({bool camera = false}) async {
    if (camera) {
      final picked = await ImagePicker()
          .pickImage(source: ImageSource.camera, maxWidth: 1280, imageQuality: 72);
      if (picked != null) await _sendMedia(File(picked.path), 'img');
      return;
    }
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

  Future<void> _sendMedia(File file, String kind, {String? fileName}) async {
    if (sending) return;
    setState(() => sending = true);
    final me = AppData.instance.byId(Session.myId);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = kind == 'img'
        ? 'jpg'
        : kind == 'aud'
            ? 'm4a'
            : (fileName != null && fileName.contains('.')
                ? fileName.split('.').last
                : 'bin');
    final name = fileName == null
        ? '${kind}_${ts}_${Session.myId}.$ext'
        : '${kind}_${ts}_${Session.myId}_$fileName';
    final dest = await ChatService.mediaPath(name);
    await file.copy(dest);
    final payload = <String, dynamic>{
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': me?.displayName ?? 'عضو',
      't': ts,
      'x': input.text.trim().isEmpty
          ? (kind == 'img'
              ? '[تصویر]'
              : kind == 'aud'
                  ? '[پیام صوتی]'
                  : '[فایل]')
          : input.text.trim(),
      if (kind == 'img') 'img': name,
      if (kind == 'aud') 'aud': name,
      if (kind == 'fil') 'fil': name,
      if (kind == 'fil' && fileName != null) 'filn': fileName,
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

  int _otherSeen = 0;
  int _otherActive = 0;

  Future<void> _load({bool silent = false}) async {
    Unread.markRead(_chanId);
    SeenReceipts.post(_chanId);
    // کش محلی، کانال‌ها و همگام‌سازی شبکه هم‌زمان — پیام‌ها خیلی سریع باز شوند
    final localF = (!silent && _chanId != 'local')
        ? ChatService.loadLocal(_chanKey)
        : Future<List<Map<String, dynamic>>>.value(const []);
    final chansF = _loadChannels();
    final Future<List<Map<String, dynamic>>> syncF = _chanId == 'local'
        ? ChatService.loadLocal('local_notes')
        : ChatService.syncLatest(_chanId, _chanKey, 'k');
    final cached = await localF;
    if (mounted && cached.isNotEmpty) {
      setState(() => items = cached);
    }
    await chansF;
    final list = await syncF;
    if (!mounted) return;
    final bg = WidgetsBinding.instance.lifecycleState ==
        AppLifecycleState.paused;
    if (bg && silent) {
      for (final m in list.take(3)) {
        if ('${m['i']}' == Session.myId) continue;
        final toA = '${m['to'] ?? ''}';
        if (toA.isNotEmpty && toA != Session.myId) continue;
        final txt = '${m['x'] ?? ''}';
        await Reminders.notifyNow(
            id: 6000 + (DateTime.now().millisecondsSinceEpoch & 0x7fff),
            title: '${chans.isNotEmpty ? (chans[channel]['name'] ?? 'گفتگو') : 'گفتگو'}',
            body: txt.isEmpty ? 'پیام جدید' : txt);
        break;
      }
    }
    var oSeen = 0, oAct = 0;
    for (final m in list) {
      final who = '${m['i'] ?? m['pid'] ?? ''}';
      if (who == Session.myId) continue;
      final toB = '${m['to'] ?? ''}';
      if (toB.isNotEmpty && toB != Session.myId) continue;
      final t = ((m['t'] ?? 0) as num).toInt();
      if ('${m['ty'] ?? ''}' == 'seen') {
        if (t > oSeen) oSeen = t;
      } else if (t > oAct) {
        oAct = t;
      }
    }
    setState(() {
      items = list.where((m) {
        if ('${m['ty'] ?? ''}' == 'seen') return false;
        final to = '${m['to'] ?? ''}';
        // پیام‌های هدف‌دار (مثل پاسخ/تأیید مدیر) فقط برای گیرنده نمایش داده شوند
        return to.isEmpty || to == Session.myId;
      }).toList();
      _otherSeen = oSeen;
      _otherActive = oAct;
    });
  }

  Future<void> _deleteMsg(Map<String, dynamic> m) async {
    final id = '${m['k'] ?? ''}';
    if (id.isEmpty) return;
    final tomb = Map<String, dynamic>.from(m);
    tomb['dl'] = 1;
    tomb['x'] = '';
    tomb['img'] = '';
    tomb['aud'] = '';
    tomb['fil'] = '';
    tomb['t'] = DateTime.now().millisecondsSinceEpoch;
    if (_chanId == 'local') {
      items = items.map((e) => '${e['k']}' == id ? tomb : e).toList();
      await ChatService.saveLocal('local_notes', items);
    } else {
      await ChatService.post(_chanId, tomb);
    }
    _load();
  }

  Future<void> _editMsg(Map<String, dynamic> m) async {
    setState(() {
      editingId = '${m['k']}';
      input.text = '${m['x'] ?? ''}';
    });
  }

  void _msgActions(Map<String, dynamic> m) {
    final mine = m['i'] == Session.myId;
    final canDel = mine || Session.isAdmin;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mine && '${m['dl'] ?? 0}' != '1')
              ListTile(
                leading: const Icon(Icons.edit_rounded),
                title: const Text('ویرایش پیام'),
                onTap: () {
                  Navigator.pop(ctx);
                  _editMsg(m);
                },
              ),
            if (canDel && '${m['dl'] ?? 0}' != '1')
              ListTile(
                leading:
                    const Icon(Icons.delete_rounded, color: Brand.coral),
                title: const Text('حذف پیام (برای همه)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _deleteMsg(m);
                },
              ),
            ListTile(
              leading: const Icon(Icons.person_rounded),
              title: const Text('مشاهده‌ی پروفایل و نسبت'),
              onTap: () {
                Navigator.pop(ctx);
                final pid = '${m['i'] ?? ''}';
                if (pid.isNotEmpty) {
                  openView(context, PersonScreen(personId: pid));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('کپی متن'),
              onTap: () {
                Navigator.pop(ctx);
                input.text = '${m['x'] ?? ''}';
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendFile() async {
    final res = await FilePicker.platform.pickFiles();
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    final path = f.path;
    if (path == null) return;
    await _sendMedia(File(path), 'fil', fileName: f.name);
  }

  Future<void> _send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    if (editingId != null) {
      final id = editingId!;
      editingId = null;
      setState(() => sending = true);
      final updated = <String, dynamic>{
        'k': id,
        'i': Session.myId,
        'n': AppData.instance.byId(Session.myId)?.displayName ?? 'عضو',
        't': DateTime.now().millisecondsSinceEpoch,
        'x': text,
        'ed': 1,
      };
      input.clear();
      if (_chanId == 'local') {
        items = items.map((e) => '${e['k']}' == id ? updated : e).toList();
        await ChatService.saveLocal('local_notes', items);
      } else {
        await ChatService.post(_chanId, updated);
      await _afterSend();
      }
      if (!mounted) return;
      setState(() => sending = false);
      _load();
      return;
    }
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
    await _afterSend();
    input.clear();
    if (!mounted) return;
    if (ok) {
      // نمایش فوری پیام خودِ کاربر — بدون معطلی بارگذاری کامل
      setState(() {
        sending = false;
        items = [payload, ...items];
      });
      _load(silent: true);
      return;
    }
    setState(() => sending = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('ارسال نشد؛ اتصال اینترنت را بررسی کنید')));
    await _load();
  }

  ChannelDef? get _currentChannelDef {
    final id = _chanId;
    if (id == 'local' || id == 'public' || id.startsWith('b')) return null;
    return ChannelRegistry.channels
        .where((c) => c.id == id)
        .toList()
        .firstOrNull;
  }

  String get _currentKind {
    for (final c in ChannelRegistry.channels) {
      if (c.id == _chanId) return c.kind;
    }
    return 'group';
  }

  void _openDm(String pid) {
    setState(() {
      dmWith = pid;
    });
    _load();
  }

  Future<void> _afterSend() async {
    if (dmWith != null) {
      await DmStore.add(dmWith!);
    }
  }

  bool get _canPost {
    if (dmWith != null) return true;
    final c = _currentChannelDef;
    if (c == null) return true;
    return ChannelRegistry.isPoster(c, Session.myId, Session.isAdmin);
  }

  bool get _unusedPost {
    if (_chanId == 'local' || _chanId == 'public' || _chanId.startsWith('b')) {
      return true;
    }
    final c = ChannelRegistry.channels
        .where((x) => x.id == _chanId)
        .toList();
    if (c.isEmpty) return true;
    final ch = c.first;
    if (ch.kind != 'channel') return true;
    return Session.isAdmin ||
        ch.managerId == Session.myId ||
        ch.councilId == Session.myId;
  }

  Widget _dmChipAdd() {
    return GestureDetector(
      onTap: () async {
        final id = await showPersonPicker(context, title: 'چت شخصی با چه کسی؟');
        if (id != null) _openDm(id);
      },
      child: Container(
        width: 54,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0DAD2))),
        child: const Icon(Icons.add_comment_rounded,
            size: 20, color: Brand.navy),
      ),
    );
  }

  Widget _dmChip(String pid) {
    final p = AppData.instance.byId(pid);
    final name = displayNameFor(
        p ??
            Person(
                id: pid,
                name: pid,
                given: '',
                surnameNow: '',
                surnameAtBirth: '',
                nickname: '',
                gender: '',
                deceased: false,
                fatherId: '',
                motherId: '',
                partnerId: '',
                partnerName: '',
                birthYear: '',
                birthPlace: '',
                bio: '',
                mobile: '',
                address: '',
                profession: ''),
        myId: Session.myId,
        isAdmin: Session.isAdmin);
    return GestureDetector(
      onTap: () => _openDm(pid),
      child: Container(
        width: 118,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
            color: dmWith == pid ? const Color(0xFFEAF4F2) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0DAD2))),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            UserAvatar(pid: pid, name: name, radius: 13),
            const SizedBox(height: 3),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 10, color: Brand.navy)),
          ],
        ),
      ),
    );
  }

  String _dmName(String pid) {
    final p = AppData.instance.byId(pid);
    return displayNameFor(
        p ??
            Person(
                id: pid,
                name: pid,
                given: '',
                surnameNow: '',
                surnameAtBirth: '',
                nickname: '',
                gender: '',
                deceased: false,
                fatherId: '',
                motherId: '',
                partnerId: '',
                partnerName: '',
                birthYear: '',
                birthPlace: '',
                bio: '',
                mobile: '',
                address: '',
                profession: ''),
        myId: Session.myId,
        isAdmin: Session.isAdmin);
  }

  Widget _dmListView() {
    final partners = <String>[];
    for (final pid in myDms) {
      // فقط گفتگوهایی که حداقل یک پیام دارند نمایش داده می‌شوند
      final key = 'chat_${dmChannelId(Session.myId, pid)}';
      final items = _dmMsgs[key] ?? const <Map<String, dynamic>>[];
      if (items.isNotEmpty) partners.add(pid);
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            const Expanded(
                child: Text('چت‌های شخصی',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Brand.navy))),
            TextButton.icon(
              icon: const Icon(Icons.add_comment_rounded, size: 18),
              label: const Text('چت جدید', style: TextStyle(fontSize: 11)),
              onPressed: () async {
                final id =
                    await showPersonPicker(context, title: 'چت شخصی با چه کسی؟');
                if (id != null) _openDm(id);
              },
            ),
          ],
        ),
        if (partners.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
                'هنوز چت شخصی‌ای ندارید. از پروفایل هر شخص «پیام» را بزنید یا «چت جدید» را انتخاب کنید.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Brand.textMuted, height: 1.8)),
          ),
        for (final pid in partners)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading:
                  UserAvatar(pid: pid, name: _dmName(pid), radius: 18),
              title: Text(_dmName(pid),
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.bold)),
              subtitle: Text(_dmPreview(pid),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5)),
              trailing: MuteStore.isMuted(dmChannelId(Session.myId, pid))
                  ? const Icon(Icons.notifications_off_rounded,
                      size: 16, color: Brand.textMuted)
                  : null,
              onTap: () => _openDm(pid),
            ),
          ),
      ],
    );
  }

  String _dmPreview(String pid) {
    final key = 'chat_${dmChannelId(Session.myId, pid)}';
    final items = _dmMsgs[key] ?? const <Map<String, dynamic>>[];
    if (items.isEmpty) return '';
    final m = items.first;
    final x = '${m['x'] ?? ''}';
    return x.isEmpty
        ? ('${m['img'] ?? ''}'.isNotEmpty ? '[تصویر]' : 'پیام جدید')
        : x;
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
                Row(
                  children: [
                    const Icon(Icons.forum_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('گفتگوی خانواده',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold)),
                    ),
                    if (_currentChannelDef != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.settings_rounded,
                            color: Colors.white, size: 20),
                        onPressed: () async {
                          await ChannelSettingsSheet.open(
                              context, _currentChannelDef!);
                          _load();
                        },
                      ),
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
          if (_dmTab && dmWith != null)
            Container(
              color: const Color(0xFFEAF4F2),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    onPressed: () => setState(() => dmWith = null),
                  ),
                  UserAvatar(
                      pid: dmWith!,
                      name: _dmName(dmWith!),
                      radius: 14),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_dmName(dmWith!),
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Brand.navy)),
                        FutureBuilder<int>(
                          future: Presence.lastSeenOf(dmWith!),
                          builder: (ctx, s) => Text(
                              'آخرین بازدید: ${Presence.fmt(s.data ?? 0)}',
                              style: const TextStyle(
                                  fontSize: 9.5, color: Brand.textMuted)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                        MuteStore.isMuted(_chanId)
                            ? Icons.notifications_off_rounded
                            : Icons.notifications_active_rounded,
                        size: 17,
                        color: MuteStore.isMuted(_chanId)
                            ? Brand.textMuted
                            : Brand.teal),
                    onPressed: () async {
                      await MuteStore.toggle(_chanId);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          _channelExtras(),
          if (_dmTab && dmWith == null)
            Expanded(child: _dmListView())
          else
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
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final m = items[i];
                        final mine = m['i'] == Session.myId;
                        final ts = ((m['t'] ?? 0) as num).toInt();
                        final dt = ts > 0
                            ? DateTime.fromMillisecondsSinceEpoch(ts)
                            : null;
                        final time = dt != null
                            ? '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
                            : '';
                        final text = '${m['x'] ?? m['body'] ?? ''}';
                        final sender = '${m['n'] ?? ''}';
                        final isChannelPost = _currentKind == 'channel';
                        final data = AppData.instance;
                        final senderP = data.byId('${m['i'] ?? ''}');
                        bool newDay = true;
                        if (i + 1 < items.length) {
                          final ts2 = ((items[i + 1]['t'] ?? 0) as num).toInt();
                          final dt2 = ts2 > 0
                              ? DateTime.fromMillisecondsSinceEpoch(ts2)
                              : null;
                          newDay = dt == null ||
                              dt2 == null ||
                              dt.year != dt2.year ||
                              dt.month != dt2.month ||
                              dt.day != dt2.day;
                        }
                        return Column(
                          children: [
                            if (newDay)
                              Container(
                                margin:
                                    const EdgeInsets.symmetric(vertical: 8),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(12)),
                                child: Text(
                                  dt == null
                                      ? ''
                                      : '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}',
                                  style: const TextStyle(
                                      fontSize: 10.5, color: Colors.white),
                                ),
                              ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 2),
                              child: GestureDetector(
                                onLongPress: () => _msgActions(m),
                                child: Row(
                                mainAxisAlignment: mine
                                    ? MainAxisAlignment.start
                                    : MainAxisAlignment.end,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (!mine) ...[
                                    UserAvatar(
                                      pid: '${m['i'] ?? ''}',
                                      name: (senderP?.displayName ?? sender),
                                      radius: 14,
                                      onTap: () {
                                        final pid = '${m['i'] ?? ''}';
                                        if (pid.isNotEmpty) {
                                          openView(context,
                                              PersonScreen(personId: pid));
                                        }
                                      },
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(
                                          11, 7, 11, 5),
                                      constraints: BoxConstraints(
                                          maxWidth: MediaQuery.of(context)
                                                  .size
                                                  .width *
                                              0.74),
                                      decoration: BoxDecoration(
                                        color: mine
                                            ? const Color(0xFFEFFDDE)
                                            : Colors.white,
                                        borderRadius: BorderRadius.only(
                                          topLeft: const Radius.circular(14),
                                          topRight: const Radius.circular(14),
                                          bottomLeft: Radius.circular(
                                              mine ? 14 : 4),
                                          bottomRight: Radius.circular(
                                              mine ? 4 : 14),
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                              color:
                                                  Colors.black.withOpacity(0.05),
                                              blurRadius: 3,
                                              offset: const Offset(0, 1)),
                                        ],
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if ('${m['dl'] ?? 0}' == '1')
                                            Text('این پیام حذف شد',
                                                style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontStyle:
                                                        FontStyle.italic,
                                                    color: Colors.grey
                                                        .shade500))
                                          else ...[
                                          if (!mine && sender.isNotEmpty)
                                            GestureDetector(
                                              onTap: () {
                                                final pid = '${m['i'] ?? ''}';
                                                if (pid.isNotEmpty) {
                                                  openView(context,
                                                      PersonScreen(
                                                          personId: pid));
                                                }
                                              },
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.only(bottom: 3),
                                                child: Text(sender,
                                                    style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: Brand.teal
                                                            .withBlue(160))),
                                              ),
                                            ),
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
                                          if ('${m['fil'] ?? ''}'.isNotEmpty) ...[
                                            _FileChip(
                                                name: '${m['fil']}',
                                                url: '${m['aurl'] ?? ''}',
                                                label:
                                                    '${m['filn'] ?? 'فایل'}',
                                                mine: mine),
                                            const SizedBox(height: 4),
                                          ],
                                          if (text.isNotEmpty)
                                            Text(text,
                                                style: const TextStyle(
                                                    fontSize: 14.5,
                                                    height: 1.55,
                                                    color: Color(0xFF1F2226))),
                                          ],
                                          const SizedBox(height: 2),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (mine) ...[
                                                Icon(
                                                    (_otherSeen > 0 &&
                                                            _otherSeen >= ts)
                                                        ? Icons.done_all_rounded
                                                        : (_otherActive >= ts &&
                                                                _otherActive > 0
                                                            ? Icons
                                                                .done_all_rounded
                                                            : Icons.done_rounded),
                                                    size: 13,
                                                    color: (_otherSeen > 0 &&
                                                            _otherSeen >= ts)
                                                        ? const Color(0xFF2E86FF)
                                                        : const Color(0xFF4FAE5A)),
                                                const SizedBox(width: 3),
                                              ],
                                              if ('${m['ed'] ?? 0}' == '1')
                                                const Text('ویرایش‌شده ',
                                                    style: TextStyle(
                                                        fontSize: 9,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: Color(0xFF8A9096))),
                                              Text(time,
                                                  style: const TextStyle(
                                                      fontSize: 9.5,
                                                      color: Color(0xFF8A9096))),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (mine) const SizedBox(width: 22),
                                ],
                              ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          ),
          if (!_canPost)
            Container(
              width: double.infinity,
              color: const Color(0xFFF0EDE7),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: const Text(
                'فقط مدیران کانال می‌توانند پیام بفرستند',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Brand.textMuted),
              ),
            )
          else
            SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 8,
                        offset: const Offset(0, 2)),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: _chanId == 'local'
                              ? 'یادداشت…'
                              : 'پیام…',
                          hintStyle: const TextStyle(
                              fontSize: 14, color: Color(0xFF9AA0A6)),
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 9),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () async {
                        final pick = await showModalBottomSheet<String>(
                          context: context,
                          builder: (ctx) => SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.photo_rounded),
                                  title: const Text('گالری'),
                                  onTap: () => Navigator.pop(ctx, 'img'),
                                ),
                                ListTile(
                                  leading:
                                      const Icon(Icons.photo_camera_rounded),
                                  title: const Text('دوربین'),
                                  onTap: () => Navigator.pop(ctx, 'cam'),
                                ),
                                ListTile(
                                  leading: const Icon(
                                      Icons.insert_drive_file_rounded),
                                  title: const Text('فایل (PDF، سند و…)'),
                                  onTap: () => Navigator.pop(ctx, 'fil'),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (pick == 'img' || pick == 'cam') {
                          await _sendImage(camera: pick == 'cam');
                        } else if (pick == 'fil') {
                          await _sendFile();
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.attach_file_rounded,
                            size: 21, color: Color(0xFF8A9096)),
                      ),
                    ),
                    GestureDetector(
                      onTap: _toggleRecord,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                            recording
                                ? Icons.stop_circle_rounded
                                : Icons.mic_none_rounded,
                            size: 22,
                            color:
                                recording ? Brand.coral : const Color(0xFF8A9096)),
                      ),
                    ),
                    const SizedBox(width: 2),
                    GestureDetector(
                      onTap: _send,
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: const BoxDecoration(
                            color: Brand.navy, shape: BoxShape.circle),
                        child: sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.send_rounded,
                                color: Colors.white, size: 18),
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


class _FileChip extends StatelessWidget {
  final String name;
  final String url;
  final String label;
  final bool mine;
  const _FileChip(
      {required this.name,
      required this.url,
      required this.label,
      required this.mine});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        final path = await ChatService.ensureMedia(name, url);
        if (path == null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('فایل در دسترس نیست (از بین رفته است)')));
          return;
        }
        await Share.shareXFiles([XFile(path)], text: label);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: mine ? Colors.white.withOpacity(0.25) : const Color(0xFFF2F5F8),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file_rounded,
                size: 20, color: mine ? Colors.white : Brand.navy),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      color: mine ? Colors.white : Brand.navy)),
            ),
          ],
        ),
      ),
    );
  }
}
