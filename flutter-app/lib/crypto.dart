import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

const int pbkdf2Iterations = 100000;

Future<SecretKey> deriveKey(String passphrase, List<int> salt) async {
  final pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: pbkdf2Iterations,
    bits: 256,
  );
  return pbkdf2.deriveKey(
    secretKey: SecretKey(utf8.encode(passphrase)),
    nonce: salt,
  );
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
    final algo = AesGcm.with256bits();
    final clear = await algo.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
      secretKey: key,
    );
    return Uint8List.fromList(clear);
  } catch (_) {
    return null;
  }
}

Future<Uint8List> encryptBundle(Uint8List clear, String passphrase) async {
  final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => _secureRandom.nextInt(256)));
  final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => _secureRandom.nextInt(256)));
  final key = await deriveKey(passphrase, salt);
  final algo = AesGcm.with256bits();
  final box = await algo.encrypt(clear, secretKey: key, nonce: nonce);
  final out = <int>[];
  out.addAll(salt);
  out.addAll(nonce);
  out.addAll(box.cipherText);
  out.addAll(box.mac.bytes);
  return Uint8List.fromList(out);
}

Future<String> sha256Hex(String input) async {
  final digest = await Sha256().hash(utf8.encode(input));
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

final _secureRandom = _SecureRandom();

class _SecureRandom {
  int nextInt(int max) {
    final rng = Random.secure();
    return rng.nextInt(max);
  }
}
