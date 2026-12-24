import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'chat_transport.dart';
import 'data.dart';
import 'session.dart';

/// راه‌انداز تماس صوتی/تصویری یک‌به‌یک و کنفرانس گروهی WebRTC.
/// از صفحهٔ خودمیزبان `/call` روی سرور اصلی (`shajare.payeshschool.ir/call`)
/// استفاده می‌کند تا روی Android و Web PWA به‌صورت کاملاً یکسان، سریع و پایدار کار کند.
class CallLauncher {
  CallLauncher._();

  static String _serverOrigin() {
    final api = ChatBackendConfig.resolvedApiBase() ?? 'https://shajare.payeshschool.ir/api';
    return api.replaceAll(RegExp(r'/api/?$'), '').replaceAll(RegExp(r'/+$'), '');
  }

  static String _myName() {
    final me = AppData.instance.persons[Session.myId];
    return me?.displayName ?? 'کاربر';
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
    final room = dmRoomId(Session.myId, peerId);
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
          const SnackBar(content: Text('باز کردن صفحه تماس ممکن نشد.')),
        );
      }
    } catch (_) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('خطا در اتصال به سرور تماس.')),
          );
        }
      }
    }
  }
}
