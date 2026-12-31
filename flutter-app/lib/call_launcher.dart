import 'package:flutter/material.dart';
import 'i18n.dart';
import 'package:url_launcher/url_launcher.dart';
import 'chat_transport.dart';
import 'incoming_call.dart';
import 'data.dart';
import 'chat.dart';
import 'session.dart';

/// راه‌انداز تماس صوتی/تصویری یک‌به‌یک و کنفرانس گروهی WebRTC.
/// از صفحهٔ خودمیزبان `/call` روی سرور اصلی (`shajare.payeshschool.ir/call`)
/// استفاده می‌کند تا روی Android و Web PWA به‌صورت کاملاً یکسان، سریع و پایدار کار کند.
class CallLauncher {
  CallLauncher._();

  static String? _activeRoom;
  static String? _activePeerId;
  static String? _activePeerName;
  static bool _activeVideo = false;
  static bool _activeIsCaller = false;
  static int _activeStartedMs = 0;
  static int _activeAnsweredMs = 0;

  static void markAccepted(String room) {
    if (_activeRoom == room && _activeAnsweredMs == 0) {
      _activeAnsweredMs = DateTime.now().millisecondsSinceEpoch;
    }
  }

  static void handleRemoteEnded({
    required String room,
    required String fromUid,
    required bool video,
    required String state,
    required int durationSec,
  }) {
    if (_activeRoom == null || _activeRoom != room) return;
    final dur = durationSec > 0
        ? durationSec
        : (_activeAnsweredMs > 0
            ? ((DateTime.now().millisecondsSinceEpoch - _activeAnsweredMs) ~/ 1000)
            : 0);
    final finalState = state.isNotEmpty
        ? state
        : (dur > 0 || _activeAnsweredMs > 0 ? 'answered' : 'missed');
    final peerId = _activePeerId ?? fromUid;
    final callerUid = _activeIsCaller ? Session.myId : fromUid;
    final callerName = _activeIsCaller ? _myName() : (_activePeerName ?? tr('کاربر'));
    CallLogHelper.post(
      peerId: peerId,
      callerUid: callerUid,
      callerName: callerName,
      room: room,
      video: _activeVideo || video,
      state: finalState,
      durationSec: dur,
    );
    _activeRoom = null;
    _activePeerId = null;
    _activePeerName = null;
    _activeAnsweredMs = 0;
    _activeStartedMs = 0;
  }

  static String _serverOrigin() {
    final api = ChatBackendConfig.resolvedApiBase() ?? 'https://shajare.payeshschool.ir/api';
    return api.replaceAll(RegExp(r'/api/?$'), '').replaceAll(RegExp(r'/+$'), '');
  }

  static String _myName() {
    final me = AppData.instance.persons[Session.myId];
    return me?.displayName ?? tr('کاربر');
  }

  static String dmRoomId(String a, String b) {
    final list = [a, b]..sort();
    return 'dmcall_${list[0]}_${list[1]}';
  }

  /// ساخت لینک تماس یک‌به‌یک یا کنفرانس گروهی
  static Uri buildUri({
    required String room,
    required bool isGroup,
    required bool video,
    String peerId = '',
    String peerName = '',
    String roomTitle = '',
  }) {
    final params = <String, String>{
      'mode': isGroup ? 'group' : 'dm',
      'room': room,
      'uid': Session.myId,
      'name': _myName(),
      'video': video ? '1' : '0',
      'lang': currentLang.name,
      if (peerId.isNotEmpty) 'peer': peerId,
      if (peerName.isNotEmpty) 'peerName': peerName,
      if (roomTitle.isNotEmpty) 'title': roomTitle,
    };
    return Uri.parse('${_serverOrigin()}/call').replace(queryParameters: params);
  }

  /// شروع تماس صوتی یا تصویری یک‌به‌یک + ارسال سیگنال لحظه‌ای به طرف مقابل
  static Future<void> startDirectCall(
    BuildContext context, {
    required String peerId,
    required String peerName,
    required bool video,
  }) async {
    // مجوز تماس بر اساس گروه کاربر (سرور هم در call_invite اعمال می‌کند) — مدیر همیشه مجاز است
    await ChatService.refreshMediaPolicy();
    if (!ChatService.mediaCan(video ? 'call_vid' : 'call_aud')) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(video
                ? tr('تماس تصویری در حال حاضر برای شما فعال نیست')
                : tr('تماس صوتی در حال حاضر برای شما فعال نیست')),
          ),
        );
      }
      return;
    }
    final room = dmRoomId(Session.myId, peerId);
    _activeRoom = room;
    _activePeerId = peerId;
    _activePeerName = peerName;
    _activeVideo = video;
    _activeIsCaller = true;
    _activeStartedMs = DateTime.now().millisecondsSinceEpoch;
    _activeAnsweredMs = 0;
    // ارسال زنگ زنده روی WebSocket
    WsChatTransport.instance.sendRawSignal({
      'op': 'call_invite',
      'to': peerId,
      'name': _myName(),
      'room': room,
      'video': video,
      'mode': 'dm',
    });
    final uri = buildUri(
      room: room,
      isGroup: false,
      video: video,
      peerId: peerId,
      peerName: peerName,
    );
    await _launch(context, uri);
  }

  /// پیوستن به کنفرانس صوتی یا تصویری گروهی
  static Future<void> startGroupConference(
    BuildContext context, {
    required String room,
    required String roomTitle,
    required bool video,
  }) async {
    await ChatService.refreshMediaPolicy();
    if (!ChatService.mediaCan(video ? 'call_vid' : 'call_aud')) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(video
                ? tr('تماس تصویری در حال حاضر برای شما فعال نیست')
                : tr('تماس صوتی در حال حاضر برای شما فعال نیست')),
          ),
        );
      }
      return;
    }
    final uri = buildUri(
      room: room,
      isGroup: true,
      video: video,
      roomTitle: roomTitle,
    );
    await _launch(context, uri);
  }

  static Future<void> acceptIncoming(
    BuildContext context, {
    required String room,
    required String fromUid,
    required String fromName,
    required bool video,
  }) async {
    _activeRoom = room;
    _activePeerId = fromUid;
    _activePeerName = fromName;
    _activeVideo = video;
    _activeIsCaller = false;
    _activeStartedMs = DateTime.now().millisecondsSinceEpoch;
    _activeAnsweredMs = _activeStartedMs;
    WsChatTransport.instance.sendRawSignal({
      'op': 'call_accept',
      'to': fromUid,
      'name': _myName(),
      'room': room,
      'video': video,
    });
    final uri = buildUri(
      room: room,
      isGroup: false,
      video: video,
      peerId: fromUid,
      peerName: fromName,
    );
    await _launch(context, uri);
  }

  static Future<void> _launch(BuildContext context, Uri uri) async {
    try {
      // باز کردن داخل برنامه (سبک، بدون نیاز به SDK سنگین WebRTC و مصرف RAM بسیار کم)
      var ok = await launchUrl(
        uri,
        mode: LaunchMode.inAppBrowserView,
        webViewConfiguration: const WebViewConfiguration(enableJavaScript: true),
      );
      if (!ok) {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('باز کردن صفحه تماس ممکن نشد.'))),
        );
      }
    } catch (_) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('خطا در اتصال به سرور تماس.'))),
          );
        }
      }
    }
  }
}
