import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'app_secret.dart';
import 'privacy.dart';
import 'profile_photo.dart';
import 'profile_photos.dart';
import 'photo_viewer.dart';
import 'reminders.dart';
import 'notif.dart';
import 'keepalive.dart';
import 'sessions.dart';
import 'channels.dart';
import 'chat_transport.dart';
import 'fcm_service.dart';
import 'presence_service.dart';
import 'server_clock.dart';
import 'call_launcher.dart';
import 'incoming_call.dart';
import 'invite_code.dart';
import 'contacts.dart';
import 'funds.dart';
import 'payment_gateway.dart';
import 'voting.dart';
import 'data.dart';
import 'family_echo.dart';
import 'session.dart';
import 'view_scope.dart';
import 'home_quick_actions.dart';
import 'home_navigation.dart';
import 'deferred_page.dart';
import 'theme.dart';
import 'updater.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/invite_gate_screen.dart';
import 'tree_screen.dart';
import 'tree_store.dart';
import 'screens/search_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/branches_screen.dart';
import 'stats_sheets.dart';
import 'security_settings.dart';
import 'screens/more_screen.dart';
import 'screens/person_screen.dart';
import 'screens/relation_screen.dart';
import 'screens/card_screen.dart';
import 'screens/book_screen.dart';

bool _automaticUpdateChecksEnabled = true;

/// Keep integration tests on the bundled data snapshot instead of letting a
/// network metadata refresh replace it while a UI scenario is running.
void disableAutomaticUpdateChecksForTesting() {
  _automaticUpdateChecksEnabled = false;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // خواندن زودهنگام تنظیمات اعلان تا قبل از اولین رندر اعمال شود
  // (جلوگیری از نمایش/اعمال پیش‌فرض «روشن» با وجود تنظیم کاربر)
  NotifService.loadSettings();
  // سرویس نگه‌داشتن اتصال در پس‌زمینه (اندروید) — اعلان‌ها همیشه برسند
  initKeepAlive();
  if (!kIsWeb) {
    try {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    } catch (_) {}
  }
  runApp(const BagzadehApp());
}

class _RightScrollbarBehavior extends MaterialScrollBehavior {
  const _RightScrollbarBehavior();

  @override
  Widget buildScrollbar(
      BuildContext context, Widget child, ScrollableDetails details) {
    if (details.controller == null ||
        details.direction == AxisDirection.left ||
        details.direction == AxisDirection.right) {
      return child;
    }
    return Scrollbar(
      controller: details.controller,
      scrollbarOrientation: ScrollbarOrientation.right,
      interactive: true,
      child: child,
    );
  }
}

class BagzadehApp extends StatelessWidget {
  const BagzadehApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'بگ‌زاده‌های بانه',
      debugShowCheckedModeBanner: false,
      theme: Brand.theme(),
      scrollBehavior: const _RightScrollbarBehavior(),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: const SplashGate(),
    );
  }
}

class SplashGate extends StatefulWidget {
  const SplashGate({super.key});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  String status = 'در حال آماده‌سازی…';
  double progress = 0.1;
  bool ready = false;
  bool unlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _setStep(String s, double p) async {
    if (!mounted) return;
    setState(() {
      status = s;
      progress = p;
    });
  }

  Future<void> _boot() async {
    unawaited(ChatBackendConfig.load());
    final appVersionFuture = Updater.loadAppVersion();
    await _setStep('در حال باز کردن اطلاعات خانواده…', 0.2);
    AppData.instance.setPassphrase(kAppSecret);
    // همهٔ آماده‌سازی‌های مستقل همزمان اجرا می‌شوند تا برنامه سریع بالا بیاید
    final dataFuture = AppData.instance.load(kAppSecret).catchError((_) {
      AppData.instance.ensureLoaded();
    });
    final prefsFuture = SharedPreferences.getInstance();
    final sessionFuture = Session.load();
    final blockedFuture = Sessions.deviceBlocked()
        .timeout(const Duration(seconds: 3), onTimeout: () => false);
    final prefs = await prefsFuture;
    await sessionFuture;
    // خودترمیمی نشست سرور: ورود سریع از کش توکن سرور نمی‌گیرد و کاربرِ
    // شناخته‌شده بدون توکن می‌ماند (اتصال WS بدون اعتبارنامه). اگر هویت
    // معلوم است ولی توکن خالی، یک‌بار نشست سرور صادر و ذخیره می‌شود.
    if (Session.myId.isNotEmpty &&
        (Session.authToken.isEmpty || Session.deviceCredential.isEmpty)) {
      unawaited(
        Sessions.deviceId()
            .then((du) => issueServerSession(
                  Session.myId,
                  entryMethod: Session.authToken.isEmpty
                      ? 'session_refresh'
                      : 'device_bootstrap',
                  deviceId: du,
                  deviceLabel: Sessions.deviceLabel(),
                ))
            .catchError((_) => null),
      );
    }
    var storedUnlock = prefs.getBool('unlocked') ?? false;
    final cachedMemberOk = prefs.getBool('cached_member_ok') ?? false;
    // بازشدن آنی برای کاربران واردشده در هر دو نسخه اندروید و وب!
    final fastResume = storedUnlock && cachedMemberOk && Session.myId.isNotEmpty;
    var member = cachedMemberOk;
    if (fastResume) {
      AppData.instance.ensureLoaded();
      dataFuture.then((_) async {
        Updater.dataVersionNotifier.value++;
        if (_automaticUpdateChecksEnabled) {
          unawaited(Updater.syncTreeOnEnter());
        }
        final checkedMember = isLineageMember(AppData.instance.byId(Session.myId));
        await prefs.setBool('cached_member_ok', checkedMember);
        // ورودِ قبلاً تأییدشده با چک عضویت روی دادهٔ محلی پس گرفته نمی‌شود؛
        // دادهٔ محلی ممکن است ناقص/قدیمی باشد و نباید باعث خروج خودکار شود.
      });
      blockedFuture.then((blk) async {
        if (blk && mounted) {
          await prefs.setBool('unlocked', false);
          await prefs.setBool('cached_member_ok', false);
          setState(() => unlocked = false);
        }
      });
      appVersionFuture.then((_) {
        if (mounted) Updater.dataVersionNotifier.value++;
      });
    } else {
      await dataFuture;
      await _setStep('در حال آماده‌سازی نشست کاربری…', 0.72);
      final mePerson = AppData.instance.byId(Session.myId);
      member = isLineageMember(mePerson);
      await prefs.setBool('cached_member_ok', member);
      if (storedUnlock && await blockedFuture) {
        storedUnlock = false;
        member = false;
        await prefs.setBool('unlocked', false);
        await prefs.setBool('cached_member_ok', false);
      }
      // احراز هویتِ قبلاً انجام‌شده هرگز بر اساس دادهٔ محلی باطل نمی‌شود؛
      // فقط مسدودسازی قطعی سرور (بالا) می‌تواند قفل کند.
      if (storedUnlock && Session.myId.isNotEmpty) member = true;
      appVersionFuture.then((_) {
        if (mounted) Updater.dataVersionNotifier.value++;
      });
    }
    if (!mounted) return;
    setState(() {
      ready = true;
      unlocked = storedUnlock && member;
      status = '';
    });
    // شجره‌نامه: از این پس مصاحبهٔ قدم‌به‌قدم در تب خودش؛
    // پرکردن اجباری بار اول حذف شد.
    // بارگذاری‌های شبکه‌ای در پس‌زمینه (بدون کندکردن شروع برنامه)
    // اجرای موازی تسک‌های پس‌زمینه تا عکس پروفایل و کانال‌ها فوری بارگذاری شوند
    Future.delayed(Duration(milliseconds: kIsWeb ? 300 : 0), () {
      unawaited(ProfilePhotos.load().catchError((_) {}));
      unawaited(ServerClock.init().catchError((_) {}));
      unawaited(ChannelRegistry.load().catchError((_) {}));
      unawaited(SecuritySettings.load().catchError((_) {}));
      unawaited(FundRegistry.load().catchError((_) {}));
      unawaited(ContactBook.load().catchError((_) {}));
      unawaited(Gateway.load().catchError((_) {}));
      unawaited(VotingRegistry.load()
          .then((_) => VotingRegistry.autoCloseDue())
          .catchError((_) {}));
      unawaited(NotifService.start().catchError((_) {}));
      unawaited(FcmService.init().catchError((_) {}));
      unawaited(PresenceService.start(isAppOpen: true).catchError((_) {}));
      unawaited(startKeepAlive().catchError((_) {}));
      unawaited(Sessions.recordLogin(
        uid: Session.myId,
        name: AppData.instance.byId(Session.myId)?.displayName ?? '',
      ).catchError((_) {}));
      unawaited(Reminders.scheduleList(AppData.instance.events).catchError((_) {}));
    });
    final lastRun = prefs.getString('last_run_version') ?? '';
    if (lastRun.isNotEmpty && lastRun != Updater.currentAppVersion) {
      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'به‌روزرسانی به نسخه‌ی ${Updater.currentAppVersion} با موفقیت اعمال شد ✓')));
      });
    }
    await prefs.setString('last_run_version', Updater.currentAppVersion);
    if (_automaticUpdateChecksEnabled) {
      // بررسی فوری و مستقیم تغییرات شجره‌نامه (فقط دلتا) در هر ورود
      Future.delayed(const Duration(milliseconds: 250), () {
        Updater.syncTreeOnEnter();
      });
      Future.delayed(const Duration(seconds: 5), () {
        Updater.checkAll();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: Brand.gradient),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Image.asset('assets/icon.png', width: 56, height: 56),
                ),
                const SizedBox(height: 18),
                const Text(
                  'بگ‌زاده‌های بانه',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'طایفه‌ی میر محمد خان',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: 210,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: Colors.white24,
                      valueColor:
                          const AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(status,
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13)),
              ],
            ),
          ),
        ),
      );
    }
    if (!unlocked) {
      return InviteGateScreen(
        key: UniqueKey(),
        onDone: () {
          if (mounted) {
            setState(() {
              unlocked = true;
            });
            unawaited(FcmService.syncToken().catchError((_) {}));
          }
        },
      );
    }
    return const HomeShell();
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int index = 0;
  final List<Widget> _stack = [];
  final List<int> _tabHistory = [0];
  Timer? _updateTimer;
  StreamSubscription<RealtimeEvent>? _rtSub;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  DateTime _lastUpdateCheck = DateTime.fromMillisecondsSinceEpoch(0);

  final GlobalKey _bottomBarKey = GlobalKey();

  /// ارتفاع واقعی نوار ناوبری پایین را پس از هر فریم اندازه می‌گیرد و به
  /// ChatScreen می‌دهد تا هنگام بازشدن کیبورد، بین باکس پیام و کیبورد
  /// فاصله‌ی خالیِ معادل ارتفاع نوار نیفتد (و باکس پیام زیر کیبورد نماند).
  void _measureBottomBar() {
    final ro = _bottomBarKey.currentContext?.findRenderObject();
    var h = 0.0;
    if (ro is RenderBox && ro.hasSize) h = ro.size.height;
    if ((ChatScreen.bottomBarHeight.value - h).abs() > 0.5) {
      ChatScreen.bottomBarHeight.value = h;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_setForegroundFlag(true));
    unawaited(Unread.refreshTotal());
    _rtSub = WsChatTransport.instance.events.listen(_handleGlobalRealtime);
    // تغییر شبکه (Wi-Fi↔موبایل/VPN): بازیابی فوری اتصال به‌جای انتظار واچ‌داگ
    _connSub = Connectivity().onConnectivityChanged.listen((_) {
      WsChatTransport.instance.onConnectivityChanged();
    }, onError: (_) {});
    _updateTimer =
        Timer.periodic(const Duration(minutes: 15), (_) => _maybeCheckUpdate());
  }

  Future<void> _setForegroundFlag(bool fg) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('app_in_foreground', fg);
    } catch (_) {}
  }

  void _handleGlobalRealtime(RealtimeEvent ev) {
    if (!mounted) return;
    if (ev.type == 'call_invite') {
      final fromUid = '${ev.data['from'] ?? ''}';
      final fromName = '${ev.data['name'] ?? 'عضو خانواده'}';
      final room = '${ev.data['room'] ?? ''}';
      final video = ev.data['video'] == true;
      if (fromUid.isEmpty || room.isEmpty || fromUid == Session.myId) return;
      final life = WidgetsBinding.instance.lifecycleState;
      if (life == AppLifecycleState.paused ||
          life == AppLifecycleState.inactive ||
          life == AppLifecycleState.hidden ||
          life == AppLifecycleState.detached) {
        NotifService.showIncomingCallNotification(
          fromName: fromName,
          video: video,
          room: room,
        );
      }
      IncomingCallOverlay.show(
        context,
        room: room,
        fromUid: fromUid,
        fromName: fromName,
        video: video,
      );
    } else if (ev.type == 'call_accept') {
      final room = '${ev.data['room'] ?? ''}';
      if (room.isNotEmpty) CallLauncher.markAccepted(room);
    } else if (ev.type == 'call_reject') {
      final room = '${ev.data['room'] ?? ''}';
      final fromUid = '${ev.data['from'] ?? ''}';
      final video = ev.data['video'] == true;
      IncomingCallOverlay.dismiss(room: room);
      CallLauncher.handleRemoteEnded(
        room: room,
        fromUid: fromUid,
        video: video,
        state: 'rejected',
        durationSec: 0,
      );
    } else if (ev.type == 'call_end') {
      final room = '${ev.data['room'] ?? ''}';
      final fromUid = '${ev.data['from'] ?? ''}';
      final video = ev.data['video'] == true;
      final dur = ((ev.data['dur'] ?? 0) as num).toInt();
      final state = '${ev.data['state'] ?? ''}';
      IncomingCallOverlay.dismiss(room: room);
      CallLauncher.handleRemoteEnded(
        room: room,
        fromUid: fromUid,
        video: video,
        state: state,
        durationSec: dur,
      );
    } else if (ev.type == 'state' &&
        WsChatTransport.instance.state.value == RealtimeState.connected &&
        _automaticUpdateChecksEnabled) {
      Updater.syncTreeOnEnter();
    } else if (ev.type == 'tree_updated' && _automaticUpdateChecksEnabled) {
      Updater.syncTreeOnEnter(force: true);
    } else if (ev.type == 'security_policy') {
      final pol = ev.data['policy'];
      if (pol is Map) {
        SecuritySettings.I.apply(Map<String, dynamic>.from(pol));
        Updater.dataVersionNotifier.value++;
        if (mounted) setState(() {});
      }
    } else if (ev.type == 'storage_alert' && Session.isAdmin) {
      final msg = '${ev.data['message'] ?? 'هشدار حافظه سرور'}';
      final level = '${ev.data['level'] ?? 'warn'}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 10),
          backgroundColor: level == 'critical' ? Colors.red.shade800 : Colors.orange.shade800,
          content: Text(msg),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    _rtSub?.cancel();
    _connSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_setForegroundFlag(true));
      unawaited(PresenceService.onAppResumed());
      _maybeCheckUpdate();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_setForegroundFlag(false));
      unawaited(PresenceService.onAppBackgrounded());
      // Flush the active interview draft when the app is backgrounded or closed.
      unawaited(TreeStore.save());
    }
  }

  void _maybeCheckUpdate() {
    if (!_automaticUpdateChecksEnabled) return;
    // هر بار کاربر به برنامه برگردد، بلافاصله فقط تغییرات شجره‌نامه چک می‌شود
    Updater.syncTreeOnEnter();
    final now = DateTime.now();
    if (now.difference(_lastUpdateCheck).inMinutes < 2) return;
    _lastUpdateCheck = now;
    Updater.checkAll();
  }

  void _pushView(Widget view) {
    setState(() => _stack.add(view));
  }

  void _popView() {
    setState(() {
      if (_stack.isNotEmpty) _stack.removeLast();
    });
  }

  bool get _canGoBack =>
      _stack.isNotEmpty || _tabHistory.length > 1 || index != 0;

  void _goBack() {
    // یک گام به عقب: اگر چتِ قابل‌مشاهده داخل مکالمه/انتخاب/جستجوست، اول همان را ببند
    final visible = _stack.isEmpty ? _tabScreen(index) : _stack.last;
    if (visible is ChatScreen && ChatScreen.consumeBack()) return;
    if (_stack.isNotEmpty) {
      _popView();
      return;
    }
    if (_tabHistory.length > 1) {
      setState(() {
        _tabHistory.removeLast();
        index = _tabHistory.last;
      });
      return;
    }
    if (index != 0) {
      setState(() {
        index = 0;
        _tabHistory
          ..clear()
          ..add(0);
      });
    }
  }

  void _selectTab(int i) {
    if (i == index) {
      if (_stack.isNotEmpty) setState(() => _stack.clear());
      return;
    }
    setState(() {
      _stack.clear();
      _tabHistory.add(i);
      index = i;
    });
  }

  void _goToHome() {
    setState(() {
      _stack.clear();
      index = 0;
      _tabHistory
        ..clear()
        ..add(0);
    });
  }

  void _goToMoreMenu() {
    setState(() {
      _stack.clear();
      if (_tabHistory.isEmpty || _tabHistory.last != 4) {
        _tabHistory.add(4);
      }
      index = 4;
    });
  }

  /// رفتن مستقیم به تب گفتگو (index=1) و بازکردن DM با uid سیگنال‌داده‌شده
  void _goToChat([String? uid]) {
    setState(() {
      _stack.clear();
      if (_tabHistory.isEmpty || _tabHistory.last != 1) {
        _tabHistory.add(1);
      }
      index = 1;
    });
    // پس از ساخت تب گفتگو، اگر uid سیگنال‌داده شد، آن را در تب گفتگو باز کن
    if (uid != null && uid.isNotEmpty) {
      ChatScreen.pendingDmUid = uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ChatScreen.openDmDirect(uid);
      });
    }
  }

  // Must stay aligned with BottomNavigationBar.items: خانه، گفتگو، جستجو، شجره‌نامه، بیشتر.
  static const screens = [
    HomeScreen(),
    ChatScreen(),
    SearchScreen(),
    RelationScreen(),
    MoreScreen(),
  ];

  Widget _tabScreen(int i) {
    // جایگاه شجره‌نامه (رابر با نسبت) — بعد از تکمیل، نسبت بازمی‌گردد
    if (i == 3) {
      return ValueListenableBuilder<bool>(
        valueListenable: TreeStore.complete,
        builder: (c, done, _) =>
            done ? const RelationScreen() : const TreeScreen(),
      );
    }
    return screens[i];
  }

  @override
  Widget build(BuildContext context) {
    final baseScreen = _tabScreen(index);
    // وقتی یک بین‌صفحه روی stack پا وجود دارد، تب اصلی را از tree حذف
    // نمی‌کنیم: آن را در لایه‌ی زیرین نگه می‌داریم تا وضعیتش (متن سرچ،
    // فهرست نتایج، فیلترهای پیشرفته) هنگام برگشت از بین‌صفحه حفظ شود.
    // در غیر این صورت StatefulWidgetِ تب (مثل صفحه‌ی جستجو) از بین
    // می‌رود و متنی که کاربر نوشتهبوده را به‌دلی حذف می‌کند.
    final content = _stack.isEmpty
        ? baseScreen
        : Stack(
            children: [
              baseScreen,
              ..._stack.map((w) => Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: w)),
            ],
          );
    final overlayWidget = _stack.isEmpty ? null : _stack.last;
    final fullScreen = overlayWidget != null &&
        (overlayWidget is AdminPanelScreen ||
            (overlayWidget is DeferredPage && overlayWidget.fullScreen));
    final chatActive = (index == 1 && _stack.isEmpty) ||
        (overlayWidget is ChatScreen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureBottomBar());
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _goBack();
      },
      child: ViewScope(
        push: _pushView,
        pop: _popView,
        goToHome: _goToHome,
        goToMoreMenu: _goToMoreMenu,
        goToChat: _goToChat,
        openChatDirect: (String uid) {
          // Fallback: وقتی تب گفتگو در دسترس نیست، مستقیم گفتگوی
          // خصوصی را push کن تا دکمه «گفت گو» از منو بی‌درنگ وارد مکالمه شود.
          _pushView(ChatScreen(dmPerson: uid));
        },
        depth: _stack.length,
        child: Scaffold(
          resizeToAvoidBottomInset: !chatActive,
          body: content,
          // نوار منوی پایین همیشه — حتی وقتی یک گفتگو باز است — دیده می‌شود.
          // پنهان‌کردن آن هنگام بازکردن مکالمه (از نسخهٔ ۱.۱۶.۸۷) کاربر را
          // به‌خصوص در وب دسکتاپ بدون راه برگشت به بقیهٔ تب‌ها گیر می‌انداخت و
          // «باکس منو پایین» دیده نمی‌شد. جابه‌جایی باکس پیام هنگام بازشدن
          // کیبورد در _ImeBottomSpacer با کسر ارتفاع واقعی همین نوار جبران
          // می‌شود تا نه فاصله‌ی خالی بیفتد و نه باکس پیام زیر کیبورد بماند.
          bottomNavigationBar: fullScreen
              ? null
              : ValueListenableBuilder<bool>(
                  valueListenable: TreeStore.complete,
                  builder: (c, done, _) => ValueListenableBuilder<bool>(
                    valueListenable: ChatThemeStore.darkMode,
                    builder: (c, chatDarkRaw, _) {
                      // نوار ناوبری فقط وقتی تب «گفتگو» و حالت تاریک چت فعال است تاریک می‌شود
                      final chatDark = chatDarkRaw && index == 1;
                      return BottomNavigationBar(
                        key: _bottomBarKey,
                        currentIndex: index,
                        onTap: _selectTab,
                        backgroundColor:
                            chatDark ? const Color(0xFF17212B) : null,
                        selectedItemColor:
                            chatDark ? Colors.white : null,
                        unselectedItemColor:
                            chatDark ? const Color(0xFF7F91A4) : null,
                        items: [
                          BottomNavigationBarItem(
                              icon: Icon(Icons.home_rounded), label: 'خانه'),
                          BottomNavigationBarItem(
                              icon: ValueListenableBuilder<int>(
                                // با هر پیام تازه (در هر صفحه‌ای از برنامه) نشان گفتگو بدون ساخت Future تازه می‌شود
                                valueListenable: Unread.totalCount,
                                builder: (c, n, _) => Badge(
                                  isLabelVisible: n > 0,
                                  label: Text('$n'),
                                  child: const Icon(Icons.forum_rounded),
                                ),
                              ),
                              label: 'گفتگو'),
                          BottomNavigationBarItem(
                              icon: Icon(Icons.search_rounded), label: 'جستجو'),
                          BottomNavigationBarItem(
                              icon: Icon(done
                                  ? Icons.link_rounded
                                  : Icons.account_tree_rounded),
                              label: done ? 'نسبت' : 'شجره‌نامه'),
                          BottomNavigationBarItem(
                              icon: Icon(Icons.grid_view_rounded), label: 'بیشتر'),
                        ],
                      );
                    },
                  ),
                ),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? myId;
  Person? me;

  @override
  void initState() {
    super.initState();
    _loadMe();
    Updater.dataVersionNotifier.addListener(_refresh);
  }

  @override
  void dispose() {
    Updater.dataVersionNotifier.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      if (myId != null && myId!.isNotEmpty) {
        me = AppData.instance.byId(myId!);
      }
    });
  }

  Future<void> _syncSite(BuildContext ctx) async {
    // از همان لحظهٔ اول چراغ سایت در حال کار شود تا کاربر ببیند تلاشی در
    // جریان است (قبلاً هیچ علامتی دیده نمی‌شد).
    FamilyEchoSync.status.value = 'در حال دریافت…';
    ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('در حال دریافت آخرین تغییرات از سایت…')));
    if (Updater.feConfig == null) {
      await Updater.checkAll();
    }
    await Updater.syncFamilyEchoNow(manual: true);
    if (!mounted) return;
    setState(() {});
    final s = FamilyEchoSync.status.value;
    ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(content: Text(s.isEmpty ? 'بروزرسانی انجام شد ✓' : s)));
  }

  String _sizeText(int bytes) {
    if (bytes <= 0) return 'نامشخص';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} کیلوبایت';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} مگابایت';
  }

  Future<void> _startUpdate(BuildContext ctx, String url) async {
    if (Updater.canDeltaUpdateFromCurrent && !Updater.deltaUpdateFailed) {
      await Updater.downloadPatchAndInstall();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (dialogContext) => AlertDialog(
        title: const Text('بستهٔ تغییرات در دسترس نیست'),
        content: Text(
          'برای نسخهٔ نصب‌شده بستهٔ تغییرات معتبر در دسترس نیست یا اعمال آن ناموفق بوده است. برای جلوگیری از مصرف ناخواستهٔ اینترنت، فایل کامل خودکار دریافت نمی‌شود.\n\n'
          'حجم فایل کامل: ${_sizeText(Updater.apkSizeBytes)}\n\n'
          'آیا مایلید با تأیید خودتان نسخهٔ کامل را دانلود کنید؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('بعداً'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأیید و دانلود کامل'),
          ),
        ],
      ),
    );
    if (confirmed == true && ctx.mounted) {
      await Updater.downloadAndInstall(url);
    }
  }

  Future<void> _checkUpdates(BuildContext ctx) async {
    ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('در حال بررسی به‌روزرسانی‌ها…')));
    await Updater.checkAll(forceFeSync: true);
    if (!ctx.mounted) return;
    setState(() {});
    final state = Updater.checkState.value;
    final url = Updater.updateDownloadUrl.value;
    if (state == 'error') {
      ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
          content: Text(
              'بررسی به‌روزرسانی ممکن نشد — اتصال اینترنت را بررسی کنید و دوباره تلاش کنید.')));
      return;
    }
    if (url != null && url.isNotEmpty) {
      final deltaSize =
          Updater.deltaUpdateFailed ? null : Updater.deltaSizeForCurrent();
      final label = deltaSize != null
          ? 'بستهٔ تغییرات (${_sizeText(deltaSize)}) آمادهٔ دریافت است.'
          : 'بستهٔ تغییرات سازگار در دسترس نیست؛ فایل کامل فقط با تأیید شما دریافت می‌شود.';
      showDialog<void>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          title: const Text('نسخهٔ جدید موجود است'),
          content: Text(label),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بعداً'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                await _startUpdate(ctx, url);
              },
              child: const Text('به‌روزرسانی'),
            ),
          ],
        ),
      );
    } else {
      // اگر همگام‌سازی سایت شکست خورده باشد، نباید پیام «همه‌چیز به‌روز»
      // گمراه‌کننده باشد — علت دقیق نشان داده می‌شود.
      final fe = FamilyEchoSync.status.value;
      final feOk = fe.contains('✓') || fe.contains('به‌روز است');
      final msg = (fe.isNotEmpty && !feOk)
          ? 'نسخهٔ برنامه به‌روز است، اما همگام‌سازی سایت انجام نشد:\n$fe\n(${Updater.dataInfo})'
          : 'همه‌چیز به‌روز است ✓ (${Updater.dataInfo})';
      ScaffoldMessenger.of(ctx)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _loadMe() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('my_id');
    setState(() {
      myId = id;
      me = (id != null && id.isNotEmpty) ? AppData.instance.byId(id) : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = AppData.instance;
    final topPad = MediaQuery.paddingOf(context).top;
    return RepaintBoundary(
      key: const ValueKey('HomeScreen'),
      child: ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: Brand.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(20, topPad > 0 ? topPad + 14 : 22, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  UpdatePill(onTap: () => _checkUpdates(context)),
                  const SizedBox(width: 8),
                  SiteSyncPill(onTap: () => _syncSite(context)),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child:
                        Image.asset('assets/icon.png', width: 28, height: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'بگ‌زاده‌های بانه',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          me != null
                              ? 'درود، ${shortName(me!.displayName)} عزیز'
                              : 'طایفه‌ی میر محمد خان',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // ۴ چیپ در یک ردیف، هم‌عرض و فیت از گوشه تا گوشهٔ کارت —
              // برچسب‌ها توضیحی‌اند: «کل شجره‌نامه»، «شاخه‌های خاندان» و…
              Row(
                children: [
                  Expanded(
                    child: _statChip('${data.persons.length} نفر',
                        'کل شجره‌نامه'),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _statChip('${data.clans.length} شاخه',
                        'شاخه‌های خاندان',
                        onTap: () =>
                            openView(context, const BranchesScreen())),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: _statChip('${data.paternalCount} نفر',
                        'نوهٔ میرمحمدخان',
                        onTap: () => showPaternalStatsSheet(context)),
                  ),
                  if (me?.rootDistance != null) ...[
                    const SizedBox(width: 7),
                    Expanded(
                      child: _statChip('${me!.rootDistance} نسل',
                          'تا میرمحمدخان',
                          onTap: () => showGenerationStatsSheet(context)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        ValueListenableBuilder<String?>(
          valueListenable: Updater.updateDownloadUrl,
          builder: (ctx, url, _) {
            if (url == null || url.isEmpty) return const SizedBox.shrink();
            return ValueListenableBuilder<String>(
              valueListenable: Updater.updateStatus,
              builder: (ctx2, status, __) {
                final busyNow = status.startsWith('در حال');
                final deltaSize = Updater.deltaSizeForCurrent();
                final subtitle = status.isNotEmpty
                    ? status
                    : deltaSize != null
                        ? 'بستهٔ تغییرات (${_sizeText(deltaSize)}) آماده است؛ لمس برای دریافت'
                        : 'فایل کامل (${_sizeText(Updater.apkSizeBytes)}) فقط با تأیید شما دانلود می‌شود';
                return Card(
                  color: const Color(0xFFFFF6E5),
                  child: ListTile(
                    leading: busyNow
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Brand.coral))
                        : const Icon(Icons.system_update_rounded,
                            color: Brand.coral),
                    title: Text(
                        busyNow
                            ? 'در حال به‌روزرسانی…'
                            : 'نسخه‌ی جدید موجود است',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      subtitle,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: busyNow ? null : () => _startUpdate(ctx2, url),
                  ),
                );
              },
            );
          },
        ),
        const SizedBox(height: 8),
        if (me != null)
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Brand.teal.withOpacity(0.4)),
            ),
            child: ListTile(
              leading: GestureDetector(
                onTap: () async {
                  final existing = await ProfilePhoto.path();
                  if (existing != null && mounted) {
                    final choice = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading:
                                  const Icon(Icons.open_in_full_rounded),
                              title: const Text('باز کردن عکس'),
                              onTap: () => Navigator.pop(ctx, 'open'),
                            ),
                            ListTile(
                              leading: const Icon(Icons.photo_camera_rounded),
                              title: const Text('تغییر عکس پروفایل'),
                              onTap: () => Navigator.pop(ctx, 'change'),
                            ),
                            ListTile(
                              leading: const Icon(Icons.delete_outline_rounded,
                                  color: Brand.coral),
                              title: const Text('حذف کامل عکس پروفایل',
                                  style: TextStyle(color: Brand.coral)),
                              onTap: () => Navigator.pop(ctx, 'remove'),
                            ),
                          ],
                        ),
                      ),
                    );
                    if (choice == 'remove') {
                      await ProfilePhoto.clear();
                      if (mounted) setState(() {});
                      return;
                    }
                    if (choice == 'open') {
                      final photo = await ProfilePhoto.path();
                      if (photo != null && mounted) {
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => PhotoViewerScreen(
                                    path: photo,
                                    title: 'عکس پروفایل')));
                      }
                      return;
                    }
                    if (choice != 'change') return;
                  }
                  final p = await ProfilePhoto.pickAndSave(context);
                  if (p != null && mounted) setState(() {});
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.2),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withOpacity(0.18),
                              blurRadius: 8,
                              offset: const Offset(0, 2)),
                        ],
                      ),
                      child: MyAvatar(
                          radius: 27,
                          letter: me!.displayName.characters.first,
                          letterSize: 21),
                    ),
                    Positioned(
                      left: -4,
                      bottom: -4,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                            color: Brand.coral, shape: BoxShape.circle),
                        child: const Icon(Icons.camera_alt_rounded,
                            size: 11, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              title: Text(me!.displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(data.describe(me!)),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(Icons.touch_app_rounded,
                          size: 13, color: Brand.teal),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'برای مشاهدهٔ کامل پروفایل ضربه بزنید',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: Brand.teal,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              trailing: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Brand.teal.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('پروفایل',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Brand.teal)),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_left_rounded,
                        size: 16, color: Brand.teal),
                  ],
                ),
              ),
              onTap: () => openView(context, PersonScreen(personId: me!.id)),
            ),
          ),
        if (me != null && _familyOf(data, me!).isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 2),
            child: Row(
              children: const [
                Icon(Icons.family_restroom_rounded,
                    size: 18, color: Brand.teal),
                SizedBox(width: 6),
                Text('خانواده‌ی من',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Brand.navy)),
              ],
            ),
          ),
          SizedBox(
            height: 76,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              children: [
                for (final rel in _familyOf(data, me!))
                  GestureDetector(
                    onTap: () =>
                        openView(context, PersonScreen(personId: rel.id)),
                    child: Container(
                      width: 88,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE0DAD2)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: Brand.teal.withOpacity(0.15),
                            child: Text(rel.displayName.characters.first,
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Brand.navy,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            rel.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9.5),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
          child: Row(
            children: const [
              Icon(Icons.auto_awesome_rounded, size: 18, color: Brand.coral),
              SizedBox(width: 6),
              Text('دسترسی سریع',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Brand.navy)),
            ],
          ),
        ),
        const SizedBox(height: 4),
        HomeQuickActions(
          onSelectTab: _go,
          onRelation: () => openView(context, const RelationScreen()),
          onCard: () => openView(context, const CardScreen()),
          onBook: () => openView(context, const BookScreen()),
        ),
        const SizedBox(height: 10),
        if (data.events.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
            child: Row(
              children: const [
                Icon(Icons.event_rounded, size: 18, color: Brand.teal),
                SizedBox(width: 6),
                Text('برنامه‌های پیش رو',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Brand.navy)),
              ],
            ),
          ),
          for (final e in data.events.take(3))
            Card(
              child: ListTile(
                leading:
                    const Icon(Icons.calendar_month_rounded, color: Brand.teal),
                title: Text('${e['title']}'),
                subtitle: Text('${e['date'] ?? ''} ${e['place'] ?? ''}',
                    style: const TextStyle(fontSize: 12)),
              ),
            ),
        ],
        Card(
          color: const Color(0xFFEAF4F2),
          child: ListTile(
            leading: const Icon(Icons.lightbulb_rounded, color: Brand.teal),
            title: const Text('با این برنامه چه می‌توان کرد؟',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: const Text(
                'جستجوی اعضا، شناخت نسبت‌ها، شجره‌ی کامل، شناسنامه‌ی خانوادگی، گفتگو و برنامه‌های طایفه',
                style: TextStyle(fontSize: 11, height: 1.7)),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => showAboutSheet(context),
          ),
        ),
        const SizedBox(height: 24),
      ],
    ),
    );
  }

  List<Person> _familyOf(AppData data, Person me) {
    final out = <Person>[];
    void add(String id) {
      if (id.isEmpty) return;
      final q = data.byId(id);
      if (q != null && !out.any((x) => x.id == q.id)) out.add(q);
    }

    add(me.fatherId);
    add(me.motherId);
    add(me.partnerId);
    for (final k in data.childrenIds(me.id)) {
      add(k);
    }
    for (final k in data.siblingsIds(me.id)) {
      add(k);
    }
    return out;
  }

  void _go(HomeTab tab) {
    final state = context.findAncestorStateOfType<_HomeShellState>();
    state?._selectTab(tab.index);
  }

  Widget _statChip(String v, String label, {VoidCallback? onTap}) {
    final tappable = onTap != null;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(tappable ? 0.22 : 0.16),
        borderRadius: BorderRadius.circular(13),
        // چیپ‌های قابل باز شدن کادر روشن‌تر + حاشیهٔ نقطه‌چین دارند تا
        // کاربر بفهمد کلیک‌پذیرند
        border: tappable
            ? Border.all(color: Colors.white.withOpacity(0.65), width: 1)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(v,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15)),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                        color: tappable ? Colors.white : Colors.white70,
                        fontSize: 10)),
                if (tappable) ...[
                  const SizedBox(width: 1),
                  const Icon(Icons.chevron_left_rounded,
                      size: 12, color: Colors.white70),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (!tappable) return chip;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: chip,
    );
  }
}

class UpdatePill extends StatelessWidget {
  final VoidCallback onTap;
  const UpdatePill({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: Updater.phase,
      builder: (ctx, phase, _) => ValueListenableBuilder<String>(
      valueListenable: Updater.checkState,
      builder: (ctx, state, _) {
        Color dot;
        String label;
        Widget icon;
        switch (state) {
          case 'checking':
            dot = Colors.amber;
            label = phase.isNotEmpty ? phase : 'در حال بررسی…';
            icon = const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white));
            break;
          case 'update':
            dot = Colors.orange;
            label = 'نسخه جدید';
            icon = const Icon(Icons.system_update_rounded,
                size: 15, color: Colors.white);
            break;
          case 'error':
            dot = Colors.grey;
            label = 'نسخه ${Updater.currentAppVersion}';
            icon = const Icon(Icons.wifi_off_rounded,
                size: 14, color: Colors.white70);
            break;
          default:
            dot = Colors.greenAccent;
            label = 'نسخه ${Updater.currentAppVersion}';
            icon = const Icon(Icons.auto_awesome_rounded,
                size: 14, color: Colors.white);
        }
        return GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.16),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                Text(label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                const SizedBox(width: 6),
                icon,
              ],
            ),
          ),
        );
      },
      ),
    );
  }
}

class SiteSyncPill extends StatelessWidget {
  final VoidCallback onTap;
  const SiteSyncPill({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: FamilyEchoSync.status,
      builder: (ctx, status, _) {
        final busy = status.contains('در حال') || status.contains('دریافت');
        final ok = status.contains('✓') || status.contains('به‌روز است');
        final err = status.contains('نشد') ||
            status.contains('خطا') ||
            status.contains('نیست') ||
            status.contains('برقرار نشد');
        return GestureDetector(
          onTap: busy ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.16),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: busy
                        ? Colors.amber
                        : ok
                            ? Colors.greenAccent
                            : err
                                ? Colors.redAccent
                                : Colors.white70,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(busy ? 'در حال دریافت…' : 'به‌روزرسانی شجره',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold)),
                const SizedBox(width: 5),
                Icon(
                    busy
                        ? Icons.hourglass_top_rounded
                        : Icons.cloud_sync_rounded,
                    size: 15,
                    color: Colors.white),
              ],
            ),
          ),
        );
      },
    );
  }
}
