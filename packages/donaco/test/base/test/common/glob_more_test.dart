import 'dart:math';

import 'package:donaco/src/base/common/glob.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:test/test.dart';

import 'utils.dart';

// What glob.test.ts does not test. The results are those of upstream.
void main() {
  group('GlobPattern', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void check(Map<(String, String), bool> cases, {bool? ignoreCase}) =>
        cases.forEach(
          (key, expected) => expect(
            GlobPattern(key.$1).matches(key.$2, ignoreCase: ignoreCase),
            expected,
            reason: '${key.$1} and ${key.$2}',
          ),
        );

    test('what is not closed is left out', () {
      check({
        ('*a{b', 'xa'): true,
        ('*a{b', 'xab'): false,
        ('*a[b', 'xa'): true,
        ('?}', 'x'): true,
        ('?}', 'x}'): false,
        ('?]', 'x]'): false,
        ('?]', 'x'): false,
        // Takes any character
        ('?[!]', 'xy'): true,
        // The braces end at the first }, and so {b,c is not closed.
        ('?{a,{b,c}d}', 'xad'): true,
        ('?{a,{b,c}d}', 'xd'): true,
        ('?{a,{b,c}d}', 'xcd'): false,
        ('?{a,{b,c}d}', 'xa'): false,
      });
    });

    test('ranges', () {
      check({
        ('?[a-c]', 'xa'): true,
        ('?[a-c]', 'xc'): true,
        ('?[a-c]', 'xd'): false,
        ('?[a-c]', 'x-'): false,
        ('?[a-cd]', 'xd'): true,
        ('?[a-]', 'x-'): true,
        ('?[-a]', 'x-'): true,
        ('?[a-a]', 'xa'): true,
        ('?[c-a]', 'xb'): false,
        ('?[!a-c]', 'x/'): true,
        ('?[a/]', 'x/'): false,
        ('?[]a]', 'x]'): true,
        ('?[!]a]', 'x]'): false,
      });
    });

    test('ranges without regard to case', () {
      check(ignoreCase: true, {
        ('?[a-c]', 'xB'): true,
        ('?[A-C]', 'xb'): true,
        ('?[!a-c]', 'xB'): false,
        ('?[!a-c]', 'xD'): true,
        // From Z to a there are also signs.
        ('?[Z-a]', 'x_'): true,
        ('?[Z-a]', 'xz'): true,
        ('?[Z-a]', 'xb'): false,
      });
    });

    test('** at the end and between names', () {
      check({
        ('a/**', 'a'): true,
        ('a/**', 'a/'): true,
        ('a/**', r'a\b/c'): true,
        ('a/**', 'ab'): false,
        ('a/**/b', 'a/b'): true,
        ('a/**/b', 'a/x/y/b'): true,
        ('a/**/b', 'a/xb'): false,
        ('a/**/**/b?', 'a/x/bc'): true,
        ('**', 'a/b'): true,
        ('**', 'a\nb'): false,
        ('**/**', 'a\u2028b'): false,
        ('**/a*', 'x\ny/ab'): true,
      });
    });

    test('literals with several backslashes', () {
      check({
        (r'a b\\c', r'a b\\c'): true,
        (r'a b\\c', r'a b\/c'): false,
        (r'a b\\c', r'a b/\c'): false,
        (r'a b\c/d', r'a b\c\d'): true,
      });
    });

    test('gives up after 8192 characters', () {
      // The brace is not closed, so that the pattern is only `*`.
      check({
        ('*{${'a' * 8190}', 'x'): true,
        ('*{${'a' * 8191}', 'x'): false,
        // In the expression `*` has 8 characters.
        ('*${'a' * 8184}', 'a' * 8184): true,
        ('*${'a' * 8185}', 'a' * 8185): false,
        // Several in turn count as one.
        ('a${'*' * 8000}b?', 'axb1'): true,
      });
    });

    test('one of several ends', () {
      check(ignoreCase: false, {
        ('**/*.{ts,d.js}', 'a/b.ts'): true,
        ('**/*.{ts,d.js}', '.ts'): true,
        ('**/*.{ts,d.js}', 'a/ts'): false,
        ('**/*.{ts,d.js}', 'b.d.js'): true,
        ('**/*.{ts,d.js}', 'b.js'): false,
        ('**/*.{ts,d.js}', 'b.TS'): false,
        ('**/*.{${'a,' * 3000}ts}', 'b.ts'): true,
        ('**/*.{${'a,' * 4100}ts}', 'b.ts'): false,
      });
      check(ignoreCase: true, {
        ('**/*.{ts,js}', 'b.TS'): true,
        ('**/*.{ts,js}', 'b.T'): false,
        ('**/*.{ts,js}', 'b.ta'): false,
        ('**/*.{ts,js}', 's'): false,
        // The Kelvin sign is a k for a comparison of texts in lower case, but
        // not for a regular expression.
        ('**/*.{k,mk}', 'x.K'): true,
        ('**/*.{k,mk}', 'x.\u212a'): false,
        ('**/k*', '\u212a'): false,
        ('**/k', '\u212a'): true,
        ('**/*.k', 'x.\u212a'): true,
      });
    });

    test('several ** in a deep path take no time', () {
      final path = '/${'a/' * 2000}b';
      final pattern = GlobPattern('**/a/**/a/**/a/**/a/**/a/**/c*');
      final watch = Stopwatch()..start();
      expect(pattern.matches(path), isFalse);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('a pattern with very many states', () {
      // After each a another place can be the right one.
      final pattern = GlobPattern('*a${'?' * 12}b');
      final expression = RegExp('a.{12}b\$');
      final random = Random(1);
      var matching = 0;
      for (var i = 0; i < 300; i++) {
        final path = [for (var j = 0; j < 100; j++) 'aab'[random.nextInt(3)]]
            .join();
        final expected = expression.hasMatch(path);
        expect(pattern.matches(path), expected, reason: path);
        matching += expected ? 1 : 0;
      }
      expect(matching, inInclusiveRange(30, 270));
    });

    test('a name with many characters', () {
      // Each place in the name is a state of its own.
      check({
        ('?' * 300, 'a' * 300): true,
        ('?' * 300, 'a' * 299): false,
        ('?' * 300, '\u0080' * 300): true,
        ('?' * 300, '\u007f' * 300): true,
        // The character after the last one of the table.
        ('??', '\u0080\u0000'): true,
      });
    });

    test('a path with very many different characters', () {
      final path = String.fromCharCodes([
        for (var code = 0x4e00; code < 0x4e00 + 10000; code++) code,
      ]);
      final pattern = GlobPattern('*\u4e01*z');
      for (final _ in [1, 2]) {
        expect(pattern.matches(path), isFalse);
        expect(pattern.matches('${path}z'), isTrue);
        expect(pattern.matches('${path.substring(2)}z'), isFalse);
      }
    });

    test('the base', () {
      final original = operatingSystem;
      addTearDown(() => operatingSystem = original);
      operatingSystem = .linux;
      expect(GlobPattern('', base: '/a').matches('/a'), isFalse);
      expect(GlobPattern('/', base: '/a').matches('/a'), isTrue);
      expect(GlobPattern('/', base: '/a').matches('/a/'), isTrue);
      expect(GlobPattern('b*', base: '/a/').matches('/a//b'), isTrue);
      // Longer than the path
      expect(GlobPattern('/', base: '/a/x/../..').matches('/a'), isTrue);
    });

    test('is written for the system of the user', () {
      final original = operatingSystem;
      addTearDown(() => operatingSystem = original);
      final pattern = GlobPattern('*.js', base: '/x/./y');
      for (final _ in [1, 2]) {
        operatingSystem = .windows;
        expect(pattern.normalized.base, r'\x\y');
        expect(pattern.normalized, same(pattern.normalized));
        operatingSystem = .linux;
        expect(pattern.normalized.base, '/x/y');
        expect(pattern.normalized.pattern, '*.js');
      }
      final normal = GlobPattern('*.js', base: '/x');
      expect(normal.normalized, same(normal));
      final plain = GlobPattern('*.js');
      expect(plain.normalized, same(plain));
    });

    test('toString', () {
      expect('${GlobPattern('*.js')}', '*.js');
      expect('${GlobPattern('*.js', base: '/a')}', '/a: *.js');
    });
  });
}
