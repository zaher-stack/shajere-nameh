import 'package:bagzadeh_baneh/notif.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    NotifService.onTapPayload = null;
    NotifService.pendingPayload = null;
  });

  tearDown(() {
    NotifService.onTapPayload = null;
    NotifService.pendingPayload = null;
  });

  group('NotifService.queuePayload — cold-start tap persistence', () {
    test('no handler: payload is queued in memory and on disk, taken once',
        () async {
      final payload = NotifService.payloadFor('public', '');
      NotifService.queuePayload(payload);
      await pumpEventQueue(); // نوشتن async روی دیسک کامل شود
      expect(NotifService.pendingPayload, payload);

      // شبیه‌سازی راه‌اندازی سرد: حافظه خالی است ولی دیسک پر است.
      NotifService.pendingPayload = null;
      final taken = await NotifService.takePersistedPayload();
      expect(taken, payload);

      // مصرف شد: بار دوم چیزی برنمی‌گردد.
      expect(await NotifService.takePersistedPayload(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('notif_pending_payload_v1'), isNull);
    });

    test('handler registered: delivered immediately, nothing persisted',
        () async {
      String? got;
      NotifService.onTapPayload = (p) => got = p;
      final payload = NotifService.payloadFor('dm_a_b', 'b');
      NotifService.queuePayload(payload);
      expect(got, payload);
      expect(NotifService.pendingPayload, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('notif_pending_payload_v1'), isNull);
    });

    test('expired persisted payload is dropped', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'notif_pending_payload_v1': 'bgbopen://chat?c=old',
        'notif_pending_payload_ts_v1':
            DateTime.now().millisecondsSinceEpoch - 31 * 60 * 1000,
      });
      expect(await NotifService.takePersistedPayload(), isNull);
    });

    test('in-memory pending wins over disk and clears both', () async {
      NotifService.queuePayload('bgbopen://chat?c=mem');
      await pumpEventQueue(); // نوشتن async روی دیسک کامل شود
      NotifService.pendingPayload = 'bgbopen://chat?c=mem';
      final taken = await NotifService.takePersistedPayload();
      expect(taken, 'bgbopen://chat?c=mem');
      await pumpEventQueue(); // پاک‌سازی async دیسک کامل شود
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('notif_pending_payload_v1'), isNull);
    });
  });

  group('NotifService.payloadFor', () {
    test('channel only and channel+peer forms parse back', () {
      final chan = Uri.parse(NotifService.payloadFor('public', ''));
      expect(chan.scheme, 'bgbopen');
      expect(chan.host, 'chat');
      expect(chan.queryParameters['c'], 'public');
      expect(chan.queryParameters['u'], isNull);

      final dm = Uri.parse(NotifService.payloadFor('dm_x_y', 'y'));
      expect(dm.queryParameters['c'], 'dm_x_y');
      expect(dm.queryParameters['u'], 'y');
    });
  });
}
