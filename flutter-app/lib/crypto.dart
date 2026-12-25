import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const int pbkdf2Iterations = 100000;
final Map<String, SecretKey> _memKeys = {};
final Map<String, Uint8List> _encryptSaltCache = {};
final Random _csprng = Random.secure();

Future<Uint8List> _cachedEncryptSalt(String passphrase) async {
  final cached = _encryptSaltCache[passphrase];
  if (cached != null) return cached;
  final digest = await Sha256().hash(utf8.encode('bgb-kdf-v1:$passphrase'));
  final salt = Uint8List.fromList(digest.bytes.sublist(0, 16));
  _encryptSaltCache[passphrase] = salt;
  return salt;
}

Future<List<int>> _pbkdf2Task(List<dynamic> args) async {
  final passphrase = args[0] as String;
  final salt = List<int>.from(args[1] as List);
  final pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: pbkdf2Iterations,
    bits: 256,
  );
  final k = await pbkdf2.deriveKey(
    secretKey: SecretKey(utf8.encode(passphrase)),
    nonce: salt,
  );
  return k.extractBytes();
}

Future<SecretKey> deriveKey(String passphrase, List<int> salt) async {
  final saltB64 = base64Encode(salt);
  final cacheKey = '$saltB64|$passphrase';
  if (_memKeys.containsKey(cacheKey)) return _memKeys[cacheKey]!;
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('dk_cache');
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['s'] == saltB64 && j['p'] == passphrase) {
        final key = SecretKey(base64Decode(j['k'] as String));
        _memKeys[cacheKey] = key;
        return key;
      }
    }
  } catch (_) {}
  List<int> bytes;
  try {
    bytes = await compute(_pbkdf2Task, [passphrase, salt]);
  } catch (_) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: pbkdf2Iterations,
      bits: 256,
    );
    final k = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    bytes = await k.extractBytes();
  }
  final key = SecretKey(bytes);
  _memKeys[cacheKey] = key;
  // فقط کلید رمزنگاری اصلی را در حافظه ماندگار کش کن (نه صدها salt قدیمی مختلف)
  final encSalt = _encryptSaltCache[passphrase];
  if (encSalt != null && base64Encode(encSalt) == saltB64) {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('dk_cache',
          jsonEncode({'s': saltB64, 'p': passphrase, 'k': base64Encode(bytes)}));
    } catch (_) {}
  }
  return key;
}

Future<Uint8List?> decryptBundle(Uint8List blob, String passphrase) async {
  try {
    if (blob.length < 45) return null;
    final salt = blob.sublist(0, 16);
    final nonce = blob.sublist(16, 28);
    final rest = blob.sublist(28);
    final mac = rest.sublist(rest.length - 16);
    final cipherText = rest.sublist(0, rest.length - 16);
    final key = await deriveKey(passphrase, salt);
    final keyBytes = await key.extractBytes();
    // AES-GCM روی کل فایل داده سنگین است؛ در isolate جدا انجام می‌شود
    // تا نخ اصلی (UI) قفل نشود و برنامه در کسری از ثانیه بالا بیاید.
    Future<Uint8List> runDecrypt() async {
      final algo = AesGcm.with256bits();
      final clear = await algo.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: SecretKey(keyBytes),
      );
      return Uint8List.fromList(clear);
    }
    // در وب isolate در دسترس نیست؛ همان محاسبه روی همان نخ انجام می‌شود.
    return kIsWeb ? await runDecrypt() : await Isolate.run(runDecrypt);
  } catch (_) {
    return null;
  }
}

Future<Uint8List> encryptBundle(Uint8List clear, String passphrase) async {
  // از salt ثابت‌مشتق‌شده (کش‌شده برای کل عمر دستگاه) + nonce کاملاً تصادفی ۱۲ بایتی برای هر پیام
  // استفاده می‌شود تا ارسال و دریافت پیام بدون PBKDF2 تکراری و کاملاً آنی (<1ms) انجام شود
  // و با تمام نسخه‌های قبلی ۱۰۰٪ سازگار بماند.
  final salt = await _cachedEncryptSalt(passphrase);
  final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => _csprng.nextInt(256)));
  final key = await deriveKey(passphrase, salt);
  final algo = AesGcm.with256bits();
  final box = await algo.encrypt(clear, secretKey: key, nonce: nonce);
  final out = BytesBuilder(copy: false)
    ..add(salt)
    ..add(nonce)
    ..add(box.cipherText)
    ..add(box.mac.bytes);
  return out.takeBytes();
}

Future<String> sha256Hex(String input) async {
  final digest = await Sha256().hash(utf8.encode(input));
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
