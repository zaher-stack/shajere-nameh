import 'dart:async';

import 'package:flutter/foundation.dart';

import 'chat_db_stub.dart'
    if (dart.library.io) 'chat_db_io.dart'
    if (dart.library.js_interop) 'chat_db_web.dart' as impl;

/// رابط انتزاعی ذخیرهٔ محلی تاریخچهٔ چت (SQLite روی اندروید/iOS و IndexedDB روی وب).
///
/// برگرداندن `null` از [readBucket] یعنی این سطل هنوز در پایگاه‌دادهٔ جدید
/// مهاجرت داده نشده (یا بکند در دسترس نیست)؛ در این حالت [ChatService] از
/// SharedPreferences می‌خواند و در صورت در دسترس بودن بکند، به‌صورت اتمی
/// مهاجرت می‌دهد.
abstract class ChatLocalBackend {
  Future<bool> get isAvailable;

  /// برگرداندن پیام‌های یک سطل مرتب‌شده بر اساس زمان نزولی (جدیدترین اول).
  /// `null` یعنی عدم وجود/عدم مهاجرت/عدم دسترسی.
  Future<List<Map<String, dynamic>>?> readBucket(String bucket);

  /// درج/به‌روزرسانی افزایشی (تنها سطرهای جدید/تغییریافته نوشته می‌شوند)
  /// و نگه‌داری حداکثر [maxItems] پیام جدیدتر.
  Future<bool> upsertMessages(
    String bucket,
    String idField,
    List<Map<String, dynamic>> messages, {
    int maxItems = 600,
  });

  /// جایگزینی کامل یک سطل (مثلاً پس از حذف یا ویرایش).
  Future<bool> replaceBucket(
    String bucket,
    List<Map<String, dynamic>> messages,
  );

  /// حذف یک پیام مشخص از یک سطل.
  Future<bool> deleteMessage(String bucket, String msgId);
}

class ChatDb {
  ChatDb._();

  static final ChatLocalBackend _defaultBackend = impl.createChatLocalBackend();

  @visibleForTesting
  static ChatLocalBackend? backendOverride;

  static ChatLocalBackend get backend => backendOverride ?? _defaultBackend;
}
