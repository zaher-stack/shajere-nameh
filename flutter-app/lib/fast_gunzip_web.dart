import 'dart:js_interop';
import 'dart:js_util' as ju;
import 'dart:typed_data';

@JS('globalThis')
external JSObject get _globalThis;

/// بازکردن gzip با DecompressionStream خود مرورگر (نیتیو و async) و
/// برگرداندن متن JSON. روی مرورگرهای قدیمی بدون این API، null برمی‌گردد
/// تا فراخواننده به inflate دستی Dart برگردد.
Future<String?> fastGunzipToText(Uint8List bytes) async {
  try {
    final dsCtor = ju.getProperty(_globalThis, 'DecompressionStream');
    if (dsCtor == null) return null;
    final ds = ju.callConstructor(dsCtor, ['gzip']);
    final blobCtor = ju.getProperty(_globalThis, 'Blob');
    final blob = ju.callConstructor(blobCtor, [
      [bytes]
    ]);
    final stream = ju.callMethod(blob, 'stream', []);
    final readable = ju.callMethod(stream, 'pipeThrough', [ds]);
    final respCtor = ju.getProperty(_globalThis, 'Response');
    final resp = ju.callConstructor(respCtor, [readable]);
    final promise = ju.callMethod(resp, 'text', []);
    return await ju.promiseToFuture<String>(promise);
  } catch (_) {
    return null;
  }
}
