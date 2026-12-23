import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:test/test.dart';

/// Disposes of what a test adds, when the test has ended.
class TestDisposables {
  late DisposableStore _store;

  T add<T extends IDisposable>(T o) => _store.add(o);
}

/// Use this function to ensure that all disposables are cleaned up at the end
/// of each test in the current suite.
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
