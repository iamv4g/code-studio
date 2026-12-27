import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// Tests that `utils_test.dart` runs in a process of its own, as some have to fail.
void main() {
  group('errors', () {
    ensureNoErrorsAreReportedInTestSuite();

    test('fails', () => onUnexpectedError(StateError('hidden')));

    test('passes after one that fails', () {});

    test('passes and leaves a timer', () {
      Timer(
        const Duration(milliseconds: 100),
        () => onUnexpectedError(StateError('late')),
      );
    });

    test('passes while the timer reports an error', () async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });

    test('passes with an error that it expects', () {
      final errors = expectReportedErrors();
      onUnexpectedError(StateError('expected'));
      expect(errors, [isA<StateError>()]);
    });
  });

  group('disposables', () {
    final disposables = ensureNoDisposablesAreLeakedInTestSuite();

    test('fails too', () => onUnexpectedError(StateError('hidden')));

    test('fails by what comes at its end', () {
      expectReportedErrors();
      disposables.add(
        toDisposable(() => onUnexpectedError(StateError('at the end'))),
      );
    });
  });
}
