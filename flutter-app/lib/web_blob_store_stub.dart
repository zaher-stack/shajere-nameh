import 'dart:typed_data';

class WebBlobStore {
  WebBlobStore._();

  static Future<Uint8List?> getBytes(String key) async => null;

  static Future<bool> putBytes(String key, Uint8List data) async => false;

  static Future<bool> deleteKey(String key) async => false;
}
