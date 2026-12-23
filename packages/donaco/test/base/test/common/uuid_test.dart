// Upstream: src/vs/base/test/common/uuid.test.ts
import 'package:donaco/src/base/common/uuid.dart';
import 'package:test/test.dart';

import 'utils.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

void main() {
  group('UUID', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('generation', () {
      final asHex = generateUuid();
      expect(asHex, hasLength(36));
      expect(asHex[14], '4');
      expect(asHex[19], isIn(['8', '9', 'a', 'b']));
    });

    test('self-check', () {
      final watch = Stopwatch()..start();
      while (watch.elapsedMilliseconds < 50) {
        expect(generateUuid(), matches(_uuid));
      }
    });

    test('prefixedUuid', () {
      const namespace = 'abc';
      final result = prefixedUuid(namespace);
      expect(result, startsWith('$namespace-'));
      expect(result, hasLength(namespace.length + 1 + 36));
      expect(result.substring(namespace.length + 1), matches(_uuid));
    });

    // Our own.
    test('every digit apart from the version takes all its values', () {
      final seen = [for (var i = 0; i < 36; i++) <String>{}];
      for (var i = 0; i < 2000; i++) {
        for (final (index, digit) in generateUuid().split('').indexed) {
          seen[index].add(digit);
        }
      }
      expect(
        [for (final digits in seen) digits.length],
        [
          for (var i = 0; i < 36; i++)
            switch (i) {
              8 || 13 || 14 || 18 || 23 => 1,
              19 => 4,
              _ => 16,
            },
        ],
      );
    });
  });
}
