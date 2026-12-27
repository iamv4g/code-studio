import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

import 'utils.dart';

/// Tests that `utils_test.dart` runs in a process of its own, as some have to fail.
void main() {
  group('errors', () {
    ensureNoErrorsAreReportedInTestSuite();
    final events = StreamController<String>.broadcast(sync: true);
    setUpAll(() {
      events.stream.listen((text) => onUnexpectedError(StateError(text)));
    });
    tearDownAll(events.close);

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

    test('passes and leaves another timer', () {
      Timer(
        const Duration(milliseconds: 100),
        () => onUnexpectedError(StateError('late too')),
      );
    });

    test('passes with only the errors of its own', () async {
      final errors = expectReportedErrors();
      onUnexpectedError(StateError('expected'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(errors, hasLength(1));
    });

    test('fails by what listens since before', () => events.add('listened'));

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
