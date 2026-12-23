// Upstream: src/vs/base/test/common/assert.test.ts

import 'package:donaco/src/base/common/assert.dart';
import 'package:donaco/src/base/common/errors.dart';
import 'package:test/test.dart';

void main() {
  group('Assert', () {
    group('throws a provided error object', () {
      void throwsTheProvided(Object originalError) => expect(
        () => assertThat(false, error: originalError),
        throwsA(same(originalError)),
        reason: 'Must throw the provided error instance.',
      );

      test('generic error', () {
        throwsTheProvided(StateError('Oh no!'));
      });

      test('cancellation error', () {
        throwsTheProvided(const CancellationError());
      });

      test('readonly error', () {
        // Upstream's ReadonlyError is an UnsupportedError in Dart.
        throwsTheProvided(
          UnsupportedError('World is read-only and cannot be changed'),
        );
      });
    });
  });

  group('not in upstream', () {
    List<String> reported(void Function() body) {
      final messages = <String>[];
      final handler = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (error, _) =>
          messages.add((error as BugIndicatingError).message);
      try {
        body();
      } finally {
        errorHandler.unexpectedErrorHandler = handler;
      }
      return messages;
    }

    test('assertThat', () {
      assertThat(true, error: StateError('unused'));
      expect(
        () => assertThat(false),
        throwsA(
          isA<BugIndicatingError>().having(
            (error) => error.message,
            'message',
            'Assertion Failed: unexpected state',
          ),
        ),
      );
      expect(
        () => assertThat(false, message: 'why'),
        throwsA(
          isA<BugIndicatingError>().having(
            (error) => error.message,
            'message',
            'Assertion Failed: why',
          ),
        ),
      );
    });

    test('softAssert reports instead of throwing', () {
      expect(reported(() => softAssert(true)), isEmpty);
      expect(reported(() => softAssert(false)), ['Soft Assertion Failed']);
      expect(reported(() => softAssert(false, 'why')), ['why']);
    });

    test('assertFn reports instead of throwing', () {
      expect(reported(() => assertFn(() => true)), isEmpty);
      expect(reported(() => assertFn(() => false)), ['Assertion Failed']);
    });

    test('checkAdjacentItems', () {
      bool isLess(int a, int b) => a < b;
      expect(checkAdjacentItems(<int>[], isLess), true);
      expect(checkAdjacentItems([2], isLess), true);
      expect(checkAdjacentItems([1, 2, 3], isLess), true);
      expect(checkAdjacentItems([1, 2, 2], isLess), false);
      expect(checkAdjacentItems([2, 1, 3], isLess), false);
    });
  });
}
