import 'package:bagzadeh_baneh/session.dart';
import 'package:bagzadeh_baneh/telegram_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('canonicalPhoneIntl — Iran', () {
    test('cc 98 + bare 10 digits', () {
      expect(canonicalPhoneIntl(ccDigits: '98', nationalDigits: '9123456789'),
          '989123456789');
    });

    test('cc 98 + trunk 0 number', () {
      expect(
          canonicalPhoneIntl(ccDigits: '98', nationalDigits: '09123456789'),
          '989123456789');
    });

    test('cc 0098 + trunk number', () {
      expect(
          canonicalPhoneIntl(ccDigits: '0098', nationalDigits: '09123456789'),
          '989123456789');
    });

    test('no cc: infer from trunk / bare / intl forms', () {
      expect(canonicalPhoneIntl(nationalDigits: '09123456789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '9123456789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '989123456789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '+989123456789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '00989123456789'),
          '989123456789');
    });

    test('spaces, dashes and Persian digits are normalized', () {
      expect(canonicalPhoneIntl(nationalDigits: '0912 345 6789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '+98 912-345-6789'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '۰۹۱۲۳۴۵۶۷۸۹'),
          '989123456789');
      expect(canonicalPhoneIntl(nationalDigits: '٠٩١٢٣٤٥٦٧٨٩'),
          '989123456789');
    });
  });

  group('canonicalPhoneIntl — Iraq', () {
    test('cc 964 + bare 10 digits', () {
      expect(
          canonicalPhoneIntl(ccDigits: '964', nationalDigits: '7701234567'),
          '9647701234567');
    });

    test('cc 964 + trunk 0 number', () {
      expect(
          canonicalPhoneIntl(ccDigits: '964', nationalDigits: '07701234567'),
          '9647701234567');
    });

    test('no cc: infer from trunk / bare / intl forms', () {
      expect(canonicalPhoneIntl(nationalDigits: '07701234567'),
          '9647701234567');
      expect(canonicalPhoneIntl(nationalDigits: '7701234567'),
          '9647701234567');
      expect(canonicalPhoneIntl(nationalDigits: '9647701234567'),
          '9647701234567');
      expect(canonicalPhoneIntl(nationalDigits: '009647701234567'),
          '9647701234567');
    });
  });

  group('canonicalPhoneIntl — invalid & manual cc', () {
    test('invalid shapes return null', () {
      expect(canonicalPhoneIntl(nationalDigits: ''), isNull);
      expect(canonicalPhoneIntl(nationalDigits: '12345'), isNull);
      expect(canonicalPhoneIntl(nationalDigits: '08123456789'), isNull);
      expect(
          canonicalPhoneIntl(ccDigits: '98', nationalDigits: '7701234567'),
          isNull);
      expect(
          canonicalPhoneIntl(ccDigits: '964', nationalDigits: '9123456789'),
          isNull);
    });

    test('manual foreign cc is concatenated without trunk zero', () {
      expect(canonicalPhoneIntl(ccDigits: '44', nationalDigits: '07123456789'),
          '447123456789');
    });

    test('canonicalPhoneFromRaw matches stored tree numbers', () {
      expect(canonicalPhoneFromRaw('0912 345 6789'), '989123456789');
      expect(canonicalPhoneFromRaw('+9647701234567'), '9647701234567');
      expect(canonicalPhoneFromRaw('junk'), isNull);
    });
  });

  group('LatinDigitsInputFormatter', () {
    test('converts to ASCII digits and drops other characters', () {
      const f = LatinDigitsInputFormatter();
      final out = f.formatEditUpdate(
        const TextEditingValue(text: ''),
        const TextEditingValue(text: '۰۹۱۲abc۹٨ +'),
      );
      expect(out.text, '091298');
      expect(out.selection.baseOffset, 6);
    });
  });

  group('newTelegramToken', () {
    test('has tg_cb_/tg_wb_ prefix and is hex', () {
      final t = newTelegramToken();
      expect(RegExp(r'^tg_(cb|wb)_[0-9a-f]{24}$').hasMatch(t), isTrue);
      expect(t.length, 'tg_cb_'.length + 24);
    });

    test('web/native token detection', () {
      expect(telegramTokenIsWeb('tg_wb_0123456789abcdef01234567'), isTrue);
      expect(telegramTokenIsWeb('tg_cb_0123456789abcdef01234567'), isFalse);
    });

    test('two tokens differ', () {
      expect(newTelegramToken(), isNot(newTelegramToken()));
    });
  });

  group('tgReturnMatches', () {
    final pendingNative = TgPendingLogin(
      token: 'tg_cb_0123456789abcdef01234567',
      phone: '989123456789',
      tsMs: DateTime.now().millisecondsSinceEpoch,
    );
    final pendingWebIraq = TgPendingLogin(
      token: 'tg_wb_0123456789abcdef01234567',
      phone: '9647701234567',
      tsMs: DateTime.now().millisecondsSinceEpoch,
    );

    test('token and phone both match (bot returns intl form)', () {
      expect(
        tgReturnMatches(
            pendingNative, 'tg_cb_0123456789abcdef01234567', '+989123456789'),
        isTrue,
      );
    });

    test('returned trunk form also matches canonical pending', () {
      expect(
        tgReturnMatches(
            pendingNative, 'tg_cb_0123456789abcdef01234567', '09123456789'),
        isTrue,
      );
    });

    test('web Iraqi pending matches bare and trunk forms', () {
      expect(
        tgReturnMatches(pendingWebIraq,
            'tg_wb_0123456789abcdef01234567', '9647701234567'),
        isTrue,
      );
      expect(
        tgReturnMatches(pendingWebIraq,
            'tg_wb_0123456789abcdef01234567', '07701234567'),
        isTrue,
      );
    });

    test('wrong token does not match', () {
      expect(
        tgReturnMatches(
            pendingNative, 'tg_cb_ffffffffffffffffffffffff', '+989123456789'),
        isFalse,
      );
    });

    test('different phone does not match', () {
      expect(
        tgReturnMatches(
            pendingNative, 'tg_cb_0123456789abcdef01234567', '+989359876543'),
        isFalse,
      );
    });
  });

  group('isTelegramReturnUri', () {
    test('requires both cb and phone on tg-auth and tg-return paths', () {
      expect(
          isTelegramReturnUri(
              Uri.parse('https://x.ir/tg-auth?cb=a&phone=0912')),
          isTrue);
      expect(
          isTelegramReturnUri(
              Uri.parse('https://x.ir/tg-return?cb=a&phone=0912')),
          isTrue);
      expect(
          isTelegramReturnUri(Uri.parse('https://x.ir/tg-auth?cb=a')),
          isFalse);
      expect(isTelegramReturnUri(Uri.parse('bagzadeh://auth/telegram')),
          isFalse);
    });
  });

  group('telegramBotStartUrl', () {
    test('points at the bot with start token', () {
      expect(
        telegramBotStartUrl('tg_cb_abc'),
        'https://t.me/Shajera_bot?start=tg_cb_abc',
      );
    });

    test('admin contact url carries tg_reg_ payload', () {
      expect(
        telegramAdminContactUrl('989123456789'),
        'https://t.me/Shajera_bot?start=tg_reg_989123456789',
      );
      expect(
        telegramAdminContactUrl('9647701234567'),
        'https://t.me/Shajera_bot?start=tg_reg_9647701234567',
      );
    });
  });

  group('establishTelegramSession — credential storage', () {
    test('token and device credential are persisted for later refresh',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await establishTelegramSession('PERSON1', 'tok123',
          deviceCredential: 'cred456');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('unlocked'), isTrue);
      expect(prefs.getString('my_id'), 'PERSON1');
      expect(prefs.getString('user_session_token'), 'tok123');
      expect(prefs.getString('device_credential'), 'cred456');
      expect(Session.authToken, 'tok123');
      expect(Session.deviceCredential, 'cred456');
    });

    test('outcome carries device credential from verify response', () {
      const o = TgLoginOutcome(TgLoginOutcomeType.success,
          personId: 'P1', token: 't', deviceCredential: 'c');
      expect(o.deviceCredential, 'c');
      const bare = TgLoginOutcome(TgLoginOutcomeType.expired);
      expect(bare.deviceCredential, '');
    });
  });
}
