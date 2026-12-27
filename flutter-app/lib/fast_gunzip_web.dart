import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

@JS('Uint8Array')
extension type _JSUint8Array._(JSObject _) implements JSObject {
  external factory _JSUint8Array(JSArrayBuffer buffer);
}

/// بازکردن gzip با DecompressionStream خود مرورگر (نیتیو و async) و
/// برگرداندن متن JSON. روی مرورگرهای بدون این API، null برمی‌گردد تا
/// فراخواننده به inflate دستی Dart برگردد.
Future<String?> fastGunzipToText(Uint8List bytes) async {
  try {
    final data =
        (bytes.offsetInBytes == 0 && bytes.lengthInBytes == bytes.buffer.lengthInBytes)
            ? bytes
            : Uint8List.fromList(bytes);
    final ds = web.DecompressionStream('gzip');
    final writer = ds.writable.getWriter();
    final textFuture = web.Response(ds.readable).text().toDart;
    await writer.write(_JSUint8Array(data.buffer.toJS)).toDart;
    await writer.close().toDart;
    final jsText = await textFuture;
    return jsText.toDart;
  } catch (_) {
    return null;
  }
}
