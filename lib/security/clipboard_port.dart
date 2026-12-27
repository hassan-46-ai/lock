abstract class ClipboardPort {
  /// [clearAfterSeconds] <= 0 means "never clear automatically".
  Future<void> copy(String text, {required int clearAfterSeconds});
  Future<void> clear();
}
