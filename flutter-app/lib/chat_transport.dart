import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'net_client.dart';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_secret.dart';
import 'crypto.dart';
import 'server_clock.dart';
import 'session.dart';
import 'net_resilience.dart';

/// تنظیمات اتصال سرور چت لحظه‌ای (WebSocket).
/// اگر خالی باشد، فقط اتصال لحظه‌ای غیرفعال می‌شود و برنامه روی
/// همگام‌سازی REST خودمان می‌ماند. آدرس با `--dart-define=CHAT_WS_URL=...`
/// یا از پنل مدیر تنظیم می‌شود.
class ChatBackendConfig {
  static const String _kWsUrlPref = 'chat_ws_url';
  static const String _kApiUrlPref = 'chat_api_url';
  // پیش‌فرض داخلیِ سرور خودمان — حتی بدون --dart-define هم ارتباط برقرار باشد
  static const String _compiledWs = String.fromEnvironment('CHAT_WS_URL',
      defaultValue: 'wss://shajare.payeshschool.ir/ws');
  static const String _compiledApi = String.fromEnvironment('CHAT_API_URL',
      defaultValue: 'https://shajare.payeshschool.ir/api');

  static String? _wsUrl = _compiledWs;
  static String? _apiUrl = _compiledApi;

  /// میزبان‌های کاندید روی همان سرور (اصلی + آینه).
  /// روی بعضی شبکه‌ها/اپراتورها یک دامنه دچار اختلال یا فیلتر DNS/SNI می‌شود
  /// (علائم: خطای کامل مرورگر، یا بالا آمدن صفحه ولی وصل‌نشدن چت و شجره)؛
  /// در این حالت برنامه خودکار به میزبان دوم سوییچ می‌کند. هر دو مسیر
  /// مستقیم به همان سرور خودمان‌اند و هیچ واسطه‌ای در کار نیست.
  static const List<String> candidateHosts = [
    'shajare.payeshschool.ir',
    'bagzadeh.payeshschool.ir',
    // مسیر آخر: IP مستقیم سرور (بدون دامنه و بدون SNI دامنه)؛ روی بعضی
    // شبکه‌ها و VPNها اتصال به هر دو دامنه reset می‌شود ولی مسیر IP سالم است
    // (روی گوشی واقعی با Lantern روشن دقیقاً همین اتفاق می‌افتاد).
    '85.133.145.228',
  ];
  static const String _kHostPref = 'api_host_chosen_v1';
  static String? _chosenHost;
  static bool _adminOverride = false;
  static Future<void>? _probeFuture;
  static DateTime? _lastProbeAt;
  // کش پروب هوشمند: بعد از موفقیت ۳۰۰ ثانیه (شبکه پایدار)، بعد از ناکامی کامل ۵ ثانیه.
  static Duration _probeCacheTtl = const Duration(seconds: 45);

  /// اگر هنگام بیلد، آدرس سفارشی غیر از پیش‌فرض داده شده باشد (تست/سرور دیگر)،
  /// جست‌وجوی خودکار میزبان خاموش می‌شود.
  static bool get _explicitCustom =>
      _compiledApi.isNotEmpty &&
      _compiledApi != 'https://shajare.payeshschool.ir/api';

  static List<String> _orderedHosts() {
    final ordered = <String>[];
    // وب: میزبانی که صفحه از آن باز شده اولویت دارد (مثلاً کاربر با لینک آینه آمده)
    final baseHost = Uri.base.host;
    if (candidateHosts.contains(baseHost)) ordered.add(baseHost);
    final chosen = _chosenHost;
    if (chosen != null &&
        candidateHosts.contains(chosen) &&
        !ordered.contains(chosen)) {
      ordered.add(chosen);
    }
    for (final h in candidateHosts) {
      if (!ordered.contains(h)) ordered.add(h);
    }
    return ordered;
  }

  static void _applyHost(String host) {
    _chosenHost = host;
    _apiUrl = 'https://$host/api';
    _wsUrl = 'wss://$host/ws';
  }

  static Future<int?> _probeHostMs(String host) async {
    final sw = Stopwatch()..start();
    try {
      final resp = await Net.client.get(Uri.parse('https://$host/health'))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return sw.elapsedMilliseconds;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _runProbe(SharedPreferences prefs) async {
    final ordered = _orderedHosts();
    // پروب موازی هر سه میزبان (Happy Eyeballs): اولین موفقیت برنده است و
    // بقیه رها می‌شوند (raceProbeWinner)؛ میزبان مقدم‌تر در صورت نزدیکی
    // زمانی (تا ۲۵۰ms) ترجیح دارد تا انتخاب بین میزبان‌های هم‌سرعت نوسان نکند.
    final winner = await raceProbeWinner(ordered, _probeHostMs);
    _lastProbeAt = DateTime.now();
    if (winner != null) {
      _applyHost(winner);
      _probeCacheTtl = const Duration(seconds: 300);
      try {
        await prefs.setString(_kHostPref, winner);
      } catch (_) {}
      return;
    }
    _probeCacheTtl = const Duration(seconds: 5);
    // هیچ میزبانی جواب نداد: انتخاب قبلی (یا اصلی) می‌ماند تا تلاش بعدی
    final keep = _chosenHost;
    if (keep == null || !candidateHosts.contains(keep)) {
      _applyHost(candidateHosts.first);
    } else {
      _applyHost(keep);
    }
  }

  static Future<void> load({bool reprobe = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final savedWs = (prefs.getString(_kWsUrlPref) ?? '').trim();
    final savedApi = (prefs.getString(_kApiUrlPref) ?? '').trim();
    _adminOverride = savedWs.isNotEmpty || savedApi.isNotEmpty;
    if (_adminOverride || _explicitCustom) {
      _wsUrl = savedWs.isNotEmpty
          ? savedWs
          : (_compiledWs.isNotEmpty ? _compiledWs : null);
      _apiUrl = savedApi.isNotEmpty
          ? savedApi
          : (_compiledApi.isNotEmpty ? _compiledApi : null);
      return;
    }
    // بدون دخالت مدیر: میزبان برندهٔ پروب قبلی (ذخیره‌شده) فوراً اعمال می‌شود
    final savedHost = (prefs.getString(_kHostPref) ?? '').trim();
    if (savedHost.isNotEmpty && candidateHosts.contains(savedHost)) {
      _chosenHost = savedHost;
    }
    if (_chosenHost != null) _applyHost(_chosenHost!);
    // سنجش زندهٔ میزبان‌ها (کش هوشمند پروب؛ با reprobe همیشه تازه)
    final now = DateTime.now();
    final fresh = _lastProbeAt != null &&
        _chosenHost != null &&
        now.difference(_lastProbeAt!) < _probeCacheTtl;
    if (reprobe || !fresh) {
      _probeFuture ??=
          _runProbe(prefs).whenComplete(() => _probeFuture = null);
      await _probeFuture;
    }
  }

  /// فراخوانی هنگام قطع‌وصلی مکرر اتصال: انتخاب میزبان را از نو بسنج
  /// تا اگر میزبان فعلی روی این شبکه مرده باشد، روی آینه ادامه دهیم.
  static Future<void> refreshReachable() => load(reprobe: true);

  /// رفتن مستقیم به میزبان بعدی کاندیدها (بدون پروب)؛ failover سریع
  /// WebSocket وقتی میزبان فعلی روی این شبکه مرده است. null یعنی مسیر
  /// سفارشی/دستی فعال است و میزبان نباید عوض شود.
  static String? advanceToNextHost() {
    if (_adminOverride || _explicitCustom) return null;
    final list = candidateHosts;
    if (list.isEmpty) return null;
    final cur = _chosenHost;
    final idx = cur == null ? -1 : list.indexOf(cur);
    final next = list[(idx + 1) % list.length];
    _applyHost(next);
    _lastProbeAt = DateTime.now();
    _probeFuture = null;
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString(_kHostPref, next);
      } catch (_) {}
    }();
    return next;
  }

  static String? get wsUrl => (_wsUrl != null && _wsUrl!.isNotEmpty)
      ? _wsUrl
      : (_compiledWs.isNotEmpty ? _compiledWs : null);
  static String? get apiUrl => (_apiUrl != null && _apiUrl!.isNotEmpty)
      ? _apiUrl
      : (_compiledApi.isNotEmpty ? _compiledApi : null);
  static bool get hasRealtimeServer => wsUrl != null;

  static Future<void> setEndpoints({String? ws, String? api}) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanWs = (ws ?? '').trim();
    final cleanApi = (api ?? '').trim();
    await prefs.setString(_kWsUrlPref, cleanWs);
    await prefs.setString(_kApiUrlPref, cleanApi);
    // با تغییر/پاک‌شدن آدرس دستی، انتخاب خودکار میزبان از نو انجام شود
    _chosenHost = null;
    _lastProbeAt = null;
    try {
      await prefs.remove(_kHostPref);
    } catch (_) {}
    _wsUrl = cleanWs.isNotEmpty
        ? cleanWs
        : (_compiledWs.isNotEmpty ? _compiledWs : null);
    _apiUrl = cleanApi.isNotEmpty
        ? cleanApi
        : (_compiledApi.isNotEmpty ? _compiledApi : null);
  }

  /// استخراج خودکار آدرس REST از روی آدرس WebSocket در صورت خالی بودن apiUrl
  static String? resolvedApiBase() {
    final a = apiUrl;
    if (a != null && a.isNotEmpty) return a.replaceAll(RegExp(r'/+$'), '');
    final w = wsUrl;
    if (w != null && w.isNotEmpty) {
      var u = w;
      if (u.startsWith('wss://')) u = 'https://${u.substring(6)}';
      if (u.startsWith('ws://')) u = 'http://${u.substring(5)}';
      u = u.replaceAll(RegExp(r'/ws/?$'), '');
      return u.replaceAll(RegExp(r'/+$'), '');
    }
    return _compiledApi.isNotEmpty
        ? _compiledApi.replaceAll(RegExp(r'/+$'), '')
        : null;
  }
}

enum RealtimeState { disconnected, connecting, connected, fallback }

/// رویدادهای بلادرنگ دریافتی از لایهٔ شبکه
class RealtimeEvent {
  final String type; // message | typing | presence | read | pin | reaction | poll_vote | state
  final String channel;
  final Map<String, dynamic> data;
  final int ts;
  const RealtimeEvent({
    required this.type,
    required this.channel,
    required this.data,
    required this.ts,
  });
}

/// لایهٔ انتقال بلادرنگ با رمزنگاری سرتاسری (E2EE) و اتصال مجدد خودکار
class WsChatTransport {
  static final WsChatTransport instance = WsChatTransport._();
  WsChatTransport._();

  WebSocketChannel? _ws;
  bool _open = false;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  int _retryAttempt = 0;
  String _userId = '';
  Future<void>? _connecting;
  // محل ساخت کانال WS؛ در تست واحد با کانال جعلی جایگزین می‌شود
  WebSocketChannel Function(Uri) wsConnector = WebSocketChannel.connect;
  int _lastSeenMs = 0;
  int _connectedAtMs = 0;
  final Map<String, Completer<bool>> _pendingAcks = {};
  String lastSendError = '';
  // سقف انتظار تأیید سرور (ack) برای هر پیام؛ بیشتر شود به REST پشتیبان یا صف آفلاین می‌رود
  static const Duration _ackTimeout = Duration(seconds: 6);
  // اگر به این مدت هیچ فریمی (حتی pong) نرسد، سوکت مرده (زنده‌نما) حساب می‌شود و وصل مجدد انجام می‌شود
  static const int _deadAfterMs = 45000;
  final Set<String> _subscriptions = {};
  final _events = StreamController<RealtimeEvent>.broadcast();
  final ValueNotifier<RealtimeState> state =
      ValueNotifier<RealtimeState>(RealtimeState.fallback);

  Stream<RealtimeEvent> get events => _events.stream;
  bool get isConnected => _ws != null && _open;

  Future<void> ensureConnected(String userId) async {
    _userId = userId;
    if (_disposed) return;
    if (isConnected) return;
    // قفل اتصال: چند فراخوانندهٔ هم‌زمان (حضور، اعلان، صفحهٔ چت) روی یک
    // تلاش سوار می‌شوند؛ قبلاً هر کدام یک WebSocket جدا می‌ساخت و یکی leak می‌شد.
    if (_connecting != null) return _connecting!;
    _connecting = _doConnect().whenComplete(() => _connecting = null);
    return _connecting!;
  }

  Future<void> _doConnect() async {
    await ChatBackendConfig.load();
    final url = ChatBackendConfig.wsUrl;
    if (url == null) {
      state.value = RealtimeState.fallback;
      return;
    }
    await _connectNow(url);
  }

  // پرتاب اتصال از مسیر تایمر reconnect: اگر تلاش دیگری در جریان است،
  // سوکت دوم نساز (دوباره همان قفل _connecting).
  void _launchConnectNow(String url) {
    if (_disposed || isConnected || _connecting != null) return;
    _connecting = _connectNow(url).whenComplete(() => _connecting = null);
  }

  Future<void> _connectNow(String url) async {
    if (_disposed || isConnected) return;
    _reconnectTimer?.cancel();
    state.value = RealtimeState.connecting;
    try {
      final sep = url.contains('?') ? '&' : '?';
      final tokQ = Session.authToken.isNotEmpty
          ? '&st=${Uri.encodeComponent(Session.authToken)}'
          : '';
      final uri = Uri.parse('$url${sep}uid=${Uri.encodeComponent(_userId)}$tokQ');
      final ws = wsConnector(uri);
      try {
        await ws.ready.timeout(const Duration(seconds: 10));
      } catch (_) {
        // سوکت timeout‌شده را رها نکن (leak)؛ ببند و به reconnect بسپار
        try { await ws.sink.close(); } catch (_) {}
        rethrow;
      }
      _ws = ws;
      _open = true;
      _connectedAtMs = DateTime.now().millisecondsSinceEpoch;
      _lastSeenMs = _connectedAtMs;
      state.value = RealtimeState.connected;
      _events.add(RealtimeEvent(
        type: 'state',
        channel: '',
        data: const {'connected': true},
        ts: DateTime.now().millisecondsSinceEpoch,
      ));

      ws.stream.listen(
        _onFrame,
        // فقط رویداد سوکتی که هنوز «فعلی» است reconnect می‌سازد؛ onDone یک
        // سوکت قدیمی/نشتی نباید وضعیت اتصال سالم فعلی را خراب کند
        onError: (_) { if (identical(_ws, ws)) _scheduleReconnect(); },
        onDone: () { if (identical(_ws, ws)) _scheduleReconnect(); },
        cancelOnError: true,
      );

      // بازیابی اشتراک کانال‌های باز
      if (_subscriptions.isNotEmpty) {
        _sendRaw({
          'op': 'sub',
          'channels': _subscriptions.toList(),
        });
      }

      // خالی کردن خودکار صف آفلاین
      await OutboxQueue.flush((ch, p) => sendEncrypted(ch, p));

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!isConnected) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        // watchdog: اگر مدتی هیچ پاسخی نیامد، سوکت «زنده‌نما» مرده است؛ قطع و وصل مجدد
        if (_lastSeenMs > 0 && now - _lastSeenMs > _deadAfterMs) {
          _handleDeadSocket();
          return;
        }
        _sendRaw({'op': 'ping', 't': now});
      });

    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _handleDeadSocket() {
    _failPendingAcks();
    try {
      _ws?.sink.close();
    } catch (_) {}
    _scheduleReconnect();
  }

  void _failPendingAcks() {
    if (_pendingAcks.isEmpty) return;
    final pending = _pendingAcks.values.toList();
    _pendingAcks.clear();
    for (final c in pending) {
      if (!c.isCompleted) c.complete(false);
    }
  }

  void _completeAck(String id, {bool ok = true}) {
    final c = _pendingAcks.remove(id);
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  void _scheduleReconnect() {
    _pingTimer?.cancel();
    _failPendingAcks();
    _open = false;
    _ws = null;
    if (_disposed) return;
    final url = ChatBackendConfig.wsUrl;
    if (url == null) {
      state.value = RealtimeState.fallback;
      return;
    }
    state.value = RealtimeState.disconnected;
    final delay = reconnectBackoff(_retryAttempt);
    _retryAttempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () async {
      // میزبان فعلی شاید روی این شبکه مرده باشد. تلاش‌های زوج (از تلاش دوم):
      // مستقیم میزبان بعدی کاندیدها — failover فوری بدون انتظار پروب.
      // تلاش‌های فرد: پروب کامل برای انتخاب سالم‌ترین میزبان.
      final failCount = _retryAttempt;
      if (failCount >= 2 &&
          failCount.isEven &&
          ChatBackendConfig.advanceToNextHost() != null) {
        final direct = ChatBackendConfig.wsUrl;
        if (direct != null) {
          _launchConnectNow(direct);
          return;
        }
      }
      try {
        await ChatBackendConfig.refreshReachable();
      } catch (_) {}
      final next = ChatBackendConfig.wsUrl;
      if (next != null) _launchConnectNow(next);
    });
  }

  void subscribe(String channel) {
    if (channel.isEmpty || channel == 'local') return;
    final added = _subscriptions.add(channel);
    if (added && isConnected) {
      _sendRaw({'op': 'sub', 'channels': [channel]});
    }
  }

  void unsubscribe(String channel) {
    if (_subscriptions.remove(channel) && isConnected) {
      _sendRaw({'op': 'unsub', 'channels': [channel]});
    }
  }

  Future<bool> sendEncrypted(String channel, Map<String, dynamic> payload, {bool noPush = false}) async {
    lastSendError = '';
    if (!isConnected) return false;
    try {
      final clear = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      final enc = await encryptBundle(clear, kAppSecret);
      final body = 'BGB1:${base64Encode(enc)}';
      // شناسهٔ پایدار: اول k (پیام)، بعد id (رسید/حضور/…) — سرور با ON CONFLICT همان ردیف را به‌روزرسانی می‌کند
      final id = '${payload['k'] ?? payload['id'] ?? ''}';
      // فقط وقتی «ارسال موفق» حساب می‌شود که سرور ack بدهد؛ وگرنه false → پیام در صف آفلاین می‌ماند
      Completer<bool>? ack;
      if (id.isNotEmpty) {
        ack = Completer<bool>();
        _pendingAcks[id] = ack;
      }
      _sendRaw({
        'op': 'msg',
        'ch': channel,
        'id': id,
        't': payload['t'] ?? DateTime.now().millisecondsSinceEpoch,
        'body': body,
        if (payload['aurl'] != null && '${payload['aurl']}'.isNotEmpty)
          'aurl': '${payload['aurl']}',
        if (noPush) 'no_push': true,
      });
      if (ack == null) return true;
      final ok = await ack.future.timeout(_ackTimeout, onTimeout: () => false);
      _pendingAcks.remove(id);
      return ok;
    } catch (_) {
      return false;
    }
  }

  void sendTyping(String channel, String senderName, {bool recording = false}) {
    if (!isConnected || channel.isEmpty || channel == 'local') return;
    _sendRaw({
      'op': 'typing',
      'ch': channel,
      'uid': _userId,
      'name': senderName,
      'rec': recording,
      't': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void sendRead(String channel, int ts) {
    if (!isConnected || channel.isEmpty || channel == 'local') return;
    _sendRaw({
      'op': 'read',
      'ch': channel,
      'uid': _userId,
      't': ts,
    });
  }

  /// درخواست حذف واقعی و کامل پیام از سرور (هیچ اثر و ردی باقی نمی‌ماند)
  void sendDelete(String channel, String id) {
    if (!isConnected || channel.isEmpty || channel == 'local' || id.isEmpty) {
      return;
    }
    _sendRaw({
      'op': 'del',
      'ch': channel,
      'id': id,
      't': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// ارسال فوری وضعیت آنلاین/آفلاین کاربر روی WebSocket (لحظه‌ای در کل برنامه)
  void sendPresence({
    required bool online,
    required int ts,
    required String name,
    String event = 'hb',
    String device = '',
    int firstSeen = 0,
    int openCount = 0,
  }) {
    if (!isConnected || _userId.isEmpty) return;
    _sendRaw({
      'op': 'presence',
      'uid': _userId,
      'pid': _userId,
      'n': name,
      'on': online ? 1 : 0,
      'ev': event,
      if (device.isNotEmpty) 'dv': device,
      if (firstSeen > 0) 'fs': firstSeen,
      if (openCount > 0) 'oc': openCount,
      't': ts,
    });
  }

  Future<void> _onFrame(dynamic raw) async {
    if (raw is! String) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final op = '${j['op'] ?? ''}';
      final ch = '${j['ch'] ?? ''}';
      final ts = ((j['t'] ?? DateTime.now().millisecondsSinceEpoch) as num).toInt();

      _lastSeenMs = DateTime.now().millisecondsSinceEpoch;
      // ریست شمارندهٔ بک‌آف فقط بعد از ۳۰ ثانیه اتصال پایدار با فریم واقعی؛
      // ریست روی open باعث حلقهٔ flap (وصل‌قطع هر چند ثانیه) می‌شد.
      if (_retryAttempt > 0 &&
          _connectedAtMs > 0 &&
          _lastSeenMs - _connectedAtMs >= 30000) {
        _retryAttempt = 0;
      }
      final fid = '${j['id'] ?? ''}';
      if (op == 'ack') {
        ServerClock.applyServerMs(ts);
        if (fid.isNotEmpty) _completeAck(fid, ok: true);
        return;
      }
      if (op == 'error') {
        lastSendError = '${j['code'] ?? 'server_error'}';
        if (fid.isNotEmpty) {
          _completeAck(fid, ok: false);
        } else {
          _failPendingAcks();
        }
        return;
      }
      if (op == 'pong') {
        ServerClock.applyServerMs(ts);
        return;
      }
      if (op == 'dms') {
        // لیست چت‌های شخصی کاربر از سرور — برای کشف گیرندهٔ تازه
        _events.add(RealtimeEvent(type: 'dms', channel: '', data: j, ts: ts));
        return;
      }
      if (op == 'storage_alert') {
        _events.add(RealtimeEvent(type: 'storage_alert', channel: 'adminbox', data: j, ts: ts));
        return;
      }
      if (op == 'call_invite' || op == 'call_ring' || op == 'call_accept' ||
          op == 'call_reject' || op == 'call_end') {
        _events.add(RealtimeEvent(type: op, channel: '', data: j, ts: ts));
        return;
      }
      if (op == 'typing') {
        _events.add(RealtimeEvent(type: 'typing', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'read') {
        _events.add(RealtimeEvent(type: 'read', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'read_sync') {
        _events.add(RealtimeEvent(type: 'read_sync', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'tree_updated') {
        _events.add(RealtimeEvent(type: 'tree_updated', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'security_policy') {
        _events.add(RealtimeEvent(type: 'security_policy', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'presence') {
        _events.add(RealtimeEvent(type: 'presence', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'del') {
        _events.add(RealtimeEvent(type: 'delete', channel: ch, data: j, ts: ts));
        return;
      }
      if (op == 'msg') {
        // echo سرور به فرستنده هم تأیید دریافت حساب می‌شود
        if (fid.isNotEmpty) _completeAck(fid);
        final body = '${j['body'] ?? ''}';
        if (!body.startsWith('BGB1:')) return;
        final blob = base64Decode(body.substring(5));
        final clear = await decryptBundle(Uint8List.fromList(blob), kAppSecret);
        if (clear == null) return;
        final meta = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
        if (j['seq'] != null) meta['seq'] = j['seq'];
        if (j['aurl'] != null) meta['aurl'] = '${j['aurl']}';
        _events.add(RealtimeEvent(type: 'message', channel: ch, data: meta, ts: ts));
      }
    } catch (_) {}
  }

  /// ارسال فریم سیگنالینگ خام (تماس صوتی/تصویری یک‌به‌یک و کنفرانس گروهی)
  void sendRawSignal(Map<String, dynamic> m) {
    if (!isConnected) return;
    _sendRaw(m);
  }

  void _sendRaw(Map<String, dynamic> m) {
    try {
      _ws?.sink.add(jsonEncode(m));
    } catch (_) {}
  }

  // تغییر شبکه/رابط از بیرون اعلام شد (Wi-Fi↔موبایل، VPN بالا/پایین):
  // سوکت زنده‌نمای بی‌فریم را همان‌جا قطع کن و بازیابی را راه بینداز، یا اگر
  // بیکارانه قطع هستیم وصل مجدد را شروع کن. بدون این هوک، تغییرِ رابطی که
  // سوکت را تمیز نمی‌بندد (مثلاً برداشته‌شدن tun0 فیلترشکن) تا واچ‌داگ ۴۵
  // ثانیه‌ای — و در عملِ اندازه‌گیری‌شده روی گوشی حتی تا بازکردن دستی
  // برنامه — بی‌اتصال می‌ماند.
  void onConnectivityChanged() {
    if (_disposed) return;
    final action = decideConnRecovery(
      connected: isConnected,
      connecting: _connecting != null,
      reconnectPending: _reconnectTimer != null,
      hasUser: _userId.isNotEmpty,
      lastSeenMs: _lastSeenMs,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    switch (action) {
      case ConnRecovery.deadSocket:
        _handleDeadSocket();
        break;
      case ConnRecovery.ensureConnected:
        unawaited(ensureConnected(_userId));
        break;
      case ConnRecovery.none:
        break;
    }
  }

  Future<void> reconnectNow() async {
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _failPendingAcks();
    _open = false;
    try {
      await _ws?.sink.close();
    } catch (_) {}
    _ws = null;
    await ensureConnected(_userId);
  }

  void dispose() {
    _disposed = true;
    _failPendingAcks();
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _ws?.sink.close();
    _events.close();
  }
}

/// صف ارسال آفلاین (Outbox) — پیام هنگام قطعی اینترنت از بین نمی‌رود
class OutboxQueue {
  static const String _kKey = 'chat_outbox_v2';

  static Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> enqueue(String channel, Map<String, dynamic> payload) async {
    final list = await load();
    final id = '${payload['k'] ?? ''}';
    list.removeWhere((e) => '${e['ch']}' == channel && '${(e['p'] as Map?)?['k']}' == id);
    list.add({'ch': channel, 'p': payload, 'queuedAt': DateTime.now().millisecondsSinceEpoch});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKey, jsonEncode(list.take(150).toList()));
  }

  static Future<void> flush(
    Future<bool> Function(String channel, Map<String, dynamic> payload) sender,
  ) async {
    final list = await load();
    if (list.isEmpty) return;
    final remaining = <Map<String, dynamic>>[];
    for (final item in list) {
      final ch = '${item['ch'] ?? ''}';
      final p = item['p'] is Map ? Map<String, dynamic>.from(item['p'] as Map) : null;
      if (ch.isEmpty || p == null) continue;
      final ok = await sender(ch, p);
      if (!ok) remaining.add(item);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKey, jsonEncode(remaining));
  }

  static Future<int> pendingCount() async => (await load()).length;
}

/// ذخیره خودکار پیش‌نویس (Draft) برای هر چت و هر گفتگوی شخصی
class DraftStore {
  static const String _prefix = 'chat_draft_';

  static Future<String> getDraft(String channelId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_prefix$channelId') ?? '';
  }

  static Future<void> setDraft(String channelId, String text) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = text.trim();
    if (clean.isEmpty) {
      await prefs.remove('$_prefix$channelId');
    } else {
      await prefs.setString('$_prefix$channelId', text);
    }
  }
}

/// تنظیمات ظاهری چت‌باکس (روشن/تاریک + آبی/بنفش)
class ChatThemeStore {
  static const _kDark = 'tg_chat_dark';
  static const _kAccent = 'tg_chat_accent'; // 'blue' | 'purple'
  static final ValueNotifier<bool> darkMode = ValueNotifier<bool>(false);
  static final ValueNotifier<String> accent = ValueNotifier<String>('blue');

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    darkMode.value = prefs.getBool(_kDark) ?? false;
    accent.value = prefs.getString(_kAccent) ?? 'blue';
  }

  static Future<void> toggleDark() async {
    darkMode.value = !darkMode.value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDark, darkMode.value);
  }

  static Future<void> toggleAccent() async {
    accent.value = accent.value == 'purple' ? 'blue' : 'purple';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAccent, accent.value);
  }
}

/// ذخیره محلی پیام‌های سنجاق‌شده و چت‌های سنجاق‌شده
class ChatPinStore {
  static const _kPinnedChats = 'tg_pinned_chats';

  static Future<Set<String>> pinnedChats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPinnedChats) ?? '["public"]';
    try {
      return Set<String>.from((jsonDecode(raw) as List).map((e) => '$e'));
    } catch (_) {
      return {'public'};
    }
  }

  static Future<bool> toggleChatPin(String chatId) async {
    final s = await pinnedChats();
    final nowPinned = !s.contains(chatId);
    if (nowPinned) {
      s.add(chatId);
    } else {
      s.remove(chatId);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPinnedChats, jsonEncode(s.toList()));
    return nowPinned;
  }

  static Future<String?> pinnedMessageId(String chanId) async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getString('tg_pin_msg_$chanId');
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> setPinnedMessageId(String chanId, String? msgId) async {
    final prefs = await SharedPreferences.getInstance();
    if (msgId == null || msgId.isEmpty) {
      await prefs.remove('tg_pin_msg_$chanId');
    } else {
      await prefs.setString('tg_pin_msg_$chanId', msgId);
    }
  }
}

/// تولید نمودار موج صوتی قطعی بر اساس نام فایل (تا بین همه کاربران یکسان باشد)
List<double> waveformForKey(String seed, {int bars = 32}) {
  var h = 17;
  for (final code in seed.codeUnits) {
    h = (h * 31 + code) & 0x7fffffff;
  }
  final rnd = Random(h);
  return List<double>.generate(bars, (i) {
    final wave = (sin(i * 0.55) * 0.45 + 0.55);
    return max(0.18, min(1.0, wave * (0.55 + rnd.nextDouble() * 0.55)));
  });
}

String toFaDigits(Object input) {
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  var out = input.toString();
  for (var i = 0; i < 10; i++) {
    out = out.replaceAll(en[i], fa[i]);
  }
  return out;
}
