import 'package:donaco/src/base/common/extpath.dart';
import 'package:donaco/src/base/common/platform.dart';
import 'package:test/test.dart';

import 'utils.dart';

// extpath.test.ts has no test of isEqualOrParent.
void main() {
  group('isEqualOrParent', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void check(OperatingSystem system, Map<(String, String), Object> cases) {
      final original = operatingSystem;
      addTearDown(() => operatingSystem = original);
      operatingSystem = system;
      cases.forEach((paths, expected) {
        final (path, parent) = paths;
        // One value for both, or the one with case and the one without
        final (withCase, withoutCase) = switch (expected) {
          final (bool, bool) both => both,
          _ => (expected as bool, expected),
        };
        for (final ignoreCase in [false, true]) {
          expect(
            isEqualOrParent(path, parent, ignoreCase: ignoreCase),
            ignoreCase ? withoutCase : withCase,
            reason: '$path in $parent, ignoreCase: $ignoreCase',
          );
        }
      });
    }

    test('with /', () {
      check(.linux, {
        ('/a/b', '/a/b'): true,
        ('/a/b', '/a'): true,
        ('/a/b', '/a/'): true,
        ('/a/b', '/'): true,
        ('/ab', '/a'): false,
        ('/a', '/a/'): false,
        ('/a', '/a/b'): false,
        ('/a/b', '/c'): false,
        ('/a/b', ''): false,
        ('', '/a'): false,
        ('', ''): true,
        ('/A/b', '/a'): (false, true),
        ('/A/b', '/a/'): (false, true),
        ('/A', '/a'): (false, true),
        ('/AB', '/a'): false,
        ('/a/../b/c', '/b'): true,
        ('/a/../b/c', '/a'): false,
        ('/b/c', '/a/../b'): true,
        (r'/a\b', '/a'): false,
      });
    });

    test(r'with \', () {
      check(.windows, {
        (r'C:\a\b', r'C:\a'): true,
        (r'C:\a\b', 'C:\\'): true,
        (r'C:\a\b', r'c:\A'): (false, true),
        (r'C:\ab', r'C:\a'): false,
        (r'C:\a/b', r'C:\a'): false,
        (r'C:\a\..\b\c', r'C:\b'): true,
      });
    });
  });
}
