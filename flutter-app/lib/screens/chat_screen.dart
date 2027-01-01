import 'dart:async';
import '../i18n.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import '../channels.dart';
import '../chat.dart';
import '../sessions.dart';
import '../chat_transport.dart';
import '../data.dart';
import '../funds.dart';
import '../presence_service.dart';
import '../notif.dart';
import '../person_pick.dart';
import '../privacy.dart';
import '../profile_photos.dart';
import '../reminders.dart';
import '../server_clock.dart';
import '../session.dart';
import '../view_scope.dart';
import '../voting.dart';
import 'channel_admin_screen.dart' deferred as channel_admin_screen;
import 'channel_sheet.dart' deferred as channel_sheet;
import 'funds_screen.dart' deferred as funds_screen;
import 'person_screen.dart';
import 'announcements_screen.dart' deferred as announcements_screen;
import '../call_launcher.dart';
import '../incoming_call.dart';
import '../web_voice_recorder.dart';
import 'telegram_chat_widgets.dart';

/// صفحه‌ی گفتگوی بازطراحی‌شده دقیقاً با گرافیک و امکانات تلگرام
/// با حفظ کامل تمامی قوانین قبلی کانال‌ها، گروه‌ها، شوراها، رأی‌گیری و صندوق‌ها.
class ChatScreen extends StatefulWidget {
  final String? dmPerson;
  const ChatScreen({super.key, this.dmPerson});

  /// نمونه‌های زندهٔ چت (تب + صفحات push‌شده) — آخرینی که ساخته شده دیده‌شدنی است
  static final List<_ChatScreenState> _instances = [];

  /// uid سیگنال‌داده‌شده از دکمه‌های «گفت گو» برای بازکردن DM پس از
  /// رفتن به تب گفتگو. توسط HomeShell._goToChat خیزی و پس از استفاده پاک می‌شود.
  static String? pendingDmUid;

  /// برگشت سیستمی: اول وضعیت‌های داخلی چت (انتخاب/جستجوی درون‌چت/مکالمه)
  /// را یکی‌یکی می‌بندد؛ true یعنی مصرف شد و نباید به خانه رفت.
  static bool consumeBack() =>
      _instances.isEmpty ? false : _instances.last._consumeBack();

  /// برگشت سیستمی برای نمونهٔ مشخصِ روی صفحه (نه لزوماً آخرین ساخته‌شده):
  /// ریشهٔ برنامه فقط از چتی می‌پرسد که واقعاً دیده می‌شود.
  static bool consumeBackFor(Widget w) {
    for (final s in _instances) {
      if (identical(s.widget, w)) return s._consumeBack();
    }
    return consumeBack();
  }

  /// نمونهٔ تب اصلی گفتگو (بدون dmPerson) — برای بازکردن مستقیم از نوتیف و
  /// دکمه‌های «گفت گو»؛ اگر ساخته نشده باشد پاسخ null است.
  static _ChatScreenState? _tabInstance() {
    for (final s in _instances) {
      if (s.widget.dmPerson == null) return s;
    }
    return _instances.isEmpty ? null : _instances.last;
  }

  /// کانالی که باید بلافاصله پس از بارگذاری فهرست چت‌ها باز شود
  /// (دیپ‌لینک نوتیفیکیشن). در initState مصرف می‌شود.
  static String? pendingChannelId;

  /// بازکردن مستقیم یک مکالمه (کانال/گروه/عمومی) — از کلیک روی نوتیفیکیشن.
  static void openChannelDirect(String channelId) {
    if (channelId.isEmpty) return;
    pendingChannelId = channelId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pendingChannelId != channelId) return; // initState خودش مصرفش کرده
      final st = _tabInstance();
      if (st != null && st.mounted) {
        st._openChannelById(channelId);
        pendingChannelId = null;
      }
    });
  }

  /// سابقهٔ «داخل مکالمه بودن» — از نسخهٔ ۱.۱۷.۶ نوار منوی پایین هنگام باز
  /// بودن گفتگو دیگر پنهان نمی‌شود (گزارش کاربر: «باکس منو پایین» دیده
  /// نمی‌شد)؛ این ناتیفایر برای سازگاری باقی مانده و HomeShell دیگر از آن
  /// برای پنهان‌کردن نوار استفاده نمی‌کند.
  static final ValueNotifier<bool> inConversation = ValueNotifier<bool>(false);

  /// ارتفاع واقعی نوار ناوبری پایینِ HomeShell که پس از هر فریم اندازه‌گیری
  /// می‌شود؛ _ImeBottomSpacer هنگام بازشدن کیبورد این ارتفاع را از inset
  /// کیبورد کم می‌کند تا باکس پیام درست روی کیبورد بنشیند و فاصله‌ی خالیِ
  /// معادل ارتفاع نوار بین آن‌ها نیفتد. در صفحه‌ی تمام‌صفحه‌ی چت (خارج از
  /// HomeShell) صفر در نظر گرفته می‌شود.
  static final ValueNotifier<double> bottomBarHeight =
      ValueNotifier<double>(0);

  static void _syncInConversation() {
    final open = _instances.isNotEmpty && _instances.last.activeChatId != null;
    if (inConversation.value != open) {
      inConversation.value = open;
    }
  }

  /// بازکردن مستقیم گفتگوی خصوصی با کاربر `uid` در تب گفتگوی اصلی.
  /// این راه‌انداز برای دکمه‌های «گفت گو» است تا مستقیم و بی‌درنگ وارد
  /// مکالمه شود، به‌جای push یک صفحهٔ ChatScreen جداگانه.
  static void openDmDirect(String uid) {
    final state = _tabInstance();
    if (state != null && state.mounted) {
      state._openDm(uid);
      pendingDmUid = null;
    } else {
      pendingDmUid = uid;
    }
  }

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatEntry {
  final String id;
  final String title;
  final String folder; // 'dm' | 'group' | 'channel' | 'saved'
  final String? dmPeerId;
  final ChannelDef? def;
  final bool joinable;
  final int unread;
  final bool pinned;
  final bool muted;
  String preview; // در پر شدن پیش‌نمایش به‌روز می‌شود
  int lastTs;
  final String draft;
  final bool online;

  _ChatEntry({
    required this.id,
    required this.title,
    required this.folder,
    this.dmPeerId,
    this.def,
    this.joinable = false,
    this.unread = 0,
    this.pinned = false,
    this.muted = false,
    this.preview = '',
    this.lastTs = 0,
    this.draft = '',
    this.online = false,
  });
}

class _ChatScreenState extends State<ChatScreen> {
  Future<void> _openChannelSettings(BuildContext context, ChannelDef def,
      {int initialTab = 0}) async {
    try {
      await channel_sheet.loadLibrary();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(      SnackBar(content: Text(tr('بارگذاری انجام نشد. اتصال اینترنت را بررسی کنید.'))));
      }
      return;
    }
    if (!context.mounted) return;
    await channel_sheet.ChannelSettingsSheet.open(context, def,
        initialTab: initialTab);
  }

  final input = TextEditingController();
  final _hasText = ValueNotifier<bool>(false);
  final listSearchCtrl = TextEditingController();
  final inChatSearchCtrl = TextEditingController();
  final scroll = ScrollController();
  final recorder = AudioRecorder();
  final _webRec = WebVoiceRecorder();

  Timer? _pollTimer;
  Timer? _recTimer;
  Timer? _typingThrottle;
  Timer? _typingExpireTimer;
  Timer? _entriesReloadTimer;
  StreamSubscription<RealtimeEvent>? _wsSub;
  Timer? _blinkTimer;
  final ValueNotifier<bool> _blinkN = ValueNotifier(true);

  Timer? _dotTimer;

  void _syncBlink(RealtimeState st) {
    if (st == RealtimeState.connecting) {
      if (_blinkTimer == null) {
        _blinkTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
          _blinkN.value = !_blinkN.value;
        });
      }
      _dotTimer?.cancel();
      _dotTimer = null;
    } else {
      if (_blinkTimer != null) {
        _blinkTimer!.cancel();
        _blinkTimer = null;
        _blinkN.value = true;
      }
      // در حالت fallback/قطع‌شده، هر ۵ ثانیه چراغ را با وضعیت واقعی
      // فعالیت شبکه (WS یا HTTP موفق اخیر) تازه کن تا دروغ نگوید.
      if (st == RealtimeState.connected) {
        _dotTimer?.cancel();
        _dotTimer = null;
      } else if (_dotTimer == null) {
        _dotTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted) setState(() {});
        });
      }
    }
  }

  String? activeChatId;
  String? dmWith;
  String activeFolder = 'all'; // all | dm | group | channel
  bool showInChatSearch = false;
  bool showScrollBottom = false;
  bool sending = false;
  bool recording = false;
  bool _recBusy = false;
  int _recSec = 0;

  String? editingId;
  Map<String, dynamic>? replyTarget;
  String? pinnedMsgId;
  String? highlightedMsgId;
  final ValueNotifier<String?> typingLabelN = ValueNotifier<String?>(null);

  bool selectMode = false;
  final Set<String> selectedIds = {};

  List<_ChatEntry> entries = [];
  bool _fillingPreviews = false;
  final Set<String> _previewFilled = {};
  List<Map<String, dynamic>> rawItems = []; // تمام پیام‌ها و رویدادها
  List<Map<String, dynamic>> items = []; // پیام‌های فیلترشده برای نمایش
  Map<String, Map<String, Set<String>>> reactionsMap = {}; // msgKey -> emoji -> users
  Map<String, Map<String, String>> pollVotesMap = {}; // pollKey -> user -> optId
  int _otherSeen = 0;
  int _otherActive = 0;
  Set<String> _pinnedChats = {'public'};
  bool _chanReqPending = false;

  @override
  void initState() {
    super.initState();
    ChatScreen._instances.add(this);
    ChatThemeStore.load();
    if (!ProfilePhotos.loaded) {
      unawaited(ProfilePhotos.load().catchError((_) {}));
    }
    ChatThemeStore.darkMode.addListener(_rebuild);
    ChatThemeStore.accent.addListener(_rebuild);
    scroll.addListener(_onScroll);
    input.addListener(_onInputChanged);

    // consum سيگنال DM مانده از openDmDirect (dmPerson صفر باشد).
    if (widget.dmPerson == null && ChatScreen.pendingDmUid != null && ChatScreen.pendingDmUid!.isNotEmpty) {
      final uid = ChatScreen.pendingDmUid!;
      ChatScreen.pendingDmUid = null;
      final peer = AppData.instance.byId(uid);
      final perm = peer == null
          ? const ChatPermission(true)
          : canChatWith(peer, Session.myId, Session.isAdmin);
      if (perm.allowed) {
        dmWith = uid;
        activeChatId = dmChannelId(Session.myId, dmWith!);
        ChatScreen._syncInConversation();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(perm.reason),
            ),
          );
        });
      }
    }

    if (widget.dmPerson != null && widget.dmPerson!.isNotEmpty) {
      final peer = AppData.instance.byId(widget.dmPerson!);
      final perm = peer == null
          ? const ChatPermission(true)
          : canChatWith(peer, Session.myId, Session.isAdmin);
      if (perm.allowed) {
        dmWith = widget.dmPerson;
        activeChatId = dmChannelId(Session.myId, dmWith!);
        ChatScreen._syncInConversation();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(perm.reason),
            ),
          );
        });
      }
    }

    _initRealtime();
    _loadEntries().then((_) async {
      // دیپ‌لینک نوتیفیکیشن: اگر کانال مشخصی در انتظار بازشدن است اول همان.
      if (ChatScreen.pendingChannelId != null &&
          ChatScreen.pendingChannelId!.isNotEmpty) {
        final chId = ChatScreen.pendingChannelId!;
        ChatScreen.pendingChannelId = null;
        await _openChannelById(chId);
        return;
      }
      if (activeChatId != null) {
        _loadConversation(activeChatId!);
      } else if (mounted && MediaQuery.sizeOf(context).width >= 840 && entries.isNotEmpty) {
        _openEntry(entries.first);
      }
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!WsChatTransport.instance.isConnected) {
        _loadEntries(silent: true);
        if (activeChatId != null) {
          _loadConversation(activeChatId!, silent: true);
        }
      }
    });
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (!scroll.hasClients) return;
    final far = scroll.offset > 180;
    if (far != showScrollBottom && mounted) {
      setState(() => showScrollBottom = far);
    }
  }

  void _onInputChanged() {
    final nowHas = input.text.trim().isNotEmpty;
    if (_hasText.value != nowHas) _hasText.value = nowHas;
    final cid = activeChatId;
    if (cid == null || cid == 'local') return;
    if (nowHas && (_typingThrottle == null || !_typingThrottle!.isActive)) {
      _typingThrottle = Timer(const Duration(seconds: 3), () {});
      final name = AppData.instance.byId(Session.myId)?.displayName ?? tr('عضو');
      WsChatTransport.instance.sendTyping(cid, name, recording: recording);
    }
  }

  Future<void> _initRealtime() async {
    await WsChatTransport.instance.ensureConnected(Session.myId);
    _wsSub = WsChatTransport.instance.events.listen((ev) async {
      if (!mounted) return;
      if (ev.type == 'typing' && ev.channel == activeChatId) {
        if ('${ev.data['uid'] ?? ''}' == Session.myId) return;
        final name = '${ev.data['name'] ?? 'کاربر'}';
        final rec = ev.data['rec'] == true;
        typingLabelN.value =
            rec ? trf('{0} در حال ضبط صدا…', [name]) : trf('{0} در حال نوشتن…', [name]);
        _typingExpireTimer?.cancel();
        _typingExpireTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) typingLabelN.value = null;
        });
        return;
      }
      if (ev.type == 'read' && ev.channel == activeChatId) {
        if ('${ev.data['uid'] ?? ''}' != Session.myId && ev.ts > _otherSeen) {
          setState(() => _otherSeen = ev.ts);
        }
        return;
      }
      if (ev.type == 'delete') {
        // حذف کامل از همه جا: فهرست باز، کش محلی کانال و پیش‌نمایش‌ها
        final id = '${ev.data['id'] ?? ''}';
        if (id.isNotEmpty) {
          final key =
              ev.channel == 'local' ? 'local_notes' : 'chat_${ev.channel}';
          final msgs = await ChatService.loadLocal(key);
          await ChatService.saveLocal(
              key,
              msgs
                  .where((e) =>
                      '${e['k']}' != id && '${e['dl'] ?? 0}' != '1')
                  .toList());
          if (ev.channel == activeChatId && mounted) {
            setState(() =>
                items = items.where((e) => '${e['k']}' != id).toList());
          }
          _scheduleEntriesReload();
        }
        return;
      }
      if (ev.type == 'message') {
        final key = ev.channel == 'local' ? 'local_notes' : 'chat_${ev.channel}';
        final merged = await ChatService.mergeAndSaveLocal(key, 'k', [ev.data]);
        if (ev.channel == activeChatId) {
          _applyRawItems(merged);
          Unread.markRead(ev.channel);
        }
        _scheduleEntriesReload();
      }
    });
  }

  void _scheduleEntriesReload() {
    _entriesReloadTimer?.cancel();
    _entriesReloadTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadEntries(silent: true);
    });
  }

  @override
  void dispose() {
    NotifService.activeChannel = null;
    ChatScreen._instances.remove(this);
    ChatScreen._syncInConversation();
    _pollTimer?.cancel();
    _recTimer?.cancel();
    _typingThrottle?.cancel();
    _typingExpireTimer?.cancel();
    _entriesReloadTimer?.cancel();
    _blinkTimer?.cancel();
    _wsSub?.cancel();
    _blinkN.dispose();
    typingLabelN.dispose();
    ChatThemeStore.darkMode.removeListener(_rebuild);
    ChatThemeStore.accent.removeListener(_rebuild);
    input.dispose();
    _hasText.dispose();
    listSearchCtrl.dispose();
    inChatSearchCtrl.dispose();
    scroll.dispose();
    recorder.dispose();
    _webRec.dispose();
    super.dispose();
  }

  String _personName(String pid) {
    final p = AppData.instance.byId(pid);
    if (p == null) return pid;
    return displayNameFor(p, myId: Session.myId, isAdmin: Session.isAdmin);
  }

  String _previewOf(Map<String, dynamic>? m) {
    if (m == null) return '';
    if ('${m['dl'] ?? 0}' == '1') return ''; // بدون هیچ اثری از پیام حذف‌شده
    if ('${m['ty'] ?? ''}' == 'call_log') {
      final isVid = '${m['callMode'] ?? ''}' == 'video';
      final st = '${m['callState'] ?? 'answered'}';
      final dur = ((m['dur'] ?? 0) as num).toInt();
      if (st == 'missed') return isVid ? tr('تماس تصویری بی‌پاسخ') : tr('تماس صوتی بی‌پاسخ');
      if (st == 'rejected') return isVid ? tr('تماس تصویری رد شده') : tr('تماس صوتی رد شده');
      return '${isVid ? 'تماس تصویری' : 'تماس صوتی'} (${formatCallDurationFa(dur)})';
    }
    if ('${m['img'] ?? ''}'.isNotEmpty) return tr('🖼 تصویر');
    if ('${m['aud'] ?? ''}'.isNotEmpty) return tr('🎙 پیام صوتی');
    if ('${m['fil'] ?? ''}'.isNotEmpty) return '📎 ${m['filn'] ?? 'فایل'}';
    if (m['poll'] is Map) return '📊 ${(m['poll'] as Map)['q'] ?? 'نظرسنجی'}';
    final x = '${m['x'] ?? m['body'] ?? ''}'.replaceAll('**', '').replaceAll('||', '');
    return x.isEmpty ? tr('پیام جدید') : x;
  }

  Future<void> _loadEntries({
    bool silent = false,
    bool skipNetworkRefresh = false,
  }) async {
    _previewFilled.clear();
    // نمایش فوری از کش محلی (SQLite/IndexedDB) بدون مسدود کردن صفحه روی شبکه
    await ChannelRegistry.loadCachedIfEmpty();
    if (!Session.isAdmin &&
        Session.myId.isNotEmpty &&
        !ChannelRegistry.hasFamilyCouncilChannel(Session.myId)) {
      try {
        _chanReqPending = await ChannelRequestStore.hasPendingFor(Session.myId);
      } catch (_) {}
    } else {
      _chanReqPending = false;
    }
    _pinnedChats = await ChatPinStore.pinnedChats();
    final dms = await DmStore.list();
    final list = <_ChatEntry>[];

    Future<_ChatEntry> buildEntry({
      required String id,
      required String title,
      required String folder,
      String? peer,
      ChannelDef? def,
      bool joinable = false,
    }) async {
      final key = id == 'local' ? 'local_notes' : 'chat_$id';
      final msgs = await ChatService.loadLocal(key);
      Map<String, dynamic>? last;
      for (final m in msgs) {
        final ty = '${m['ty'] ?? ''}';
        if (ty.isNotEmpty && ty != 'msg') continue;
        if ('${m['dl'] ?? 0}' == '1') continue; // اثری در پیش‌نمایش از پیام حذف‌شده نماند
        final to = '${m['to'] ?? ''}';
        if (to.isNotEmpty && to != Session.myId) continue;
        last = m;
        break;
      }
      final unread = id == 'local' || id == activeChatId ? 0 : await Unread.forChannel(id);
      final draft = await DraftStore.getDraft(id);
      return _ChatEntry(
        id: id,
        title: title,
        folder: folder,
        dmPeerId: peer,
        def: def,
        joinable: joinable,
        unread: unread,
        pinned: _pinnedChats.contains(id),
        muted: MuteStore.isMuted(id),
        preview: last == null ? '' : _previewOf(last),
        lastTs: last == null ? 0 : ((last['t'] ?? 0) as num).toInt(),
        draft: draft,
      );
    }

    // اجرای موازی بارگذاری همهٔ گفتگوها به‌جای خواندن ترتیبی از دیسک
    final specs = <({String id, String title, String folder, String? peer, ChannelDef? def, bool joinable})>[
      (id: 'public', title: tr('عمومی طایفه'), folder: 'group', peer: null, def: null, joinable: false),
    ];

    if (ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin)) {
      specs.add((
        id: ChannelRegistry.councilChannelId,
        title: tr('شوراها'),
        folder: 'channel',
        peer: null,
        def: ChannelRegistry.councilChannel(),
        joinable: false,
      ));
    }

    final addedIds = <String>{'public', ChannelRegistry.councilChannelId};
    for (final c in ChannelRegistry.visibleFor(Session.myId, Session.isAdmin)) {
      if (!addedIds.add(c.id)) continue;
      specs.add((
        id: c.id,
        title: c.name,
        folder: c.kind == 'channel' ? 'channel' : 'group',
        peer: null,
        def: c,
        joinable: false,
      ));
    }

    for (final c in ChannelRegistry.joinableFor(Session.myId)) {
      if (!addedIds.add(c.id)) continue;
      specs.add((
        id: c.id,
        title: c.name,
        folder: c.kind == 'channel' ? 'channel' : 'group',
        peer: null,
        def: c,
        joinable: true,
      ));
    }

    for (final pid in dms) {
      final cid = dmChannelId(Session.myId, pid);
      if (!addedIds.add(cid)) continue;
      specs.add((
        id: cid,
        title: _personName(pid),
        folder: 'dm',
        peer: pid,
        def: null,
        joinable: false,
      ));
    }

    specs.add((id: 'local', title: tr('پیام‌های ذخیره‌شده'), folder: 'saved', peer: null, def: null, joinable: false));

    list.addAll(await Future.wait(specs.map((s) => buildEntry(
          id: s.id,
          title: s.title,
          folder: s.folder,
          peer: s.peer,
          def: s.def,
          joinable: s.joinable,
        ))));

    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.lastTs.compareTo(a.lastTs);
    });

    if (mounted) {
      setState(() => entries = list);
      _fillEmptyPreviews();
    }

    // همگام‌سازی کانال‌ها در پس‌زمینه تا هیچ‌گاه اولین بازکردن تب گفتگو خالی نماند
    if (!skipNetworkRefresh) {
      final beforeSig = ChannelRegistry.channels
          .map((c) => '${c.id}:${c.t}:${c.deleted}')
          .join('|');
      unawaited(ChannelRegistry.ensureFresh().then((_) {
        if (!mounted) return;
        final afterSig = ChannelRegistry.channels
            .map((c) => '${c.id}:${c.t}:${c.deleted}')
            .join('|');
        if (afterSig != beforeSig) {
          _loadEntries(silent: true, skipNetworkRefresh: true);
        }
      }).catchError((_) {}));
    }

    // اشتراک خودکار همهٔ گفتگوهای شناخته‌شده → دریافت لحظه‌ای پیام ورودی
    // بدون نیاز به باز کردن هر چت (subscribe idempotent است)
    try {
      for (final e in list) {
        if (e.id == 'local' || e.joinable) continue;
        WsChatTransport.instance.subscribe(e.id);
      }
    } catch (_) {}
  }

  /// جدیدترین پیامِ متعلق به خودم (برای پیش‌نمایش لیست گفتگو)
  Map<String, dynamic>? _newestForMe(List<Map<String, dynamic>> msgs) {
    Map<String, dynamic>? best;
    var bestT = -1;
    for (final m in msgs) {
      final ty = '${m['ty'] ?? ''}';
      if (ty.isNotEmpty && ty != 'msg') continue;
      final to = '${m['to'] ?? ''}';
      if (to.isNotEmpty && to != Session.myId) continue;
      final t = ((m['t'] ?? 0) as num).toInt();
      if (t > bestT) {
        bestT = t;
        best = m;
      }
    }
    return best;
  }

  /// همگام‌سازی سبک پیش‌نمایش: گفتگوهایی که هنوز باز نشده‌اند و متن «بدون پیام»
  /// نشان می‌دهند، یک‌بار آخرین پیام را از سرور/ntfy می‌گیرند و فقط همان را ذخیره می‌کنند.
  Future<void> _fillEmptyPreviews() async {
    if (_fillingPreviews || !mounted) return;
    _fillingPreviews = true;
    try {
      final targets = entries
          .where((e) =>
              e.preview.isEmpty &&
              !e.joinable &&
              e.id != 'local' &&
              !_previewFilled.contains(e.id))
          .toList();
      for (final e in targets) {
        if (!mounted) return;
        _previewFilled.add(e.id);
        // یک درخواست به‌جای دو poll پشت‌سرهم (۲۴ ساعته + ۳۰ روزه)
        final last = _newestForMe(
            await ChatService.syncLatest(e.id, 'chat_${e.id}', 'k'));
        if (last != null && mounted) {
          await ChatService.mergeAndSaveLocal('chat_${e.id}', 'k', [last]);
          if (!mounted) return;
          setState(() {
            e.preview = _previewOf(last);
            e.lastTs = ((last['t'] ?? 0) as num).toInt();
            entries.sort((a, b) {
              if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
              return b.lastTs.compareTo(a.lastTs);
            });
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } finally {
      _fillingPreviews = false;
    }
  }

  _ChatEntry? get _activeEntry {
    if (activeChatId == null) return null;
    for (final e in entries) {
      if (e.id == activeChatId) return e;
    }
    return null;
  }

  ChannelDef? get _currentDef {
    final id = activeChatId;
    if (id == null || id == 'local' || id == 'public') return null;
    return ChannelRegistry.byId(id);
  }

  bool get _canPost {
    if (dmWith != null || activeChatId == 'local' || activeChatId == 'public') {
      return true;
    }
    final c = _currentDef;
    if (c == null) return true;
    return ChannelRegistry.isPoster(c, Session.myId, Session.isAdmin);
  }

  /// مصرف برگشت سیستمی توسط ریشهٔ برنامه (main.dart) — یک گام به عقب
  bool _consumeBack() {
    if (selectMode) {
      setState(() {
        selectMode = false;
        selectedIds.clear();
      });
      return true;
    }
    if (showInChatSearch) {
      setState(() => showInChatSearch = false);
      return true;
    }
    if (activeChatId != null) {
      final cid = activeChatId!;
      final txt = input.text;
      unawaited(DraftStore.setDraft(cid, txt));
      if (widget.dmPerson != null) {
        // این نمونه به‌صورت صفحهٔ جداگانه روی صفحهٔ قبلی push شده (مثلاً
        // DM بازشده از داخل کانال): یک برگشت باید کل صفحه را ببندد تا
        // کاربر دقیقاً به همان صفحهٔ قبلی برگردد، نه فهرست چت‌ها.
        backView(context);
        return true;
      }
      // همان منطق دکمهٔ فلش هدر مکالمه: ذخیرهٔ پیش‌نویس، بستن مکالمه، رفرش فهرست
      setState(() => activeChatId = null);
      ChatScreen._syncInConversation();
      _loadEntries(silent: true);
      return true;
    }
    return false;
  }

  /// بازکردن مکالمه با شناسهٔ کانال (از دیپ‌لینک نوتیفیکیشن) — اگر در فهرست
  /// بارگذاری‌شده نباشد، فهرست تازه خوانده و دوباره تلاش می‌شود.
  Future<void> _openChannelById(String channelId) async {
    if (!mounted) return;
    for (final e in entries) {
      if (e.id == channelId) {
        await _openEntry(e);
        return;
      }
    }
    await _loadEntries(silent: true);
    if (!mounted) return;
    for (final e in entries) {
      if (e.id == channelId) {
        await _openEntry(e);
        return;
      }
    }
  }

  /// تپ روی نام/عکس فرستندهٔ پیام:
  /// داخل چت خصوصی ← صفحهٔ پروفایل او؛ داخل گروه/کانال ← چت خصوصی با او
  /// (به‌صورت صفحهٔ push‌شده روی همین صفحه تا برگشت دقیقاً به اینجا بیاید).
  void _onSenderTap(Map<String, dynamic> m) {
    final pid = '${m['i'] ?? ''}';
    if (pid.isEmpty || pid == Session.myId) return;
    if (dmWith != null) {
      openView(context, PersonScreen(personId: pid));
      return;
    }
    final peer = AppData.instance.byId(pid);
    if (peer == null) return;
    final perm = canChatWith(peer, Session.myId, Session.isAdmin);
    if (!perm.allowed) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(perm.reason),
      ));
      return;
    }
    openView(context, ChatScreen(dmPerson: pid));
  }

  Future<void> _openEntry(_ChatEntry e) async {
    if (e.dmPeerId != null && e.dmPeerId!.isNotEmpty) {
      final peer = AppData.instance.byId(e.dmPeerId!);
      if (peer != null) {
        final perm = canChatWith(peer, Session.myId, Session.isAdmin);
        if (!perm.allowed) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 5),
                content: Text(perm.reason),
              ),
            );
          }
          return;
        }
      }
    }
    if (activeChatId != null && activeChatId != e.id) {
      await DraftStore.setDraft(activeChatId!, input.text);
      WsChatTransport.instance.unsubscribe(activeChatId!);
    }
    setState(() {
      activeChatId = e.id;
      dmWith = e.dmPeerId;
      replyTarget = null;
      editingId = null;
      typingLabelN.value = null;
      showInChatSearch = false;
      inChatSearchCtrl.clear();
      selectMode = false;
      selectedIds.clear();
    });
    ChatScreen._syncInConversation();
    final draft = await DraftStore.getDraft(e.id);
    input.text = draft;
    pinnedMsgId = await ChatPinStore.pinnedMessageId(e.id);
    WsChatTransport.instance.subscribe(e.id);
    await _loadConversation(e.id);
    _loadEntries(silent: true);
  }

  /// بازکردن مستقیم گفتگوی خصوصی با کاربر `uid` — از
  /// ChatScreen.openDmDirect (دکمه «گفت گو») استفاده می‌شود.
  Future<void> _openDm(String uid) async {
    final peer = AppData.instance.byId(uid);
    if (peer != null) {
      final perm = canChatWith(peer, Session.myId, Session.isAdmin);
      if (!perm.allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 5),
              content: Text(perm.reason),
            ),
          );
        }
        return;
      }
    }
    final cid = dmChannelId(Session.myId, uid);
    if (activeChatId != null && activeChatId != cid) {
      await DraftStore.setDraft(activeChatId!, input.text);
      WsChatTransport.instance.unsubscribe(activeChatId!);
    }
    setState(() {
      activeChatId = cid;
      dmWith = uid;
      replyTarget = null;
      editingId = null;
      typingLabelN.value = null;
      showInChatSearch = false;
      inChatSearchCtrl.clear();
      selectMode = false;
      selectedIds.clear();
    });
    ChatScreen._syncInConversation();
    final draft = await DraftStore.getDraft(cid);
    input.text = draft;
    pinnedMsgId = await ChatPinStore.pinnedMessageId(cid);
    WsChatTransport.instance.subscribe(cid);
    await _loadConversation(cid);
    _loadEntries(silent: true);
  }

  Future<void> _loadConversation(String cid, {bool silent = false}) async {
    NotifService.activeChannel = cid;
    // مکالمه دیده شد: اعلان انباشتهٔ همین گفتگو پاک شود.
    NotifService.clearForChannel(cid);
    final key = cid == 'local' ? 'local_notes' : 'chat_$cid';
    Unread.markRead(cid);
    SeenReceipts.post(cid);
    if (WsChatTransport.instance.isConnected) {
      WsChatTransport.instance.sendRead(cid, DateTime.now().millisecondsSinceEpoch);
    }

    if (!silent && cid != 'local') {
      final cached = await ChatService.loadLocal(key);
      if (mounted && cached.isNotEmpty && activeChatId == cid) {
        _applyRawItems(cached);
      }
    }

    final list = cid == 'local'
        ? await ChatService.loadLocal('local_notes')
        : await ChatService.syncLatest(cid, key, 'k');

    if (!mounted || activeChatId != cid) return;

    // اعلان پس‌زمینه برای پیام جدید
    final bg = WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;
    if (bg && silent && !MuteStore.isMuted(cid)) {
      for (final m in list.take(2)) {
        if ('${m['i']}' == Session.myId) continue;
        final ty = '${m['ty'] ?? ''}';
        if (ty.isNotEmpty && ty != 'msg') continue;
        final to = '${m['to'] ?? ''}';
        if (to.isNotEmpty && to != Session.myId) continue;
        await Reminders.notifyNow(
          id: 6000 + (DateTime.now().millisecondsSinceEpoch & 0x7fff),
          title: _activeEntry?.title ?? tr('گفتگو'),
          body: _previewOf(m),
        );
        break;
      }
    }

    _applyRawItems(list);

    // پیام‌های صف خروجی (ارسال‌شده در حالت آفلاین) در فهرست سرور/کش
    // نیستند؛ بدون این ادغام، هر بارگذاری مجدد — مثل تایمر ۱۵ ثانیه‌ای
    // هنگام قطع اتصال — آن‌ها را از رابط حذف می‌کرد، هرچند در صف پایدار
    // مانده بودند و پس از وصل‌شدن ارسال می‌شدند.
    final outbox = await OutboxQueue.load();
    if (!mounted || activeChatId != cid || outbox.isEmpty) return;
    final seenKeys = items.map((m) => '${m['k'] ?? ''}').toSet();
    final extras = <Map<String, dynamic>>[];
    for (final e in outbox) {
      if ('${e['ch'] ?? ''}' != cid) continue;
      final p = e['p'] is Map
          ? Map<String, dynamic>.from(e['p'] as Map)
          : null;
      if (p == null) continue;
      final k = '${p['k'] ?? ''}';
      if (k.isEmpty || seenKeys.contains(k)) continue;
      extras.add({
        ...p,
        if ('${e['st'] ?? ''}' == 'failed') '_failed': true else '_queued': true,
      });
    }
    if (extras.isEmpty) return;
    extras.sort(
        (a, b) => ((b['t'] ?? 0) as num).compareTo((a['t'] ?? 0) as num));
    if (mounted && activeChatId == cid) {
      setState(() => items = [...extras, ...items]);
    }
  }

  void _applyRawItems(List<Map<String, dynamic>> list) {
    rawItems = list;
    var oSeen = 0, oAct = 0;
    final rx = <String, Map<String, Set<String>>>{};
    final rxLastState = <String, Map<String, dynamic>>{}; // key -> {on, em, target, i, t}
    final pv = <String, Map<String, String>>{}; // pollKey -> user -> opt
    String? latestPin;
    var latestPinTs = 0;

    for (final m in list) {
      final ty = '${m['ty'] ?? ''}';
      final who = '${m['i'] ?? m['pid'] ?? ''}';
      final t = ((m['t'] ?? 0) as num).toInt();

      if (ty == 'seen') {
        if (who != Session.myId && t > oSeen) oSeen = t;
        continue;
      }
      if (ty == 'react') {
        final target = '${m['target'] ?? ''}';
        final em = '${m['em'] ?? ''}';
        final stateKey = '$target|$em|$who';
        final prev = rxLastState[stateKey];
        if (prev == null || t >= ((prev['t'] ?? 0) as num).toInt()) {
          rxLastState[stateKey] = m;
        }
        continue;
      }
      if (ty == 'pvote') {
        final target = '${m['target'] ?? ''}';
        final opt = '${m['opt'] ?? ''}';
        if (target.isNotEmpty && who.isNotEmpty) {
          pv.putIfAbsent(target, () => {})[who] = opt;
        }
        continue;
      }
      if (ty == 'pin') {
        if (t >= latestPinTs) {
          latestPinTs = t;
          latestPin = '${m['target'] ?? ''}'.isEmpty ? null : '${m['target']}';
        }
        continue;
      }
      if (who != Session.myId && t > oAct) oAct = t;
    }

    for (final m in rxLastState.values) {
      if ('${m['on'] ?? 0}' == '1') {
        final target = '${m['target'] ?? ''}';
        final em = '${m['em'] ?? ''}';
        final who = '${m['i'] ?? ''}';
        rx.putIfAbsent(target, () => {}).putIfAbsent(em, () => {}).add(who);
      }
    }

    final visible = list.where((m) {
      final ty = '${m['ty'] ?? ''}';
      if (ty.isNotEmpty && ty != 'msg') return false;
      if ('${m['dl'] ?? 0}' == '1') return false; // پیام حذف‌شده هرگز دیده نمی‌شود
      final to = '${m['to'] ?? ''}';
      return to.isEmpty || to == Session.myId;
    }).toList();

    setState(() {
      items = visible;
      reactionsMap = rx;
      pollVotesMap = pv;
      _otherSeen = oSeen;
      _otherActive = oAct;
      if (latestPinTs > 0) pinnedMsgId = latestPin;
    });
  }

  // ===== ارسال پیام، فایل، عکس، صوت و نظرسنجی =====
  Future<void> _sendText() async {
    final cid = activeChatId;
    final text = input.text.trim();
    if (cid == null || text.isEmpty || sending) return;

    final meName = AppData.instance.byId(Session.myId)?.displayName ?? tr('عضو');
    final ts = DateTime.now().millisecondsSinceEpoch;

    // ویرایش پیام قبلی
    if (editingId != null) {
      final id = editingId!;
      setState(() {
        editingId = null;
        sending = true;
      });
      final updated = <String, dynamic>{
        'k': id,
        'i': Session.myId,
        'n': meName,
        't': ts,
        'x': text,
        'ed': 1,
      };
      input.clear();
      await DraftStore.setDraft(cid, '');
      if (cid == 'local') {
        items = items.map((e) => '${e['k']}' == id ? updated : e).toList();
        await ChatService.saveLocal('local_notes', items);
      } else {
        final editRes =
            await ChatService.postOrQueuePersisted(cid, updated);
        if (editRes.persistFailed && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('صف ارسال پر است؛ ویرایش ذخیره نشد. دوباره تلاش کنید.')),
          ));
        }
        if (dmWith != null) await DmStore.add(dmWith!);
      }
      if (mounted) {
        setState(() => sending = false);
        _loadConversation(cid, silent: true);
      }
      return;
    }

    final payload = <String, dynamic>{
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': meName,
      't': ts,
      'x': text,
      '_pending': cid != 'local',
      if (replyTarget != null) ...{
        'rp': '${replyTarget!['k'] ?? ''}',
        'rpn': '${replyTarget!['n'] ?? ''}',
        'rpx': _previewOf(replyTarget),
      },
    };

    final sendPayload =
        Map<String, dynamic>.from(payload)..remove('_pending');

    if (cid == 'local') {
      input.clear();
      _hasText.value = false;
      setState(() {
        replyTarget = null;
        payload.remove('_pending');
        items = [payload, ...items];
      });
      unawaited(DraftStore.setDraft(cid, ''));
      unawaited(ChatService.saveLocal('local_notes', items));
      return;
    }

    // Persist-before-send: اول ذخیرهٔ پایدار در Outbox؛ فقط اگر ذخیره شد
    // ورودی پاک و پیام در رابط نشان داده می‌شود. اگر صف پر بود متن کاربر
    // در کادر می‌ماند تا دوباره تلاش کند و هیچ پیامی بی‌صدا گم نمی‌شود.
    final queueUid = await ChatService.persistForSend(cid, sendPayload);
    if (queueUid == '') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            tr('صف ارسال پر است؛ پیام شما حفظ نشد و در کادر نوشته باقی ماند.')),
      ));
      return;
    }
    input.clear();
    _hasText.value = false;
    setState(() {
      replyTarget = null;
      items = [payload, ...items];
    });
    unawaited(DraftStore.setDraft(cid, ''));

    final res = await ChatService.deliverAfterPersisted(cid, sendPayload,
        queueUid: queueUid);
    final sendErr = res.errorCode;
    if (dmWith != null && !res.permanentlyFailed) {
      unawaited(DmStore.add(dmWith!));
    }
    if (!mounted) return;
    setState(() {
      payload.remove('_pending');
      if (res.retryPending) payload['_queued'] = true;
      if (res.permanentlyFailed) payload['_failed'] = true;
    });
    if (!res.confirmed) {
      final msg = switch (sendErr) {
        'not_mahram' || 'mahram_only' || 'chat_restricted_mahram' =>
          tr('ارسال پیام مجاز نیست (محدودیت چت محارم)'),
        'chat_restricted_degree' =>
          tr('ارسال پیام مجاز نیست (محدودیت درجه فامیلی)'),
        'female_closed' => tr('گفتگوی خصوصی برای این پروفایل بسته است'),
        'forbidden_channel' || 'forbidden_private_dm' =>
          tr('دسترسی ارسال در این گفتگو مجاز نیست'),
        'bad_body' => tr('قالب پیام نامعتبر است؛ لطفاً دوباره تلاش کنید'),
        '' => WsChatTransport.instance.isConnected
            ? tr('سرور پاسخ نداد؛ پیام در صف ذخیره شد و دوباره ارسال می‌شود')
            : tr('آفلاین: پیام در صف ذخیره شد و با اتصال اینترنت ارسال می‌شود'),
        _ => trf('ارسال پیام توسط سرور رد شد ({0})', [sendErr]),
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
    _loadEntries(silent: true);
  }

  Future<void> _sendMedia(List<int> bytes, String kind,
      {String? fileName, int durationSec = 0, String? forcedExt}) async {
    final cid = activeChatId;
    if (cid == null || sending) return;
    setState(() => sending = true);
    final me = AppData.instance.byId(Session.myId);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = forcedExt != null && forcedExt.isNotEmpty
        ? forcedExt
        : (kind == 'img'
            ? 'jpg'
            : kind == 'aud'
                ? 'm4a'
                : (fileName != null && fileName.contains('.')
                    ? fileName.split('.').last
                    : 'bin'));
    final name = fileName == null
        ? '${kind}_${ts}_${Session.myId}.$ext'
        : '${kind}_${ts}_${Session.myId}_$fileName';
    if (!kIsWeb) {
      final dest = await ChatService.mediaPath(name);
      await File(dest).writeAsBytes(bytes);
    }
    final payload = <String, dynamic>{
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': me?.displayName ?? tr('عضو'),
      't': ts,
      'x': input.text.trim(),
      if (kind == 'img') 'img': name,
      if (kind == 'aud') 'aud': name,
      if (kind == 'aud' && durationSec > 0) 'dur': durationSec,
      if (kind == 'fil') 'fil': name,
      if (kind == 'fil' && fileName != null) 'filn': fileName,
      if (replyTarget != null) ...{
        'rp': '${replyTarget!['k'] ?? ''}',
        'rpn': '${replyTarget!['n'] ?? ''}',
        'rpx': _previewOf(replyTarget),
      },
    };
    input.clear();
    replyTarget = null;
    if (cid == 'local') {
      items = [payload, ...items];
      await ChatService.saveLocal('local_notes', items);
    } else {
      // ذخیره bytes محلی برای ریپلی صوت/رسانه در وب و محلی (fresh messages)
      ChatService.rememberLocalMediaBytes(name, bytes);
      final ok = await ChatService.postWithFile(cid, payload, bytes, name);
      if (dmWith != null) await DmStore.add(dmWith!);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('ارسال نشد؛ اتصال اینترنت را بررسی کنید'))),
        );
      }
    }
    if (!mounted) return;
    setState(() => sending = false);
    await _loadConversation(cid, silent: true);
    _loadEntries(silent: true);
  }

  Future<void> _sendPollDialog() async {
    final cid = activeChatId;
    if (cid == null) return;
    final qCtrl = TextEditingController();
    final optCtrls = [TextEditingController(), TextEditingController(), TextEditingController()];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('ایجاد نظرسنجی در گفتگو')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: qCtrl, decoration:       InputDecoration(labelText: tr('سؤال نظرسنجی'))),
              const SizedBox(height: 8),
              for (var i = 0; i < optCtrls.length; i++) ...[
                TextField(
                  controller: optCtrls[i],
                  decoration: InputDecoration(labelText: trf('گزینه {0}{1}', [toFaDigits(i + 1), i >= 2 ? tr(' (اختیاری)') : ''])),
                ),
                const SizedBox(height: 6),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child:       Text(tr('انصراف'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AABEE)),
            onPressed: () => Navigator.pop(ctx, true),
            child:       Text(tr('ارسال نظرسنجی')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final opts = <Map<String, String>>[];
    for (var i = 0; i < optCtrls.length; i++) {
      final t = optCtrls[i].text.trim();
      if (t.isNotEmpty) opts.add({'id': 'o$i', 't': t});
    }
    if (qCtrl.text.trim().isEmpty || opts.length < 2) return;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final payload = <String, dynamic>{
      'k': '${Session.myId}-$ts',
      'i': Session.myId,
      'n': AppData.instance.byId(Session.myId)?.displayName ?? tr('عضو'),
      't': ts,
      'x': '',
      'poll': {'q': qCtrl.text.trim(), 'opts': opts},
    };
    setState(() => items = [payload, ...items]);
    if (cid == 'local') {
      await ChatService.saveLocal('local_notes', items);
    } else {
      await ChatService.postOrQueue(cid, payload);
    }
  }

  Future<void> _toggleRecord() async {
    if (_recBusy || sending) return;
    _recBusy = true;
    try {
      // مجوز پیام صوتی بر اساس گروه کاربر (سرور هم enforce می‌کند) — فقط هنگام شروع ضبط
      await ChatService.refreshMediaPolicy();
      if (!recording && !ChatService.mediaCan('aud')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('ارسال پیام صوتی در حال حاضر برای شما فعال نیست'))),
          );
        }
        return;
      }
      if (kIsWeb) {
        if (recording) {
          final dur = _recSec;
          _recTimer?.cancel();
          final rec = await _webRec.stop();
          if (mounted) {
            setState(() {
              recording = false;
              _recSec = 0;
            });
          }
          if (rec != null && rec.bytes.isNotEmpty) {
            await _sendMedia(
              rec.bytes,
              'aud',
              durationSec: dur > 0 ? dur : 1,
              forcedExt: rec.ext,
            );
          } else if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(_webRec.lastWasSilent
                    ? tr('صدایی ضبط نشد؛ میکروفون صدا نمی‌گیرد و بی‌صداست — دسترسی میکروفون و وسیلهٔ ورودی صدا را بررسی کنید و دوباره ضبط کنید')
                    : tr('صدایی ضبط نشد؛ دوباره امتحان کنید')),
              ),
            );
          }
          return;
        }
        final ok = await _webRec.start();
        if (!ok) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                content: Text(tr('دسترسی به میکروفون داده نشد یا مرورگر از ضبط صوت پشتیبانی نمی‌کند')),
              ),
            );
          }
          return;
        }
        if (mounted) {
          setState(() {
            recording = true;
            _recSec = 0;
          });
        }
        _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _recSec++);
        });
        return;
      }

      if (recording) {
        final dur = _recSec;
        _recTimer?.cancel();
        if (kIsWeb) {
          // ضبط در وب توسط MediaRecorder انجام می‌شود — stop را از
          // WebVoiceRecorder بخوان و فرمت واقعی (webm/ogg/m4a) را حفظ کن
          final webAudio = await _webRec.stop();
          setState(() {
            recording = false;
            _recSec = 0;
          });
          if (webAudio != null) {
            await _sendMedia(webAudio.bytes, 'aud',
                durationSec: dur, forcedExt: webAudio.ext);
          } else if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(_webRec.lastWasSilent
                    ? tr('صدایی ضبط نشد؛ میکروفون صدا نمی‌گیرد و بی‌صداست — دسترسی میکروفون و وسیلهٔ ورودی صدا را بررسی کنید و دوباره ضبط کنید')
                    : tr('صدایی ضبط نشد؛ دوباره امتحان کنید')),
              ),
            );
          }
          return;
        }
        final path = await recorder.stop();
        setState(() {
          recording = false;
          _recSec = 0;
        });
        if (path != null) {
          final bytes = await File(path).readAsBytes();
          await _sendMedia(bytes, 'aud', durationSec: dur);
        }
        return;
      }
      if (!await recorder.hasPermission()) return;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final path = await ChatService.mediaPath('aud_${ts}_${Session.myId}.m4a');
      // گفتار مونو 16kHz با AAC-LC ‏۲۴kbps: حدود ۳KB/s و بدون افت محسوس کیفیت صدا
      await recorder.start(
          const RecordConfig(
              encoder: AudioEncoder.aacLc,
              bitRate: 24000,
              sampleRate: 16000,
              numChannels: 1),
          path: path);
      setState(() {
        recording = true;
        _recSec = 0;
      });
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recSec++);
      });
    } finally {
      _recBusy = false;
    }
  }

  Future<void> _cancelRecord() async {
    _recTimer?.cancel();
    if (kIsWeb) {
      await _webRec.cancel();
    } else {
      await recorder.stop();
    }
    if (mounted) {
      setState(() {
        recording = false;
        _recSec = 0;
      });
    }
  }

  Future<void> _toggleReaction(String msgKey, String emoji) async {
    final cid = activeChatId;
    if (cid == null || msgKey.isEmpty) return;
    final current = reactionsMap[msgKey]?[emoji]?.contains(Session.myId) ?? false;
    final next = !current;
    setState(() {
      final bucket = reactionsMap.putIfAbsent(msgKey, () => {}).putIfAbsent(emoji, () => {});
      if (next) {
        bucket.add(Session.myId);
      } else {
        bucket.remove(Session.myId);
      }
    });
    if (cid != 'local') {
      await ChatService.postReaction(
        channel: cid,
        msgKey: msgKey,
        emoji: emoji,
        userId: Session.myId,
        active: next,
      );
    }
  }

  Future<void> _forwardMessages(List<Map<String, dynamic>> msgs, TelegramPalette p) async {
    final dest = await showModalBottomSheet<_ChatEntry>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: 360,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(tr('فوروارد به…'),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: p.textStrong)),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in entries.where((x) => !x.joinable))
                      ListTile(
                        leading: TelegramAvatar(
                            seed: e.id,
                            label: e.title,
                            personId: e.dmPeerId,
                            size: 38),
                        title: Text(e.title, style: TextStyle(color: p.text, fontSize: 13.5)),
                        onTap: () => Navigator.pop(ctx, e),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (dest == null) return;
    for (final orig in msgs) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final fwd = <String, dynamic>{
        ...orig,
        'k': '${Session.myId}-$ts',
        'i': Session.myId,
        'n': AppData.instance.byId(Session.myId)?.displayName ?? tr('عضو'),
        't': ts,
        'fw': '${orig['n'] ?? 'عضو'}',
      };
      if (dest.id == 'local') {
        final loc = await ChatService.loadLocal('local_notes');
        await ChatService.saveLocal('local_notes', [fwd, ...loc]);
      } else {
        await ChatService.postOrQueue(dest.id, fwd);
      }
    }
    setState(() {
      selectMode = false;
      selectedIds.clear();
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('به «{0}» فوروارد شد ↗', [dest.title]))),
      );
    }
  }

  Future<void> _deleteMsg(Map<String, dynamic> m) async {
    final cid = activeChatId;
    final id = '${m['k'] ?? ''}';
    if (cid == null || id.isEmpty) return;
    // حذف واقعی و کامل — نه «پیام حذف شد»، نه tombstone؛ هیچ اثری نباید بماند
    if (cid == 'local') {
      final notes = await ChatService.loadLocal('local_notes');
      final kept = notes
          .where((e) =>
              '${e['k']}' != id && '${e['dl'] ?? 0}' != '1')
          .toList();
      await ChatService.saveLocal('local_notes', kept);
      if (mounted) {
        setState(() => items = items.where((e) => '${e['k']}' != id).toList());
      }
      return;
    }
    await ChatService.requestDelete(cid, id);
    final key = 'chat_$cid';
    final msgs = await ChatService.loadLocal(key);
    await ChatService.saveLocal(
        key,
        msgs
            .where((e) =>
                '${e['k']}' != id && '${e['dl'] ?? 0}' != '1')
            .toList());
    if (mounted) {
      setState(() => items = items.where((e) => '${e['k']}' != id).toList());
    }
    _loadEntries(silent: true);
  }

  void _showMsgMenu(Map<String, dynamic> m, TelegramPalette p) {
    final mid = '${m['k'] ?? ''}';
    final mine = m['i'] == Session.myId;
    final canDel = mine || Session.isAdmin;
    final isDel = '${m['dl'] ?? 0}' == '1';
    final isPin = pinnedMsgId == mid;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isDel)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final em in ['❤️', '👍', '🔥', '😂', '👏', '😮'])
                      GestureDetector(
                        onTap: () {
                          Navigator.pop(ctx);
                          _toggleReaction(mid, em);
                        },
                        child: Text(em, style: const TextStyle(fontSize: 26)),
                      ),
                  ],
                ),
              ),
            const Divider(),
            if (!isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.reply_rounded, color: p.muted),
                title: Text(tr('پاسخ'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => replyTarget = m);
                },
              ),
            if (!isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.copy_rounded, color: p.muted),
                title: Text(tr('کپی متن'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: '${m['x'] ?? _previewOf(m)}'));
                  ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr('متن کپی شد'))),
                  );
                },
              ),
            if (mine && !isDel && '${m['x'] ?? ''}'.isNotEmpty)
              ListTile(
                dense: true,
                leading: Icon(Icons.edit_rounded, color: p.muted),
                title: Text(tr('ویرایش پیام'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    editingId = mid;
                    input.text = '${m['x'] ?? ''}';
                  });
                },
              ),
            if (!isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.push_pin_rounded, color: p.muted),
                title: Text(isPin ? tr('برداشتن سنجاق') : tr('سنجاق کردن پیام'),
                    style: TextStyle(color: p.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final cid = activeChatId!;
                  final nextPin = isPin ? null : mid;
                  setState(() => pinnedMsgId = nextPin);
                  await ChatPinStore.setPinnedMessageId(cid, nextPin);
                  if (cid != 'local') {
                    await ChatService.postPin(
                      channel: cid,
                      msgKey: nextPin,
                      userId: Session.myId,
                      preview: _previewOf(m),
                    );
                  }
                },
              ),
            if (!isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.forward_rounded, color: p.muted),
                title: Text(tr('فوروارد پیام'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  _forwardMessages([m], p);
                },
              ),
            if (!isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.check_circle_outline_rounded, color: p.muted),
                title: Text(tr('انتخاب چندتایی'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    selectMode = true;
                    selectedIds.add(mid);
                  });
                },
              ),
            ListTile(
              dense: true,
              leading: Icon(Icons.person_rounded, color: p.muted),
              title: Text(tr('مشاهدهٔ پروفایل و نسبت'), style: TextStyle(color: p.text)),
              onTap: () {
                Navigator.pop(ctx);
                final pid = '${m['i'] ?? ''}';
                if (pid.isNotEmpty) openView(context, PersonScreen(personId: pid));
              },
            ),
            if (canDel && !isDel)
              ListTile(
                dense: true,
                leading: Icon(Icons.delete_rounded, color: p.danger),
                title: Text(tr('حذف پیام (برای همه)'), style: TextStyle(color: p.danger)),
                onTap: () {
                  Navigator.pop(ctx);
                  _deleteMsg(m);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _jumpToMessage(String targetKey) {
    final idx = items.indexWhere((m) => '${m['k']}' == targetKey);
    if (idx < 0 || !scroll.hasClients) return;
    setState(() => highlightedMsgId = targetKey);
    scroll.animateTo(
      (idx * 82.0).clamp(0.0, scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && highlightedMsgId == targetKey) {
        setState(() => highlightedMsgId = null);
      }
    });
  }

  // ===== ساخت رابط کاربری =====
  Widget _buildNoClanChannelBanner(TelegramPalette p) {
    if (!ChannelRegistry.loadedOnce ||
        Session.myId.isEmpty ||
        Session.isAdmin ||
        ChannelRegistry.hasFamilyCouncilChannel(Session.myId)) {
      return const SizedBox.shrink();
    }
    final pending = _chanReqPending;
    final bg = pending
        ? (p.dark ? const Color(0xFF10302E) : const Color(0xFFE7F6F5))
        : (p.dark ? const Color(0xFF3A280A) : const Color(0xFFFFF4DE));
    final border = pending
        ? const Color(0xFF0E7C7B).withOpacity(0.35)
        : const Color(0xFFD97706).withOpacity(0.45);
    final accent = pending ? const Color(0xFF0E7C7B) : const Color(0xFFB45309);
    final adminId = adminPersonId();
    final adminPerson =
        adminId.isNotEmpty ? AppData.instance.byId(adminId) : null;
    final canDmAdmin = adminPerson != null &&
        canChatWith(adminPerson, Session.myId, Session.isAdmin).allowed;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                pending
                    ? Icons.mark_email_read_rounded
                    : Icons.campaign_outlined,
                color: accent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pending
                          ? tr('درخواست ساخت کانال طایفه‌ای ارسال شده')
                          : tr('کانال طایفه‌ای و شورا ندارید'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: p.textStrong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pending
                          ? tr('درخواست شما در پنل مدیریت ثبت شده و پس از بررسی مدیر، کانال و شورا ساخته خواهد شد.')
                          : tr('برای ساخت کانال طایفه‌ای خود و تعیین شورا باید اقدام کرده و با مدیر در ارتباط باشید.'),
                      style: TextStyle(
                        fontSize: 11.2,
                        color: p.muted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  pending ? Icons.edit_note_rounded : Icons.send_rounded,
                  size: 16,
                ),
                label: Text(
                  pending ? tr('ارسال توضیح بیشتر') : tr('درخواست ساخت کانال'),
                  style: const TextStyle(fontSize: 11.5),
                ),
                onPressed: _openChannelRequestDialog,
              ),
              if (canDmAdmin)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: border),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15),
                  label:       Text(
                    tr('پیام به مدیر'),
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatScreen(dmPerson: adminId),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openChannelRequestDialog() async {
    final me = AppData.instance.byId(Session.myId);
    final name = me?.displayName ?? Session.myId;
    final branch = (me?.subClanId != null
            ? AppData.instance.clanById(me!.subClanId!)?.displayName
            : null) ??
        '';
    final noteCtrl = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:       Text(tr('درخواست ساخت کانال طایفه‌ای و شورا')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                trf('درخواست شما همراه با مشخصات ({0}{1}) به پنل مدیریت ارسال می‌شود.', [name, branch.isNotEmpty ? trf(' · شاخه {0}', [branch]) : '']),
                style: const TextStyle(fontSize: 12, height: 1.6),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                maxLines: 4,
                minLines: 2,
                decoration:       InputDecoration(
                  labelText: tr('توضیحات / نام شورا یا اعضای پیشنهادی (اختیاری)'),
                  hintText:
                      tr('مثلاً: لطفاً کانال طایفه ما را بسازید و آقای ... را به‌عنوان شورا تعیین کنید.'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:       Text(tr('انصراف')),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.send_rounded, size: 17),
            label:       Text(tr('ارسال به مدیر')),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    final note = noteCtrl.text;
    noteCtrl.dispose();
    if (send != true) return;
    final ok = await ChannelRequestStore.submit(
      uid: Session.myId,
      name: name,
      branch: branch,
      note: note,
    );
    if (!mounted) return;
    if (ok) setState(() => _chanReqPending = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? tr('درخواست ساخت کانال شما برای مدیر ارسال شد ✓')
              : tr('ارسال درخواست انجام نشد. لطفاً دوباره تلاش کنید.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = TelegramPalette(
      dark: ChatThemeStore.darkMode.value,
      purple: ChatThemeStore.accent.value == 'purple',
    );
    final wide = MediaQuery.sizeOf(context).width >= 840;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.surfaceSoft,
        resizeToAvoidBottomInset: false,
        body: wide
            ? Row(
                children: [
                  SizedBox(width: 340, child: _buildChatList(p)),
                  Container(width: 1, color: p.border),
                  Expanded(
                    child: activeChatId == null
                        ? Center(
                            child: Text(
                              tr('یک گفتگو را از فهرست انتخاب کنید'),
                              style: TextStyle(color: p.muted, fontSize: 14),
                            ),
                          )
                        : _buildConversation(p, showBack: false),
                  ),
                ],
              )
            : (activeChatId == null
                ? _buildChatList(p)
                : _buildConversation(p, showBack: true)),
      ),
    );
  }

  // ---------- لیست چت‌ها (سبک تلگرام) ----------
  Widget _buildChatList(TelegramPalette p) {
    final q = listSearchCtrl.text.trim().toLowerCase();
    final filtered = entries.where((e) {
      if (q.isNotEmpty) {
        return e.title.toLowerCase().contains(q) ||
            e.preview.toLowerCase().contains(q);
      }
      if (activeFolder == 'all') return true;
      if (activeFolder == 'dm') return e.folder == 'dm' || e.folder == 'saved';
      return e.folder == activeFolder;
    }).toList();

    final folders =       [
      ['all', tr('همه')],
      ['dm', tr('شخصی')],
      ['group', tr('گروه‌ها')],
      ['channel', tr('کانال‌ها')],
    ];

    return Container(
      color: p.surface,
      child: Column(
        children: [
          // هدر و جستجو
          Container(
            padding: EdgeInsets.fromLTRB(10, MediaQuery.paddingOf(context).top + 8, 10, 6),
            child: Row(
              children: [
                ValueListenableBuilder<RealtimeState>(
                  valueListenable: WsChatTransport.instance.state,
                  builder: (_, st, __) {
                    _syncBlink(st);
                    final _onlineNow = st == RealtimeState.connected ||
                        WsChatTransport.instance.effectivelyOnline;
                    final dotColor = _onlineNow
                        ? p.online
                        : (st == RealtimeState.connecting
                            ? p.warning
                            : Colors.red.shade700);
                    return ValueListenableBuilder<bool>(
                      valueListenable: _blinkN,
                      builder: (_, blinkOn, __) {
                        final dotOpacity = st == RealtimeState.connecting
                            ? (blinkOn ? 1.0 : 0.3)
                            : 1.0;
                        return Tooltip(
                          message: _onlineNow
                              ? tr('متصل به سرور')
                              : (st == RealtimeState.connecting
                                  ? tr('در حال اتصال')
                                  : tr('قطع شد')),
                          child: Container(
                            width: 9,
                            height: 9,
                            margin: const EdgeInsets.only(left: 6, right: 2),
                            decoration: BoxDecoration(
                              color: dotColor.withOpacity(dotOpacity),
                              shape: BoxShape.circle,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                Expanded(
                  child: Container(
                    height: 38,
                    decoration: BoxDecoration(
                      color: p.surfaceSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, size: 19, color: p.muted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: listSearchCtrl,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(fontSize: 13.5, color: p.text),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                              hintText: tr('جستجو در گفتگوها…'),
                              hintStyle: TextStyle(color: p.muted, fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('تغییر رنگ آبی/بنفش'),
                  icon: Icon(Icons.palette_rounded, color: p.brand, size: 21),
                  onPressed: ChatThemeStore.toggleAccent,
                ),
                IconButton(
                  tooltip: tr('تم روشن/تاریک'),
                  icon: Icon(
                    p.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    color: p.muted,
                    size: 21,
                  ),
                  onPressed: ChatThemeStore.toggleDark,
                ),
              ],
            ),
          ),

          // تب پوشه‌ها (همه / شخصی / گروه‌ها / کانال‌ها)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final f in folders)
                  Builder(builder: (_) {
                    final sel = activeFolder == f[0];
                    final count = entries
                        .where((e) => f[0] == 'all' || e.folder == f[0])
                        .fold<int>(0, (s, e) => s + e.unread);
                    return GestureDetector(
                      onTap: () => setState(() => activeFolder = f[0]),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: sel ? p.brand : Colors.transparent,
                              width: 2.8,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              f[1],
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                                color: sel ? p.brand : p.muted,
                              ),
                            ),
                            if (count > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: sel ? p.unread : p.unreadMuted,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  toFaDigits(count),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          Divider(height: 1, color: p.borderSubtle),
          // کانال عمومی اعلان‌ها (اعلان فوت + صندوق تعزیه + اطلاعیه‌های رسمی شورا/مدیر)
          InkWell(
            onTap: () async {
              try {
                await announcements_screen.loadLibrary();
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(      SnackBar(content: Text(tr('بارگذاری انجام نشد. اتصال اینترنت را بررسی کنید.'))));
                }
                return;
              }
              if (!context.mounted) return;
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => announcements_screen.AnnouncementsScreen()),
              );
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: p.brand.withOpacity(0.08),
                border: Border(bottom: BorderSide(color: p.borderSubtle)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: p.brand,
                    child: const Icon(Icons.campaign_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('اعلان‌ها'),
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13.5, color: p.textStrong)),
                        Text(tr('اعلان فوت، صندوق تعزیه و اطلاعیه‌های رسمی'),
                            style: TextStyle(fontSize: 11.5, color: p.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_left_rounded, color: p.muted),
                ],
              ),
            ),
          ),

          _buildNoClanChannelBanner(p),

          // فهرست ردیف‌ها
          Expanded(
            child: Container(
              color: p.dark
                  ? const Color(0xFF0C131C)
                  : const Color(0xFFF0F2F8),
              child: Stack(
                children: [
                  RefreshIndicator(
                    onRefresh: _loadEntries,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 88),
                      itemCount: filtered.length,
                      itemBuilder: (_, idx) {
                        final e = filtered[idx];
                        final isActive = e.id == activeChatId &&
                            MediaQuery.sizeOf(context).width >= 840;
                        final dt = e.lastTs > 0
                            ? ServerClock.tehranDateTime(e.lastTs)
                            : null;
                        final timeStr = dt == null
                            ? ''
                            : toFaDigits(
                                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}');
                        final cardBg = isActive
                            ? p.activeTile
                            : (p.dark
                                ? const Color(0xFF1A2534)
                                : Colors.white);
                        final cardBorder = isActive
                            ? p.brand.withValues(alpha: 0.9)
                            : (p.dark
                                ? Colors.white.withValues(alpha: 0.14)
                                : const Color(0xFFDCE0EE));
                        return Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: cardBorder,
                              width: p.dark ? 1.1 : 1.0,
                            ),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openEntry(e),
                              onLongPress: () => _chatRowMenu(e, p),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 10),
                                child: Row(
                            children: [
                              TelegramAvatar(
                                seed: e.id,
                                label: e.title,
                                personId: e.dmPeerId,
                                size: 48,
                                online: e.online,
                                borderColor: isActive ? p.activeTile : p.surface,
                                icon: e.folder == 'saved'
                                    ? Icons.bookmark_rounded
                                    : (e.folder == 'channel'
                                        ? Icons.campaign_rounded
                                        : (e.folder == 'group'
                                            ? Icons.groups_rounded
                                            : null)),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  e.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: isActive ? Colors.white : p.textStrong,
                                                  ),
                                                ),
                                              ),
                                              if (e.muted)
                                                Padding(
                                                  padding: const EdgeInsets.only(right: 4),
                                                  child: Icon(Icons.volume_off_rounded,
                                                      size: 14,
                                                      color: isActive
                                                          ? Colors.white70
                                                          : p.soft),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          timeStr,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: isActive ? Colors.white70 : p.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: e.draft.isNotEmpty
                                              ? Text.rich(
                                                  TextSpan(children: [
                                                    TextSpan(
                                                      text: tr('پیش‌نویس: '),
                                                      style: TextStyle(
                                                        color: isActive
                                                            ? const Color(0xFFFFD6D6)
                                                            : p.danger,
                                                        fontWeight: FontWeight.bold,
                                                      ),
                                                    ),
                                                    TextSpan(text: e.draft),
                                                  ]),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: isActive ? Colors.white70 : p.muted,
                                                  ),
                                                )
                                              : Text(
                                                  e.joinable
                                                      ? tr('🌐 کانال/گروه باز — برای عضویت لمس کنید')
                                                      : (e.preview.isEmpty ? tr('بدون پیام') : e.preview),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: isActive
                                                        ? Colors.white70
                                                        : (e.joinable ? p.brand : p.muted),
                                                  ),
                                                ),
                                        ),
                                        if (e.unread > 0)
                                          Container(
                                            margin: const EdgeInsets.only(right: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: isActive
                                                  ? Colors.white
                                                  : (e.muted ? p.unreadMuted : p.unread),
                                              borderRadius: BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              toFaDigits(e.unread),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isActive ? p.activeTile : Colors.white,
                                              ),
                                            ),
                                          )
                                        else if (e.pinned)
                                          Padding(
                                            padding: const EdgeInsets.only(right: 6),
                                            child: Icon(Icons.push_pin_rounded,
                                                size: 15,
                                                color: isActive ? Colors.white70 : p.soft),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
                  ),
                ),

                // دکمه شناور پیام/کانال جدید
                Positioned(
                  bottom: 14,
                  left: 14,
                  child: FloatingActionButton(
                    backgroundColor: p.brand,
                    foregroundColor: Colors.white,
                    onPressed: () => _openComposeSheet(p),
                    child: const Icon(Icons.edit_rounded),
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

  void _chatRowMenu(_ChatEntry e, TelegramPalette p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.push_pin_rounded, color: p.muted),
              title: Text(e.pinned ? tr('برداشتن سنجاق چت') : tr('سنجاق چت به بالا'),
                  style: TextStyle(color: p.text)),
              onTap: () async {
                Navigator.pop(ctx);
                await ChatPinStore.toggleChatPin(e.id);
                _loadEntries(silent: true);
              },
            ),
            ListTile(
              leading: Icon(
                  e.muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
                  color: p.muted),
              title: Text(e.muted ? tr('فعال‌سازی اعلان') : tr('بی‌صدا کردن گفتگو'),
                  style: TextStyle(color: p.text)),
              onTap: () async {
                Navigator.pop(ctx);
                await MuteStore.toggle(e.id);
                _loadEntries(silent: true);
              },
            ),
            if (e.def != null && e.id != ChannelRegistry.councilChannelId)
              ListTile(
                leading: Icon(Icons.info_outline_rounded, color: p.muted),
                title: Text(tr('اطلاعات، اعضا و رأی‌گیری'), style: TextStyle(color: p.text)),
                onTap: () {
                  Navigator.pop(ctx);
                  _openChannelSettings(context, e.def!);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _openComposeSheet(TelegramPalette p) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.person_add_rounded, color: p.brand),
              title: Text(tr('شروع گفتگوی شخصی جدید'), style: TextStyle(color: p.text)),
              onTap: () async {
                Navigator.pop(ctx);
                final pid = await showPersonPicker(context, title: tr('چت شخصی با چه کسی؟'));
                if (pid == null) return;
                final targetPerson = AppData.instance.byId(pid);
                if (targetPerson != null) {
                  final perm = canChatWith(targetPerson, Session.myId, Session.isAdmin);
                  if (!perm.allowed) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 5),
                        content: Text(perm.reason),
                      ),
                    );
                    return;
                  }
                }
                final cid = dmChannelId(Session.myId, pid);
                await _openEntry(_ChatEntry(
                  id: cid,
                  title: _personName(pid),
                  folder: 'dm',
                  dmPeerId: pid,
                ));
              },
            ),
            if (Session.isAdmin || ChannelRegistry.isCouncilMember(Session.myId, Session.isAdmin))
              ListTile(
                leading: Icon(Icons.group_add_rounded, color: p.brand),
                title: Text(tr('ایجاد کانال یا گروه جدید (با افزودن دسته‌ای شاخه)'),
                    style: TextStyle(color: p.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  try {
                    await channel_admin_screen.loadLibrary();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(      SnackBar(content: Text(tr('بارگذاری انجام نشد. اتصال اینترنت را بررسی کنید.'))));
                    }
                    return;
                  }
                  if (!context.mounted) return;
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            channel_admin_screen.ChannelAdminScreen()),
                  );
                  _loadEntries();
                },
              ),
          ],
        ),
      ),
    );
  }

  // ---------- صفحهٔ گفتگوی فعال (سبک تلگرام) ----------
  Widget _buildConversation(TelegramPalette p, {required bool showBack}) {
    final entry = _activeEntry;
    final def = _currentDef;
    final title = entry?.title ?? (dmWith != null ? _personName(dmWith!) : tr('گفتگو'));
    final searchQ = inChatSearchCtrl.text.trim();
    final pinnedMsg = pinnedMsgId != null
        ? items.where((m) => '${m['k']}' == pinnedMsgId).firstOrNull
        : null;

    final maxBubbleWidth = min(MediaQuery.sizeOf(context).width * 0.78, 460.0);
    final topPad = MediaQuery.paddingOf(context).top;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.chatGradTop, p.chatGradBottom],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      child: ClipRect(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: TelegramDoodlePainter(color: p.doodleColor),
                  ),
                ),
              ),
            ),
          Column(
            children: [
              // هدر گفتگو — ریسپانسیو تا عنوان و تعداد اعضا در هیچ کانال/گروه/موبایلی عمودی نشود
              Container(
                color: p.surface,
                padding: EdgeInsets.fromLTRB(4, topPad + 4, 4, 4),
                child: LayoutBuilder(builder: (hdrCtx, hdrBox) {
                  final compact = hdrBox.maxWidth < 560;
                  final isLocal = activeChatId == 'local';
                  final isMuted = activeChatId != null && !isLocal
                      ? MuteStore.isMuted(activeChatId!)
                      : false;

                  Future<void> toggleMute() async {
                    final cid = activeChatId;
                    if (cid == null || cid == 'local') return;
                    await MuteStore.toggle(cid);
                    final nowMuted = MuteStore.isMuted(cid);
                    if (mounted) {
                      setState(() {});
                      _loadEntries(silent: true);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 2),
                          content: Text(nowMuted
                              ? tr('اعلان این گفتگو بی‌صدا شد')
                              : tr('اعلان این گفتگو فعال شد')),
                        ),
                      );
                    }
                  }

                  void toggleSearch() => setState(() {
                        showInChatSearch = !showInChatSearch;
                        // متن سرچ حفظ شود: بازگشت به سرچ، متن قبلی بماند
                      });

                  return Row(
                    children: [
                      if (showBack)
                        IconButton(
                          visualDensity: compact
                              ? VisualDensity.compact
                              : VisualDensity.standard,
                          padding: compact
                              ? const EdgeInsets.all(6)
                              : const EdgeInsets.all(8),
                          constraints: compact
                              ? const BoxConstraints(minWidth: 36, minHeight: 36)
                              : null,
                          icon: Icon(Icons.arrow_forward_rounded, color: p.muted),
                          onPressed: () async {
                            if (activeChatId != null) {
                              await DraftStore.setDraft(activeChatId!, input.text);
                            }
                            if (widget.dmPerson != null) {
                              // DMی که روی صفحهٔ قبلی (مثلاً کانال) push شده:
                              // برگشت یعنی بستن کل صفحه و بازگشت دقیق به قبلی.
                              if (mounted) backView(context);
                              return;
                            }
                            setState(() => activeChatId = null);
                            ChatScreen._syncInConversation();
                            _loadEntries(silent: true);
                          },
                        ),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            if (def != null) {
                              _openChannelSettings(context, def).then((_) {
                                _loadEntries(silent: true);
                                if (activeChatId != null) {
                                  _loadConversation(activeChatId!, silent: true);
                                }
                              });
                            } else if (dmWith != null) {
                              openView(context, PersonScreen(personId: dmWith!));
                            }
                          },
                          child: Row(
                            children: [
                              TelegramAvatar(
                                seed: activeChatId ?? 'x',
                                label: title,
                                personId: dmWith,
                                size: compact ? 36 : 38,
                                icon: entry?.folder == 'saved'
                                    ? Icons.bookmark_rounded
                                    : (entry?.folder == 'channel'
                                        ? Icons.campaign_rounded
                                        : (entry?.folder == 'group'
                                            ? Icons.groups_rounded
                                            : null)),
                              ),
                              SizedBox(width: compact ? 8 : 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: compact ? 14.5 : 15,
                                        fontWeight: FontWeight.bold,
                                        color: p.textStrong,
                                      ),
                                    ),
                                    ValueListenableBuilder<String?>(
                                      valueListenable: typingLabelN,
                                      builder: (_, ___, ____) => Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                    if (typingLabelN.value != null)
                                      Text(
                                        typingLabelN.value!,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: p.brand,
                                            fontWeight: FontWeight.w600),
                                      )
                                    else if (dmWith != null)
                                      ValueListenableBuilder<int>(
                                        valueListenable: PresenceService.version,
                                        builder: (_, __, ___) {
                                          final rec = PresenceService.recordOfSync(dmWith!);
                                          final onlineNow = rec?.isOnlineNow() ?? false;
                                          final txt = onlineNow
                                              ? tr('آنلاین')
                                              : (rec != null && rec.hasEverEntered
                                                  ? PresenceService.formatLastSeenMs(rec.lastSeen)
                                                  : tr('نامشخص'));
                                          return Text(
                                            txt,
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: onlineNow
                                                    ? const Color(0xFF16A34A)
                                                    : p.muted,
                                                fontWeight: onlineNow
                                                    ? FontWeight.w600
                                                    : FontWeight.normal),
                                          );
                                        },
                                      )
                                    else if (def != null)
                                      Text(
                                        trf('{0} عضو · {1}', [toFaDigits(ChannelRegistry.memberIds(def).length), def.kind == 'channel' ? tr('کانال') : tr('گروه')]),
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11, color: p.muted),
                                      )
                                    else
                                      Text(
                                        activeChatId == 'local'
                                            ? tr('فضای شخصی محلی')
                                            : tr('گفتگوی همگانی طایفه'),
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11, color: p.muted),
                                      ),
                                    ]),),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Builder(builder: (_) {
                        final effectiveDmPeer =
                            (dmWith != null && dmWith!.isNotEmpty)
                                ? dmWith
                                : entry?.dmPeerId;
                        if (effectiveDmPeer != null &&
                            effectiveDmPeer.isNotEmpty) {
                          final peerName =
                              AppData.instance.persons[effectiveDmPeer]?.displayName ??
                                  title;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _HeaderCallButton(
                                tooltip: tr('تماس صوتی'),
                                bg: p.brandSoft,
                                color: p.brand,
                                kind: _CallIconKind.voice,
                                onTap: () => CallLauncher.startDirectCall(
                                  context,
                                  peerId: effectiveDmPeer,
                                  peerName: peerName,
                                  video: false,
                                ),
                              ),
                              const SizedBox(width: 4),
                              _HeaderCallButton(
                                tooltip: tr('تماس تصویری'),
                                bg: p.brandSoft,
                                color: p.brand,
                                kind: _CallIconKind.video,
                                onTap: () => CallLauncher.startDirectCall(
                                  context,
                                  peerId: effectiveDmPeer,
                                  peerName: peerName,
                                  video: true,
                                ),
                              ),
                            ],
                          );
                        }
                        if (activeChatId != null && !isLocal) {
                          final roomTitle = activeChatId == 'public'
                              ? tr('عمومی طایفه')
                              : (def?.name ?? tr('گفتگوی گروهی'));
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _HeaderCallButton(
                                tooltip: tr('تماس صوتی گروهی'),
                                bg: p.brandSoft,
                                color: p.brand,
                                kind: _CallIconKind.voice,
                                onTap: () => CallLauncher.startGroupConference(
                                  context,
                                  room: activeChatId!,
                                  roomTitle: roomTitle,
                                  video: false,
                                ),
                              ),
                              const SizedBox(width: 4),
                              _HeaderCallButton(
                                tooltip: tr('تماس تصویری گروهی'),
                                bg: p.brandSoft,
                                color: p.brand,
                                kind: _CallIconKind.video,
                                onTap: () => CallLauncher.startGroupConference(
                                  context,
                                  room: activeChatId!,
                                  roomTitle: roomTitle,
                                  video: true,
                                ),
                              ),
                            ],
                          );
                        }
                        return const SizedBox.shrink();
                      }),
                      if (!compact) ...[
                        if (activeChatId != null && !isLocal)
                          IconButton(
                            tooltip: isMuted
                                ? tr('فعال‌سازی اعلان این گفتگو')
                                : tr('بی‌صدا کردن این گفتگو'),
                            icon: Icon(
                              isMuted
                                  ? Icons.notifications_off_rounded
                                  : Icons.notifications_active_rounded,
                              color: isMuted ? Colors.amber.shade700 : p.muted,
                              size: 21,
                            ),
                            onPressed: toggleMute,
                          ),
                        IconButton(
                          tooltip: tr('جستجو در گفتگو'),
                          icon: Icon(Icons.search_rounded, color: p.muted, size: 22),
                          onPressed: toggleSearch,
                        ),
                        if (def != null)
                          IconButton(
                            tooltip: tr('رأی‌گیری شورا'),
                            icon: Icon(Icons.how_to_vote_rounded, color: p.muted, size: 21),
                            onPressed: () =>
                                _openChannelSettings(context, def, initialTab: 1),
                          ),
                        if (def != null)
                          IconButton(
                            tooltip: tr('اطلاعات و اعضا'),
                            icon: Icon(Icons.more_vert_rounded, color: p.muted, size: 22),
                            onPressed: () => _openChannelSettings(context, def),
                          ),
                      ] else if (isLocal)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints:
                              const BoxConstraints(minWidth: 36, minHeight: 36),
                          tooltip: tr('جستجو در گفتگو'),
                          icon: Icon(Icons.search_rounded, color: p.muted, size: 22),
                          onPressed: toggleSearch,
                        )
                      else
                        PopupMenuButton<String>(
                          tooltip: tr('گزینه‌های بیشتر'),
                          padding: EdgeInsets.zero,
                          iconSize: 22,
                          icon: Icon(Icons.more_vert_rounded, color: p.muted),
                          onSelected: (v) async {
                            if (v == 'search') {
                              toggleSearch();
                            } else if (v == 'mute') {
                              await toggleMute();
                            } else if (v == 'vote' && def != null) {
                              _openChannelSettings(context, def, initialTab: 1);
                            } else if (v == 'info' && def != null) {
                              _openChannelSettings(context, def).then((_) {
                                _loadEntries(silent: true);
                                if (activeChatId != null) {
                                  _loadConversation(activeChatId!, silent: true);
                                }
                              });
                            }
                          },
                          itemBuilder: (_) => [
                                  PopupMenuItem(
                              value: 'search',
                              child: Row(
                                children: [
                                  Icon(Icons.search_rounded, size: 20),
                                  SizedBox(width: 10),
                                  Text(tr('جستجو در گفتگو')),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'mute',
                              child: Row(
                                children: [
                                  Icon(
                                    isMuted
                                        ? Icons.notifications_active_rounded
                                        : Icons.notifications_off_rounded,
                                    size: 20,
                                    color: isMuted ? Colors.amber.shade700 : null,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(isMuted ? tr('فعال‌سازی اعلان') : tr('بی‌صدا کردن اعلان')),
                                ],
                              ),
                            ),
                            if (def != null)
                                    PopupMenuItem(
                                value: 'vote',
                                child: Row(
                                  children: [
                                    Icon(Icons.how_to_vote_rounded, size: 20),
                                    SizedBox(width: 10),
                                    Text(tr('رأی‌گیری شورا')),
                                  ],
                                ),
                              ),
                            if (def != null)
                                    PopupMenuItem(
                                value: 'info',
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline_rounded, size: 20),
                                    SizedBox(width: 10),
                                    Text(tr('اطلاعات و اعضا')),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  );
                }),
              ),

              // نوار انتخاب چندتایی
              if (selectMode)
                Container(
                  color: p.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: p.muted),
                        onPressed: () => setState(() {
                          selectMode = false;
                          selectedIds.clear();
                        }),
                      ),
                      Text(
                        trf('{0} انتخاب شده', [toFaDigits(selectedIds.length)]),
                        style: TextStyle(fontWeight: FontWeight.bold, color: p.textStrong),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        icon: Icon(Icons.forward_rounded, size: 18, color: p.brand),
                        label: Text(tr('فوروارد'), style: TextStyle(color: p.brand)),
                        onPressed: () {
                          final sel = items.where((m) => selectedIds.contains('${m['k']}')).toList();
                          _forwardMessages(sel, p);
                        },
                      ),
                      TextButton.icon(
                        icon: Icon(Icons.delete_rounded, size: 18, color: p.danger),
                        label: Text(tr('حذف'), style: TextStyle(color: p.danger)),
                        onPressed: () async {
                          final sel = items.where((m) => selectedIds.contains('${m['k']}')).toList();
                          for (final m in sel) {
                            await _deleteMsg(m);
                          }
                          setState(() {
                            selectMode = false;
                            selectedIds.clear();
                          });
                        },
                      ),
                    ],
                  ),
                ),

              // نوار جستجو داخل گفتگو
              if (showInChatSearch)
                Container(
                  color: p.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: inChatSearchCtrl,
                          autofocus: true,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(color: p.text, fontSize: 13.5),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: p.surfaceSoft,
                            hintText: tr('جستجو در پیام‌های این گفتگو…'),
                            hintStyle: TextStyle(color: p.muted),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(99),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: p.muted),
                        onPressed: () => setState(() {
                          showInChatSearch = false;
                          // متن سرچ حفظ شود: تنها با رفتن به گفتگوی دیگر پاک می‌شود
                        }),
                      ),
                    ],
                  ),
                ),

              // نوار پیام سنجاق‌شده
              if (pinnedMsg != null)
                InkWell(
                  onTap: () => _jumpToMessage('${pinnedMsg['k']}'),
                  child: Container(
                    color: p.surface,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 28,
                          decoration: BoxDecoration(
                            color: p.brand,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('پیام سنجاق‌شده'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: p.brand)),
                              Text(
                                _previewOf(pinnedMsg),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: p.muted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.close_rounded, size: 17, color: p.muted),
                          onPressed: () async {
                            final cid = activeChatId!;
                            setState(() => pinnedMsgId = null);
                            await ChatPinStore.setPinnedMessageId(cid, null);
                          },
                        ),
                      ],
                    ),
                  ),
                ),

              // کارت‌های اختصاصی کانال: عضویت در کانال باز، رأی‌گیری شورا، صندوق مالی
              _buildChannelExtras(p),

              // فهرست پیام‌ها
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(
                            color: p.sysPill,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            activeChatId == 'local'
                                ? tr('یادداشت‌ها و پیام‌های ذخیره‌شدهٔ شخصی شما')
                                : tr('هنوز پیامی ثبت نشده — اولین پیام را بنویسید!'),
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadConversation(activeChatId!),
                        child: ListView.builder(
                          controller: scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                          itemCount: items.length,
                          itemBuilder: (_, idx) {
                            final m = items[idx];
                            final mid = '${m['k'] ?? ''}';
                            final mine = m['i'] == Session.myId;
                            final ts = ((m['t'] ?? 0) as num).toInt();
                            final dt = ts > 0 ? ServerClock.tehranDateTime(ts) : null;
                            final prevOlder = idx + 1 < items.length ? items[idx + 1] : null;
                            final nextNewer = idx - 1 >= 0 ? items[idx - 1] : null;

                            final samePrev = prevOlder != null &&
                                prevOlder['i'] == m['i'];
                            final sameNext = nextNewer != null &&
                                nextNewer['i'] == m['i'];
                            final hasTail = !sameNext;

                            final showDay = prevOlder == null ||
                                dt == null ||
                                (() {
                                  final dt2 = ServerClock.tehranDateTime(
                                      ((prevOlder['t'] ?? 0) as num).toInt());
                                  return dt.year != dt2.year ||
                                      dt.month != dt2.month ||
                                      dt.day != dt2.day;
                                })();

                            // نام فرستنده در همهٔ گفتگوهای چندنفره (گروه و کانال) نشان
                            // داده شود؛ فقط در چت خصوصی و یادداشت‌های شخصی نه.
                            final isGroup = dmWith == null && activeChatId != 'local';
                            final timeText = dt == null
                                ? ''
                                : toFaDigits(
                                    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}');

                            final isCallLog = '${m['ty'] ?? ''}' == 'call_log';
                            if (isCallLog) {
                              final isVid = '${m['callMode'] ?? ''}' == 'video';
                              final st = '${m['callState'] ?? 'answered'}';
                              final dur = ((m['dur'] ?? 0) as num).toInt();
                              final failed = st == 'missed' || st == 'rejected';
                              final cColor = failed ? const Color(0xFFE53935) : const Color(0xFF2E9F4C);
                              final label = st == 'missed'
                                  ? (isVid ? tr('تماس تصویری بی‌پاسخ') : tr('تماس صوتی بی‌پاسخ'))
                                  : st == 'rejected'
                                      ? (isVid ? tr('تماس تصویری رد شده') : tr('تماس صوتی رد شده'))
                                      : '${isVid ? 'تماس تصویری' : 'تماس صوتی'} · ${formatCallDurationFa(dur)}';
                              return Column(
                                children: [
                                  if (showDay && dt != null)
                                    Container(
                                      margin: const EdgeInsets.symmetric(vertical: 10),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: p.sysPill,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        _dayLabel(dt),
                                        style: const TextStyle(color: Colors.white, fontSize: 11.5),
                                      ),
                                    ),
                                  Container(
                                    margin: const EdgeInsets.symmetric(vertical: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: p.dark ? const Color(0xFF1A2636) : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: cColor.withValues(alpha: 0.35)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 30,
                                          height: 30,
                                          decoration: BoxDecoration(
                                            color: cColor.withValues(alpha: 0.14),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            failed
                                                ? (isVid ? Icons.missed_video_call_rounded : Icons.call_missed_rounded)
                                                : (isVid ? Icons.videocam_rounded : Icons.call_rounded),
                                            color: cColor,
                                            size: 17,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          label,
                                          style: TextStyle(
                                            color: p.text,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (timeText.isNotEmpty) ...[
                                          const SizedBox(width: 10),
                                          Text(
                                            timeText,
                                            style: TextStyle(color: p.muted, fontSize: 11),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            }
                            return Column(
                              children: [
                                if (showDay && dt != null)
                                  Container(
                                    margin: const EdgeInsets.symmetric(vertical: 10),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: p.sysPill,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      _dayLabel(dt),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                Dismissible(
                                  key: ValueKey('sw_$mid'),
                                  direction: DismissDirection.startToEnd,
                                  confirmDismiss: (_) async {
                                    setState(() => replyTarget = m);
                                    return false;
                                  },
                                  background: Align(
                                    alignment: Alignment.centerRight,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 16),
                                      child: Icon(Icons.reply_rounded, color: p.brand),
                                    ),
                                  ),
                                  child: RepaintBoundary(
                                    child: _buildBubbleRow(
                                      p: p,
                                      m: m,
                                      mine: mine,
                                      showSender: isGroup && !mine && !samePrev,
                                      showAvatar: !mine && hasTail,
                                      hasTail: hasTail,
                                      samePrev: samePrev,
                                      timeText: timeText,
                                      ts: ts,
                                      query: searchQ,
                                      maxWidth: maxBubbleWidth,
                                    ),
                                  ),
                                ),
                                if (('${m['mdact'] ?? ''}' == '1' || '${m['mdkey'] ?? ''}'.isNotEmpty) && !mine)
                                  _mdAlertActions(p, m),
                              ],
                            );
                          },
                        ),
                      ),
              ),

              // نوار پایین (فقط خواندنی برای کانال یا Composer Pill تلگرام)
              if (!_canPost)
                Container(
                  width: double.infinity,
                  color: p.surface,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Text(
                    tr('فقط مدیر، شورا و ادمین‌های این کانال می‌توانند پیام ارسال کنند'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: p.muted),
                  ),
                )
              else
                _buildComposer(p),
              const _ImeBottomSpacer(),
            ],
          ),

          // دکمه شناور پرش به آخرین پیام
          if (showScrollBottom)
            Positioned(
              left: 16,
              bottom: 84,
              child: FloatingActionButton.small(
                backgroundColor: p.surface,
                foregroundColor: p.muted,
                elevation: 4,
                onPressed: () {
                  scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOut,
                  );
                },
                child: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
            ),
        ],
        ),
      ),
    );
  }

  Widget _buildChannelExtras(TelegramPalette p) {
    final def = _currentDef;
    if (def == null) return const SizedBox.shrink();
    final isMember = ChannelRegistry.isMember(def, Session.myId) || Session.isAdmin;
    final elections = VotingRegistry.forChannel(def.id)
        .where((e) => e.status == 'open')
        .toList();
    final reqs = FundRegistry.reqs
        .where((r) =>
            FundRegistry.funds.any((f) => f.id == r.fundId && f.channelIds.contains(def.id)) &&
            FundRegistry.payments.where((pay) => pay.reqId == r.id && pay.payerId == Session.myId).isEmpty)
        .toList();

    if (isMember && elections.isEmpty && reqs.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: Column(
        children: [
          if (!isMember && def.mode == 'open')
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 6)],
              ),
              child: Row(
                children: [
                  Icon(Icons.group_add_rounded, color: p.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(trf('به «{0}» بپیوندید', [def.name]),
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: p.textStrong)),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.brand,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () async {
                      await ChannelRegistry.join(def, Session.myId);
                      _loadEntries();
                      _loadConversation(def.id);
                    },
                    child:       Text(tr('عضویت'), style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          for (final e in elections)
            TelegramElectionCard(
              election: e,
              canVote: isMember,
              canClose: ChannelRegistry.canManage(def, Session.myId, Session.isAdmin),
              p: p,
              onVote: (cand) async {
                await VotingRegistry.vote(e, Session.myId, cand);
                if (mounted) setState(() {});
              },
              onClose: () async {
                await VotingRegistry.close(e);
                if (mounted) setState(() {});
              },
            ),
          for (final r in reqs)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.unread.withValues(alpha: 0.4)),
              ),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.payments_rounded, color: p.unread),
                title: Text('💰 ${r.title}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: p.textStrong)),
                subtitle: Text(trf('{0} تومان', [toFaDigits(r.amount)]),
                    style: TextStyle(fontSize: 11, color: p.muted)),
                trailing: Icon(Icons.chevron_left_rounded, color: p.muted),
                onTap: () async {
                  try {
                    await funds_screen.loadLibrary();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(      SnackBar(content: Text(tr('بارگذاری انجام نشد. اتصال اینترنت را بررسی کنید.'))));
                    }
                    return;
                  }
                  if (!context.mounted) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => funds_screen.FundsScreen()),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _mdAlertActions(TelegramPalette p, Map<String, dynamic> m) {
    final uid = '${m['mduid'] ?? ''}';
    final key = '${m['mdkey'] ?? ''}';
    final model = '${m['mdmodel'] ?? ''}';
    final serial = '${m['mdserial'] ?? ''}';
    final du = '${m['mddu'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.verified_rounded, size: 16),
              label: Text(tr('خودم بودم')),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E9F4C),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(42),
              ),
              onPressed: () async {
                await Sessions.trustDevice(
                    uid: uid, deviceKey: key, model: model, serial: serial);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(tr('این دستگاه به دستگاه‌های مورد اعتماد شما اضافه شد.'))));
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.block_rounded, size: 16),
              label: Text(tr('من نبودم؛ بلاک شود (ورود غیرمجاز)')),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD32F2F),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(42),
              ),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: Text(tr('مسدودسازی دستگاه')),
                    content: Text(tr('این دستگاه فوراً مسدود می‌شود، نشست‌های آن از حساب خارج می‌شود و گزارش آن (کاربر، مدل دستگاه و زمان) برای مدیر ارسال خواهد شد. ادامه می‌دهید؟')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(tr('لغو'))),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(tr('بله، بلاک شود'))),
                    ],
                  ),
                );
                if (ok != true || !mounted) return;
                await Sessions.reportSuspectDevice(
                    uid: uid,
                    deviceKey: key,
                    model: model,
                    serial: serial,
                    du: du);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(tr('دستگاه مسدود شد و گزارش برای مدیر ارسال شد.'))));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubbleRow({
    required TelegramPalette p,
    required Map<String, dynamic> m,
    required bool mine,
    required bool showSender,
    required bool showAvatar,
    required bool hasTail,
    required bool samePrev,
    required String timeText,
    required int ts,
    required String query,
    required double maxWidth,
  }) {
    final mid = '${m['k'] ?? ''}';
    final isDel = '${m['dl'] ?? 0}' == '1';
    final text = '${m['x'] ?? m['body'] ?? ''}';
    final sender = '${m['n'] ?? ''}';
    final selected = selectedIds.contains(mid);
    final highlighted = highlightedMsgId == mid;
    final rx = reactionsMap[mid];
    final emojiOnly = !isDel &&
        '${m['img'] ?? ''}'.isEmpty &&
        '${m['aud'] ?? ''}'.isEmpty &&
        '${m['fil'] ?? ''}'.isEmpty &&
        m['poll'] == null &&
        '${m['rp'] ?? ''}'.isEmpty &&
        text.trim().isNotEmpty &&
        text.trim().characters.length <= 2 &&
        RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true).hasMatch(text.trim());

    final metaColor = mine ? p.outMeta : p.inMeta;
    final isRead = _otherSeen > 0 && _otherSeen >= ts;
    final isDelivered = _otherActive > 0 && _otherActive >= ts;
    final statusIcon = m['_failed'] == true
        ? Icons.error_outline_rounded
        : (m['_pending'] == true || m['_queued'] == true
            ? Icons.access_time_rounded
            : (isRead || isDelivered ? Icons.done_all_rounded : Icons.done_rounded));

    final metaRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if ('${m['ed'] ?? 0}' == '1')
          Text(tr('ویرایش‌شده '),
              style: TextStyle(fontSize: 9.5, fontStyle: FontStyle.italic, color: metaColor)),
        Text(timeText, style: TextStyle(fontSize: 10.5, color: metaColor)),
        if (mine) ...[
          const SizedBox(width: 3),
          Icon(
            statusIcon,
            size: 14,
            color: isRead ? p.brand : metaColor,
          ),
        ],
      ],
    );

    return GestureDetector(
      onLongPress: () => _showMsgMenu(m, p),
      onTap: () {
        if (selectMode) {
          setState(() {
            selected ? selectedIds.remove(mid) : selectedIds.add(mid);
            if (selectedIds.isEmpty) selectMode = false;
          });
        } else {
          _showMsgMenu(m, p);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: EdgeInsets.only(top: samePrev ? 2 : 7),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: selected || highlighted
              ? p.brand.withValues(alpha: highlighted ? 0.25 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisAlignment: mine ? MainAxisAlignment.start : MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (selectMode)
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 6),
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: p.brand,
                  size: 20,
                ),
              ),
            Flexible(
              child: Container(
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: emojiOnly
                    ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                    : const EdgeInsets.fromLTRB(11, 7, 11, 5),
                decoration: emojiOnly
                    ? null
                    : BoxDecoration(
                        color: mine ? p.outBubble : p.inBubble,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomRight: Radius.circular(mine && hasTail ? 2 : 16),
                          bottomLeft: Radius.circular(!mine && hasTail ? 2 : 16),
                        ),
                        border: Border.all(
                          color: Colors.black.withValues(alpha: p.dark ? 0.22 : 0.06),
                          width: 0.6,
                        ),
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...[
                      if ('${m['fw'] ?? ''}'.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            trf('↗ فوروارد شده از {0}', [m['fw']]),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: p.brand,
                            ),
                          ),
                        ),
                      if (showSender && sender.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _onSenderTap(m),
                            child: Text(
                              sender,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: TelegramPalette.senderColor('${m['i'] ?? sender}'),
                              ),
                            ),
                          ),
                        ),
                      if ('${m['rp'] ?? ''}'.isNotEmpty)
                        GestureDetector(
                          onTap: () => _jumpToMessage('${m['rp']}'),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: p.brand.withValues(alpha: mine && p.dark ? 0.16 : 0.09),
                              borderRadius: BorderRadius.circular(6),
                              border: Border(
                                right: BorderSide(color: mine && !p.dark ? p.outMeta : p.brand, width: 3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${m['rpn'] ?? ''}',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: mine && !p.dark ? p.outMeta : p.brand)),
                                Text('${m['rpx'] ?? ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11.5, color: metaColor)),
                              ],
                            ),
                          ),
                        ),
                      if ('${m['img'] ?? ''}'.isNotEmpty) ...[
                        TelegramMediaImage(name: '${m['img']}', url: '${m['aurl'] ?? ''}'),
                        const SizedBox(height: 4),
                      ],
                      if ('${m['aud'] ?? ''}'.isNotEmpty) ...[
                        TelegramVoiceBubble(
                          name: '${m['aud']}',
                          url: '${m['aurl'] ?? ''}',
                          mine: mine,
                          p: p,
                          durationSec: ((m['dur'] ?? 0) as num).toInt(),
                        ),
                        const SizedBox(height: 2),
                      ],
                      if ('${m['fil'] ?? ''}'.isNotEmpty) ...[
                        TelegramFileTile(
                          name: '${m['fil']}',
                          url: '${m['aurl'] ?? ''}',
                          label: '${m['filn'] ?? 'فایل'}',
                          mine: mine,
                          p: p,
                        ),
                        const SizedBox(height: 2),
                      ],
                      if (m['poll'] is Map)
                        TelegramPollCard(
                          poll: Map<String, dynamic>.from(m['poll'] as Map),
                          votes: pollVotesMap[mid] ?? const {},
                          myId: Session.myId,
                          p: p,
                          mine: mine,
                          onVote: (optId) async {
                            setState(() {
                              pollVotesMap.putIfAbsent(mid, () => {})[Session.myId] = optId;
                            });
                            if (activeChatId != 'local') {
                              await ChatService.postPollVote(
                                channel: activeChatId!,
                                pollKey: mid,
                                optionId: optId,
                                userId: Session.myId,
                              );
                            }
                          },
                        )
                      else if (emojiOnly)
                        Text(text.trim(), style: const TextStyle(fontSize: 44))
                      else if (text.isNotEmpty)
                        TelegramRichText(text: text, p: p, mine: mine, query: query),
                      if (rx != null && rx.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        TelegramReactionChips(
                          reactions: rx,
                          myId: Session.myId,
                          mine: mine,
                          p: p,
                          onToggle: (em) => _toggleReaction(mid, em),
                        ),
                      ],
                    ],
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        emojiOnly
                            ? Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                                decoration: BoxDecoration(
                                  color: p.sysPill,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: metaRow,
                              )
                            : metaRow,
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (!mine) ...[
              const SizedBox(width: 5),
              SizedBox(
                width: 30,
                child: showAvatar
                    ? UserAvatar(
                        pid: '${m['i'] ?? ''}',
                        name: () {
                          final pid = '${m['i'] ?? ''}';
                          final p = pid.isNotEmpty ? AppData.instance.byId(pid) : null;
                          final full = p?.displayName.trim() ?? '';
                          return full.isNotEmpty ? full : sender;
                        }(),
                        radius: 14,
                        onTap: () => _onSenderTap(m),
                      )
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(TelegramPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.black.withValues(alpha: p.dark ? 0.25 : 0.08),
                  width: 0.7,
                ),
              ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (replyTarget != null || editingId != null)
                      Container(
                        padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: p.borderSubtle)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 3,
                              height: 28,
                              decoration: BoxDecoration(
                                color: p.brand,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    editingId != null
                                        ? tr('ویرایش پیام')
                                        : trf('پاسخ به {0}', [replyTarget!['n'] ?? '']),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: p.brand,
                                    ),
                                  ),
                                  Text(
                                    editingId != null
                                        ? input.text
                                        : _previewOf(replyTarget),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: p.muted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.close_rounded, size: 18, color: p.muted),
                              onPressed: () => setState(() {
                                replyTarget = null;
                                if (editingId != null) input.clear();
                                editingId = null;
                              }),
                            ),
                          ],
                        ),
                      ),
                    if (recording)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: _cancelRecord,
                              child: Text(tr('لغو ضبط'),
                                  style: TextStyle(
                                      color: p.danger, fontWeight: FontWeight.bold)),
                            ),
                            const Spacer(),
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(color: p.danger, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              toFaDigits('${_recSec ~/ 60}:${(_recSec % 60).toString().padLeft(2, '0')}'),
                              style: TextStyle(fontWeight: FontWeight.bold, color: p.textStrong),
                            ),
                          ],
                        ),
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            icon: Icon(Icons.sentiment_satisfied_alt_rounded,
                                color: p.muted, size: 23),
                            onPressed: () async {
                              final em = await showTelegramEmojiPicker(context, p);
                              if (em != null) input.text = '${input.text}$em';
                            },
                          ),
                          Expanded(
                            child: TextField(
                              controller: input,
                              minLines: 1,
                              maxLines: 5,
                              style: TextStyle(fontSize: 14.5, color: p.text),
                              textInputAction: TextInputAction.newline,
                              decoration: InputDecoration(
                                hintText: activeChatId == 'local' ? tr('یادداشت…') : tr('پیام'),
                                hintStyle: TextStyle(color: p.muted, fontSize: 14.5),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.attach_file_rounded, color: p.muted, size: 22),
                            onPressed: () => _openAttachSheet(p),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder<bool>(
              valueListenable: _hasText,
              builder: (_, hasTextNow, __) {
                final showSend = hasTextNow || editingId != null || recording;
                return GestureDetector(
                  onTap: () {
                    if (recording) {
                      _toggleRecord();
                    } else if (hasTextNow || editingId != null) {
                      _sendText();
                    } else {
                      _toggleRecord();
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: recording ? p.danger : p.brand,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: (recording ? p.danger : p.brand).withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: sending
                        ? const Padding(
                            padding: EdgeInsets.all(13),
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(
                            showSend ? Icons.send_rounded : Icons.mic_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                  ),
                );
              },
            ),
          ],
        ),
      );
  }

  Future<void> _openAttachSheet(TelegramPalette p) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_rounded, color: p.brand),
              title: Text(tr('انتخاب عکس از گالری'), style: TextStyle(color: p.text)),
              onTap: () => Navigator.pop(ctx, 'img'),
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_rounded, color: p.brand),
              title: Text(tr('گرفتن عکس با دوربین'), style: TextStyle(color: p.text)),
              onTap: () => Navigator.pop(ctx, 'cam'),
            ),
            ListTile(
              leading: Icon(Icons.insert_drive_file_rounded, color: p.brand),
              title: Text(tr('ارسال فایل / سند'), style: TextStyle(color: p.text)),
              onTap: () => Navigator.pop(ctx, 'fil'),
            ),
            ListTile(
              leading: Icon(Icons.bar_chart_rounded, color: p.brand),
              title: Text(tr('ایجاد نظرسنجی در گفتگو'), style: TextStyle(color: p.text)),
              onTap: () => Navigator.pop(ctx, 'poll'),
            ),
            ListTile(
              leading: Icon(Icons.visibility_off_rounded, color: p.brand),
              title: Text(tr('درج متن مخفی (Spoiler)'), style: TextStyle(color: p.text)),
              onTap: () => Navigator.pop(ctx, 'spoiler'),
            ),
          ],
        ),
      ),
    );
    if (pick == null) return;
    // مجوز گروهی رسانه (سرور هم enforce می‌کند) — قبل از انتخاب فایل جلوی کاربر گرفته می‌شود
    await ChatService.refreshMediaPolicy();
    final pickCat = (pick == 'img' || pick == 'cam')
        ? 'img'
        : (pick == 'fil' ? 'fil' : null);
    if (pickCat != null && !ChatService.mediaCan(pickCat) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(pickCat == 'img'
              ? tr('ارسال عکس در حال حاضر برای شما فعال نیست')
              : tr('ارسال فایل در حال حاضر برای شما فعال نیست')),
        ),
      );
      return;
    }
    if (pick == 'img' || pick == 'cam') {
      final f = await ImagePicker().pickImage(
        source: pick == 'cam' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1280,
        imageQuality: 74,
      );
      if (f != null) await _sendMedia(await f.readAsBytes(), 'img');
    } else if (pick == 'fil') {
      final res = await FilePicker.platform.pickFiles(withData: true);
      if (res != null && res.files.isNotEmpty) {
        final pf = res.files.first;
        final bytes = pf.bytes ??
            (pf.path != null ? await File(pf.path!).readAsBytes() : null);
        if (bytes != null) {
          await _sendMedia(bytes, 'fil', fileName: pf.name);
        }
      }
    } else if (pick == 'poll') {
      await _sendPollDialog();
    } else if (pick == 'spoiler') {
      input.text = '${input.text}||متن مخفی||';
    }
  }

  String _dayLabel(DateTime dt) {
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return tr('امروز');
    }
    final yest = now.subtract(const Duration(days: 1));
    if (dt.year == yest.year && dt.month == yest.month && dt.day == yest.day) {
      return tr('دیروز');
    }
    return FundRegistry.faJalaliDate(dt);
  }
}

double min(double a, double b) => a < b ? a : b;

enum _CallIconKind { voice, video, group }

/// دکمهٔ تماس با آیکون برداری مستقل از فونت `MaterialIcons` تا روی هیچ دستگاه یا کش قدیمی ناپدید نشود.
class _HeaderCallButton extends StatelessWidget {
  final String tooltip;
  final Color bg;
  final Color color;
  final _CallIconKind kind;
  final VoidCallback onTap;

  const _HeaderCallButton({
    required this.tooltip,
    required this.bg,
    required this.color,
    required this.kind,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: CustomPaint(
                size: const Size(20, 20),
                painter: _CallVectorPainter(color: color, kind: kind),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImeBottomSpacer extends StatelessWidget {
  const _ImeBottomSpacer();

  @override
  Widget build(BuildContext context) {
    // فقط وقتی داخل HomeShell هستیم (تب گفتگو یا صفحه‌ی push‌شده با openView)
    // نوار ناوبری پایین زیر بدنه قرار دارد؛ در روت تمام‌صفحه‌ی چت (مثل
    // «پیام به مدیر» با Navigator.push) نوار پایینی وجود ندارد و ارتفاع آن
    // نباید از inset کیبورد کم شود، وگرنه باکس پیام زیر کیبورد می‌ماند.
    final inShell = ViewScope.maybeOf(context) != null;
    return ValueListenableBuilder<double>(
      valueListenable: ChatScreen.bottomBarHeight,
      builder: (ctx, barHeight, _) {
        final viewPadBottom = MediaQuery.viewPaddingOf(ctx).bottom;
        final ime = MediaQuery.viewInsetsOf(ctx).bottom;
        // ارتفاع نوار پایین: مقدار اندازه‌گیری‌شده‌ی واقعی، یا برآورد فلاتر
        // (kBottomNavigationBarHeight = 56 + پدینگ پایین سیستم) تا پیش از
        // اولین اندازه‌گیری هم فاصله‌ی کیبورد درست باشد.
        final effectiveBar = inShell
            ? (barHeight > 0 ? barHeight : 56.0 + viewPadBottom)
            : 0.0;
        var h = viewPadBottom;
        if (ime > 0) {
          final needed = ime - effectiveBar;
          if (needed > h) h = needed;
        }
        return SizedBox(height: h);
      },
    );
  }
}

class _CallVectorPainter extends CustomPainter {
  final Color color;
  final _CallIconKind kind;
  const _CallVectorPainter({required this.color, required this.kind});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    if (kind == _CallIconKind.voice) {
      // گوشی تماس برداری (مستقل از فونت)
      final p = Path()
        ..moveTo(6.6 * s, 10.8 * s)
        ..cubicTo(8.0 * s, 13.6 * s, 10.4 * s, 15.9 * s, 13.2 * s, 17.4 * s)
        ..lineTo(15.4 * s, 15.2 * s)
        ..cubicTo(15.7 * s, 14.9 * s, 16.1 * s, 14.8 * s, 16.5 * s, 15.0 * s)
        ..cubicTo(17.6 * s, 15.3 * s, 18.8 * s, 15.5 * s, 20.0 * s, 15.5 * s)
        ..cubicTo(20.6 * s, 15.5 * s, 21.0 * s, 15.9 * s, 21.0 * s, 16.5 * s)
        ..lineTo(21.0 * s, 20.0 * s)
        ..cubicTo(21.0 * s, 20.6 * s, 20.6 * s, 21.0 * s, 20.0 * s, 21.0 * s)
        ..cubicTo(10.6 * s, 21.0 * s, 3.0 * s, 13.4 * s, 3.0 * s, 4.0 * s)
        ..cubicTo(3.0 * s, 3.4 * s, 3.4 * s, 3.0 * s, 4.0 * s, 3.0 * s)
        ..lineTo(7.5 * s, 3.0 * s)
        ..cubicTo(8.1 * s, 3.0 * s, 8.5 * s, 3.4 * s, 8.5 * s, 4.0 * s)
        ..cubicTo(8.5 * s, 5.2 * s, 8.7 * s, 6.4 * s, 9.0 * s, 7.5 * s)
        ..cubicTo(9.1 * s, 7.9 * s, 9.0 * s, 8.3 * s, 8.8 * s, 8.6 * s)
        ..close();
      canvas.drawPath(p, fill);
    } else {
      // دوربین ویدیو (و به‌علاوه برای کنفرانس گروهی)
      final body = RRect.fromRectAndRadius(
        Rect.fromLTWH(2.5 * s, 6.0 * s, 13.5 * s, 12.0 * s),
        Radius.circular(2.6 * s),
      );
      canvas.drawRRect(body, stroke);
      final lens = Path()
        ..moveTo(16.2 * s, 10.2 * s)
        ..lineTo(21.2 * s, 7.2 * s)
        ..lineTo(21.2 * s, 16.8 * s)
        ..lineTo(16.2 * s, 13.8 * s)
        ..close();
      canvas.drawPath(lens, stroke);
      if (kind == _CallIconKind.group) {
        canvas.drawLine(Offset(9.25 * s, 9.2 * s), Offset(9.25 * s, 14.8 * s), stroke);
        canvas.drawLine(Offset(6.45 * s, 12.0 * s), Offset(12.05 * s, 12.0 * s), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CallVectorPainter old) =>
      old.color != color || old.kind != kind;
}
