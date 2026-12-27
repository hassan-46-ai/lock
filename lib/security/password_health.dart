import 'dart:convert';

import 'package:cryptography/dart.dart';

/// Password quality checks used for the dashboard "vault health" score.
class PasswordHealth {
  static int categories(String pw) {
    var c = 0;
    if (RegExp(r'[a-z]').hasMatch(pw)) c++;
    if (RegExp(r'[A-Z]').hasMatch(pw)) c++;
    if (RegExp(r'[0-9]').hasMatch(pw)) c++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(pw)) c++;
    return c;
  }

  static bool isWeak(String pw) => pw.length < 12 || categories(pw) < 3;

  /// SHA-256 digest used only in memory to detect reused passwords without
  /// keeping the passwords themselves in the index.
  static String digest(String pw) =>
      base64Encode(const DartSha256().hashSync(utf8.encode(pw)).bytes);

  static int score({
    required int total,
    required int weak,
    required int reused,
  }) {
    if (total == 0) return 100;
    final bad = (weak + reused).clamp(0, total);
    return (100 * (total - bad) / total).round();
  }
}
