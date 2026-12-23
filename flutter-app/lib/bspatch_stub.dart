class BsPatch {
  static Future<void> patch({
    required String oldFile,
    required String patchFile,
    required String newFile,
  }) async {
    throw UnsupportedError('delta update is not available on this platform');
  }
}
