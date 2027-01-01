import 'dart:js_interop';

@JS('navigator.userAgent')
external String get _navigatorUserAgent;

String webUserAgent() => _navigatorUserAgent;
