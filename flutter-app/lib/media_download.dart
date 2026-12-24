export 'media_download_stub.dart'
    if (dart.library.js_interop) 'media_download_web.dart'
    if (dart.library.io) 'media_download_io.dart';
