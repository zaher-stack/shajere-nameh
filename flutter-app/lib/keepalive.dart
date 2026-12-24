import 'package:flutter/widgets.dart';
import 'keepalive_stub.dart'
    if (dart.library.io) 'keepalive_io.dart' as impl;

/// نگه‌داشتن اتصال در پس‌زمینه (فقط اندروید): سرویس foreground تا وقتی
/// برنامه باز است یا حتی بسته شده، اتصال لحظه‌ای زنده بماند و اعلان‌ها
/// بلافاصله برسند. روی وب این پیاده‌سازی بی‌اثر است.
Future<void> initKeepAlive() => impl.initKeepAlive();

Future<void> startKeepAlive() => impl.startKeepAlive();

Widget wrapKeepAlive(Widget child) => impl.wrapKeepAlive(child);
