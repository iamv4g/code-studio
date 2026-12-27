import 'dart:async';

import 'package:donaco/src/base/common/errors.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

/// Disposes of what a test adds, when the test has ended.
class TestDisposables {
  late DisposableStore _store;

  T add<T extends IDisposable>(T o) => _store.add(o);
}

/// Something that is another one in each test. `package:test` keeps it in the zone
/// of the test for itself; without it all errors count for the current test.
Object? get _currentTest => Zone.current[#test.invoker];

/// The tests that have begun, of those that collect their errors.
final _begun = Expando<bool>();

/// Gives what is reported from now on to [onError], and returns the handler from
/// before. What comes from a timer that an earlier test has left behind goes there.
ErrorListener _listenToErrors(ErrorListener onError) {
  final previous = errorHandler.unexpectedErrorHandler;
  final test = _currentTest;
  if (test != null) _begun[test] = true;
  errorHandler.unexpectedErrorHandler = (error, stackTrace) {
    final source = _currentTest;
    final isOfEarlierTest =
        source != null && !identical(source, test) && _begun[source] == true;
    (isOfEarlierTest ? previous : onError)(error, stackTrace);
  };
  return previous;
}

/// Collects what is given to [onUnexpectedError].
///
/// Its own handler throws from a timer. A test without `await` has often ended by
/// then and passes.
class _ReportedErrors {
  final List<(Object, StackTrace)> _errors = [];
  late ErrorListener _previous;

  void start() {
    _previous = _listenToErrors(
      (error, stackTrace) => _errors.add((error, stackTrace)),
    );
  }

  /// Puts the handler from before [start] back. Throws if there was an error.
  void end() {
    errorHandler.unexpectedErrorHandler = _previous;
    if (_errors.isNotEmpty) {
      final errors = [
        for (final (error, stackTrace) in _errors) '$error\n$stackTrace',
      ];
      _errors.clear();
      throw StateError(
        'Errors that were reported and not expected: ${errors.length}. A test '
        'that expects one calls expectReportedErrors.\n${errors.join('\n')}',
      );
    }
  }
}

/// Fails each test of the current group in which an error was given to
/// [onUnexpectedError], unless the test expects it. At the top of `main` it holds
/// for the whole file.
void ensureNoErrorsAreReportedInTestSuite() {
  final errors = _ReportedErrors();
  setUp(errors.start);
  tearDown(errors.end);
}

/// Lets the current test have errors that are given to [onUnexpectedError] from
/// now on. The test has to look at them itself, in the result.
List<Object> expectReportedErrors() {
  final errors = <Object>[];
  final previous = _listenToErrors((error, _) => errors.add(error));
  addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
  return errors;
}

/// Use this function to ensure that all disposables are cleaned up at the end
/// of each test in the current suite. It also fails the tests of
/// [ensureNoErrorsAreReportedInTestSuite].
///
/// Use [markAsSingleton] if disposable singletons are created lazily that are
/// allowed to outlive the test. Make sure that the singleton properly registers
/// all child disposables so that they are excluded too.
///
/// The result can optionally be used to track disposables in the test. They
/// will be automatically disposed on test teardown.
TestDisposables ensureNoDisposablesAreLeakedInTestSuite() {
  final disposables = TestDisposables();
  late DisposableTracker tracker;
  // First, so that it also hears what comes from the dispose at the end.
  ensureNoErrorsAreReportedInTestSuite();
  setUp(() {
    disposables._store = DisposableStore();
    tracker = DisposableTracker();
    setDisposableTracker(tracker);
  });

  // Upstream leaves this out for a test that failed. Here it reports the leaks
  // of such a test too, after its own error.
  tearDown(() {
    disposables._store.dispose();
    setDisposableTracker(null);
    _throwIfLeaking(tracker);
  });
  return disposables;
}

void throwIfDisposablesAreLeaked(void Function() body) {
  final tracker = DisposableTracker();
  setDisposableTracker(tracker);
  body();
  setDisposableTracker(null);
  _throwIfLeaking(tracker);
}

void _throwIfLeaking(DisposableTracker tracker) {
  if (tracker.computeLeakingDisposables() case (:final leaks, :final details)) {
    throw StateError(
      'There are ${leaks.length} undisposed disposables!$details',
    );
  }
}
