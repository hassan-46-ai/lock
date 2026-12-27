import 'dart:math';

/// Settings for password generation.
class PasswordPolicy {
  static const int minLength = 8;
  static const int maxLength = 128;
  static const String lowerChars = 'abcdefghijklmnopqrstuvwxyz';
  static const String upperChars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String digitChars = '0123456789';
  static const String symbolChars = r'!@#$%^&*()-_=+[]{};:,.?/~';
  static const String ambiguousChars = 'Il1O0o';

  final int length;
  final bool lower;
  final bool upper;
  final bool digits;
  final bool symbols;
  final bool excludeAmbiguous;

  const PasswordPolicy({
    this.length = 20,
    this.lower = true,
    this.upper = true,
    this.digits = true,
    this.symbols = true,
    this.excludeAmbiguous = false,
  });

  /// One character pool per enabled category.
  List<String> get pools {
    String f(String s) => excludeAmbiguous
        ? s.split('').where((c) => !ambiguousChars.contains(c)).join()
        : s;
    return [
      if (lower) f(lowerChars),
      if (upper) f(upperChars),
      if (digits) f(digitChars),
      if (symbols) f(symbolChars),
    ];
  }

  void validate() {
    if (pools.isEmpty) {
      throw ArgumentError('At least one character category must be enabled.');
    }
    if (length < minLength || length > maxLength) {
      throw ArgumentError('Length must be between $minLength and $maxLength.');
    }
    if (length < pools.length) {
      throw ArgumentError('Length is too short for the selected categories.');
    }
  }

  /// True if [password] has the right length, only allowed characters, and at
  /// least one character from every enabled category.
  bool isSatisfiedBy(String password) {
    if (password.length != length) return false;
    final p = pools;
    final all = p.join();
    if (!password.split('').every(all.contains)) return false;
    return p.every((pool) => password.split('').any(pool.contains));
  }

  double get estimatedEntropyBits =>
      length * (log(pools.join().length) / ln2);
}

/// Cryptographically secure password generator.
///
/// Uses [Random.secure] (OS CSPRNG). `Random.nextInt` is uniform over its
/// range, so there is no modulo bias. Each enabled category is guaranteed at
/// least one character, the rest are drawn from the union, and the result is
/// shuffled with a Fisher-Yates shuffle driven by the same CSPRNG.
class PasswordGenerator {
  final Random _rng;

  /// [random] is injectable for tests only. Production code must use the default.
  PasswordGenerator({Random? random}) : _rng = random ?? Random.secure();

  String generate([PasswordPolicy policy = const PasswordPolicy()]) {
    policy.validate();
    final pools = policy.pools;
    final chars = <String>[
      for (final p in pools) p[_rng.nextInt(p.length)],
    ];
    final all = pools.join();
    while (chars.length < policy.length) {
      chars.add(all[_rng.nextInt(all.length)]);
    }
    for (var i = chars.length - 1; i > 0; i--) {
      final j = _rng.nextInt(i + 1);
      final t = chars[i];
      chars[i] = chars[j];
      chars[j] = t;
    }
    return chars.join();
  }
}
