import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'crypto.dart';

Future<File> _resumeFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/tree_resume.enc');
}

Future<Uint8List?> loadTreeResume(String passphrase) async {
  try {
    final f = await _resumeFile();
    if (!await f.exists()) return null;
    final blob = await f.readAsBytes();
    if (blob.isEmpty) return null;
    return await decryptBundle(blob, passphrase);
  } catch (_) {
    return null;
  }
}

Future<void> saveTreeResume(Uint8List payload, String passphrase) async {
  try {
    final f = await _resumeFile();
    final enc = await encryptBundle(payload, passphrase);
    await f.writeAsBytes(enc, flush: true);
  } catch (_) {}
}

Future<void> clearTreeResume() async {
  try {
    final f = await _resumeFile();
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
