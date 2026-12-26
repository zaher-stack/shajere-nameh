import 'chat_db.dart';

class _StubChatLocalBackend implements ChatLocalBackend {
  @override
  Future<bool> get isAvailable async => false;

  @override
  Future<List<Map<String, dynamic>>?> readBucket(String bucket) async => null;

  @override
  Future<bool> upsertMessages(
    String bucket,
    String idField,
    List<Map<String, dynamic>> messages, {
    int maxItems = 600,
  }) async =>
      false;

  @override
  Future<bool> replaceBucket(
    String bucket,
    List<Map<String, dynamic>> messages,
  ) async =>
      false;

  @override
  Future<bool> deleteMessage(String bucket, String msgId) async => false;
}

ChatLocalBackend createChatLocalBackend() => _StubChatLocalBackend();
