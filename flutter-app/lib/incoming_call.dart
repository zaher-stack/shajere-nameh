import 'dart:async';
import 'i18n.dart';
import 'package:flutter/material.dart';
import 'call_launcher.dart';
import 'call_ring_stub.dart'
    if (dart.library.io) 'call_ring_io.dart'
    if (dart.library.js_interop) 'call_ring_web.dart' as ring;
import 'chat.dart';
import 'chat_transport.dart';
import 'notif.dart';
import 'session.dart';

/// قالب فارسی مدت تماس (مثلاً ۰۲:۳۵ یا ۰۱:۰۴:۱۲)
String formatCallDurationFa(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String p2(int n) => n.toString().padLeft(2, '0');
  final raw = h > 0 ? '${p2(h)}:${p2(m)}:${p2(sec)}' : '${p2(m)}:${p2(sec)}';
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  return raw.split('').map((c) {
    final code = c.codeUnitAt(0) - 48;
    return (code >= 0 && code <= 9) ? fa[code] : c;
  }).join();
}

/// ثبت گزارش تماس (پاسخ‌داده‌شده با مدت، بی‌پاسخ یا ردشده) به‌صورت پیام رمزنگاری‌شده در همان چت
class CallLogHelper {
  CallLogHelper._();
  static final Set<String> _postedKeys = {};

  static Future<void> post({
    required String peerId,
    required String callerUid,
    required String callerName,
    required String room,
    required bool video,
    required String state, // 'answered' | 'missed' | 'rejected'
    required int durationSec,
    int? tsMs,
  }) async {
    final me = Session.myId;
    if (me.isEmpty || peerId.isEmpty || room.isEmpty) return;
    final ch = dmChannelId(me, peerId);
    final now = tsMs ?? DateTime.now().millisecondsSinceEpoch;
    final key = 'call_${room}_${now ~/ 10000}';
    if (!_postedKeys.add(key)) return;
    final payload = <String, dynamic>{
      'ty': 'call_log',
      'k': key,
      'callMode': video ? 'video' : 'audio',
      'callState': state,
      'dur': durationSec < 0 ? 0 : durationSec,
      'i': callerUid,
      'n': callerName,
      't': now,
    };
    await ChatService.postOrQueue(ch, payload);
    try {
      await ChatService.mergeAndSaveLocal('chat_$ch', 'k', [payload]);
      AppEvents.bump();
    } catch (_) {}
  }
}

/// صفحهٔ تمام‌صفحهٔ تماس ورودی با زنگ، انیمیشن موج و دکمه‌های بزرگ پاسخ / رد
class IncomingCallOverlay {
  IncomingCallOverlay._();
  static String? _activeRoom;
  static BuildContext? _activeCtx;
  static Timer? _timeout;

  static bool get isShowing => _activeRoom != null;
  static String? get activeRoom => _activeRoom;

  static void dismiss({String? room}) {
    if (room != null && _activeRoom != null && _activeRoom != room) return;
    _timeout?.cancel();
    _timeout = null;
    ring.stopRingtone();
    NotifService.cancelIncomingCallNotification();
    final ctx = _activeCtx;
    _activeCtx = null;
    _activeRoom = null;
    if (ctx != null) {
      try {
        Navigator.of(ctx, rootNavigator: true).pop();
      } catch (_) {}
    }
  }

  static Future<void> show(
    BuildContext context, {
    required String room,
    required String fromUid,
    required String fromName,
    required bool video,
  }) async {
    if (_activeRoom == room) return;
    if (_activeRoom != null) dismiss();
    _activeRoom = room;
    ring.startRingtone();

    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 45), () {
      if (_activeRoom == room) {
        CallLogHelper.post(
          peerId: fromUid,
          callerUid: fromUid,
          callerName: fromName,
          room: room,
          video: video,
          state: 'missed',
          durationSec: 0,
        );
        dismiss(room: room);
      }
    });

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'incoming_call',
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dlgCtx, _, __) {
        _activeCtx = dlgCtx;
        return _IncomingCallScreen(
          room: room,
          fromUid: fromUid,
          fromName: fromName,
          video: video,
          onReject: () {
            WsChatTransport.instance.sendRawSignal({
              'op': 'call_reject',
              'to': fromUid,
              'room': room,
              'video': video,
            });
            CallLogHelper.post(
              peerId: fromUid,
              callerUid: fromUid,
              callerName: fromName,
              room: room,
              video: video,
              state: 'rejected',
              durationSec: 0,
            );
            dismiss(room: room);
          },
          onAccept: () {
            dismiss(room: room);
            CallLauncher.acceptIncoming(
              context,
              room: room,
              fromUid: fromUid,
              fromName: fromName,
              video: video,
            );
          },
        );
      },
    );
    _timeout?.cancel();
    _timeout = null;
    ring.stopRingtone();
    NotifService.cancelIncomingCallNotification();
    if (_activeRoom == room) {
      _activeRoom = null;
      _activeCtx = null;
    }
  }
}

class _IncomingCallScreen extends StatefulWidget {
  final String room;
  final String fromUid;
  final String fromName;
  final bool video;
  final VoidCallback onReject;
  final VoidCallback onAccept;

  const _IncomingCallScreen({
    required this.room,
    required this.fromUid,
    required this.fromName,
    required this.video,
    required this.onReject,
    required this.onAccept,
  });

  @override
  State<_IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<_IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.fromName.trim().isNotEmpty
        ? widget.fromName.trim().characters.first
        : '؟';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0A223D), Color(0xFF103A63), Color(0xFF071525)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: Column(
                children: [
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                          color: Colors.lightBlueAccent,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.video ? tr('تماس تصویری ورودی') : tr('تماس صوتی ورودی'),
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 210,
                    height: 210,
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, __) {
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            for (final off in [0.0, 0.45])
                              Builder(builder: (_) {
                                final t = (_pulse.value + off) % 1.0;
                                final sz = 108 + t * 98;
                                return Container(
                                  width: sz,
                                  height: sz,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.lightBlueAccent
                                          .withValues(alpha: (1.0 - t) * 0.55),
                                      width: 2.5,
                                    ),
                                  ),
                                );
                              }),
                            Container(
                              width: 108,
                              height: 108,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF145DA0),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    blurRadius: 18,
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 42,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    widget.fromName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('در حال زنگ خوردن…'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 15,
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _RoundCallAction(
                        label: tr('رد تماس'),
                        color: const Color(0xFFE53935),
                        icon: Icons.call_end_rounded,
                        onTap: widget.onReject,
                      ),
                      _RoundCallAction(
                        label: tr('پاسخ'),
                        color: const Color(0xFF2E9F4C),
                        icon: widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                        onTap: widget.onAccept,
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundCallAction extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  const _RoundCallAction({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          elevation: 6,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 72,
              height: 72,
              child: Icon(icon, color: Colors.white, size: 34),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
