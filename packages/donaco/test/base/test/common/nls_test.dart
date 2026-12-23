// Upstream: src/vs/base/test/common/nls.test.ts
import 'package:donaco/src/nls.dart';
import 'package:test/test.dart';

import 'utils.dart';

void main() {
  const nls = Nls('vs/some/file');

  group('NLS', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('localize replaces placeholders by index', () {
      expect(nls.localize('key0', '{0} {1} {2}', ['a', 'b', 'c']), 'a b c');
    });

    test('localize replaces multi digit placeholders', () {
      final args = [for (var i = 0; i < 12; i++) 'a$i'];
      expect(
        nls.localize('key1', '{0} {1} {9} {10} {11}', args),
        'a0 a1 a9 a10 a11',
      );
    });

    test('localize keeps placeholders that are not replaceable', () {
      expect(nls.localize('key2', '{0} {1}', ['a', Object()]), 'a {1}');
    });
  });

  // Our own.
  group('NLS, what upstream does not test', () {
    tearDown(() => messageLookup = null);

    test('values are written as in JavaScript', () {
      expect(
        nls.localize('key', '{0} {1} {2} {3}', [1, 1.0, true, null]),
        '1 1 true null',
      );
    });

    test('a placeholder without an argument is undefined', () {
      expect(
        nls.localize('key', '{1} {99999999999999999999}', ['a']),
        'undefined undefined',
      );
      expect(nls.localize('key', '{0}'), '{0}');
    });

    test('a translation is found by its file and key', () {
      final asked = <(String, String)>[];
      messageLookup = (file, key) {
        asked.add((file, key));
        return key == 'hello' ? '{1} und {0}' : null;
      };
      expect(nls.localize('hello', '{0} and {1}', ['a', 'b']), 'b und a');
      expect(nls.localize('other', '{0} or {1}', ['a', 'b']), 'a or b');
      expect(asked, [('vs/some/file', 'hello'), ('vs/some/file', 'other')]);
    });
  });
}
