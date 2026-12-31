import 'package:bagzadeh_baneh/telegram_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizePhoneNational', () {
    test('plain national number stays', () {
      expect(normalizePhoneNational('09123456789'), '09123456789');
    });

    test('+98 prefix becomes 0', () {
      expect(normalizePhoneNational('+989123456789'), '09123456789');
      expect(normalizePhoneNational('989123456789'), '09123456789');
      expect(normalizePhoneNational('00989123456789'), '09123456789');
    });

    test('spaces and dashes are stripped', () {
      expect(normalizePhoneNational('0912 345 6789'), '09123456789');
      expect(normalizePhoneNational('+98 912-345-6789'), '09123456789');
    });

    test('Persian and Arabic digits become ASCII', () {
      expect(normalizePhoneNational('۰۹۱۲۳۴۵۶۷۸۹'), '09123456789');
      expect(normalizePhoneNational('٠٩١٢٣٤٥٦٧٨٩'), '09123456789');
    });

    test('10-digit number without leading zero gets 0', () {
      expect(normalizePhoneNational('9123456789'), '09123456789');
    });
  });

  group('isValidPhoneNational', () {
    test('accepts 09xxxxxxxxx only', () {
      expect(isValidPhoneNational('09123456789'), isTrue);
      expect(isValidPhoneNational('0912345678'), isFalse);
      expect(isValidPhoneNational('08123456789'), isFalse);
      expect(isValidPhoneNational(''), isFalse);
    });
  });

  group('newTelegramToken', () {
    test('has tg_cb_ prefix and is hex', () {
      final t = newTelegramToken();
      expect(t.startsWith('tg_cb_'), isTrue);
      expect(t.length, 'tg_cb_'.length + 24);
      expect(RegExp(r'^tg_cb_[0-9a-f]{24}$').hasMatch(t), isTrue);
    });

    test('two tokens differ', () {
      expect(newTelegramToken(), isNot(newTelegramToken()));
    });
  });

  group('tgReturnMatches', () {
    final pending = TgPendingLogin(
      token: 'tg_cb_0123456789abcdef01234567',
      phone: '09123456789',
      tsMs: DateTime.now().millisecondsSinceEpoch,
    );

    test('token and phone both match (bot returns +98 form)', () {
      expect(
        tgReturnMatches(
            pending, 'tg_cb_0123456789abcdef01234567', '+989123456789'),
        isTrue,
      );
    });

    test('wrong token does not match', () {
      expect(
        tgReturnMatches(pending, 'tg_cb_ffffffffffffffffffffffff',
            '+989123456789'),
        isFalse,
      );
    });

    test('different phone does not match', () {
      expect(
        tgReturnMatches(
            pending, 'tg_cb_0123456789abcdef01234567', '+989359876543'),
        isFalse,
      );
    });
  });

  group('isTelegramReturnUri', () {
    test('requires both cb and phone', () {
      expect(
          isTelegramReturnUri(
              Uri.parse('https://x.ir/tg-auth?cb=a&phone=0912')),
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
  });
}
