import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/password_generator.dart';

void main() {
  final gen = PasswordGenerator();

  test('always satisfies policy: length and every enabled category', () {
    for (final len in [8, 12, 20, 64, 128]) {
      final policy = PasswordPolicy(length: len);
      for (var i = 0; i < 500; i++) {
        final p = gen.generate(policy);
        expect(policy.isSatisfiedBy(p), isTrue, reason: p);
      }
    }
  });

  test('guarantee holds even at the shortest length with a seeded RNG', () {
    final seeded = PasswordGenerator(random: Random(42));
    const policy = PasswordPolicy(length: 8);
    for (var i = 0; i < 2000; i++) {
      expect(policy.isSatisfiedBy(seeded.generate(policy)), isTrue);
    }
  });

  test('respects disabled categories', () {
    const policy = PasswordPolicy(length: 30, symbols: false, digits: false);
    for (var i = 0; i < 200; i++) {
      final p = gen.generate(policy);
      expect(RegExp(r'^[A-Za-z]+$').hasMatch(p), isTrue);
      expect(policy.isSatisfiedBy(p), isTrue);
    }
  });

  test('excludeAmbiguous removes look-alike characters', () {
    const policy = PasswordPolicy(length: 40, excludeAmbiguous: true);
    for (var i = 0; i < 200; i++) {
      final p = gen.generate(policy);
      for (final c in PasswordPolicy.ambiguousChars.split('')) {
        expect(p.contains(c), isFalse);
      }
    }
  });

  test('rejects invalid policies', () {
    expect(
      () => gen.generate(const PasswordPolicy(length: 7)),
      throwsArgumentError,
    );
    expect(
      () => gen.generate(const PasswordPolicy(length: 129)),
      throwsArgumentError,
    );
    expect(
      () => gen.generate(
        const PasswordPolicy(
          lower: false,
          upper: false,
          digits: false,
          symbols: false,
        ),
      ),
      throwsArgumentError,
    );
  });

  test('no duplicates across 5000 passwords; all characters are reachable', () {
    final seen = <String>{};
    final chars = <String>{};
    for (var i = 0; i < 5000; i++) {
      final p = gen.generate();
      seen.add(p);
      chars.addAll(p.split(''));
    }
    expect(seen.length, 5000);
    final all = const PasswordPolicy().pools.join();
    expect(chars.length, all.length);
  });

  test('the guaranteed character is not always in the same position', () {
    // Guards against forgetting to shuffle: the first char must vary in category.
    final firstIsLower = <bool>{};
    for (var i = 0; i < 300; i++) {
      firstIsLower.add(PasswordPolicy.lowerChars.contains(gen.generate()[0]));
    }
    expect(firstIsLower.length, 2);
  });
}
