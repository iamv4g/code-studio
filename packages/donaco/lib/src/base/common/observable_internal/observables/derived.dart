import '../../equals.dart';
import '../../lifecycle.dart';
import '../base.dart';
import '../change_tracker.dart';
import 'derived_impl.dart';

export 'derived_impl.dart' show IDerivedReader;

/// Creates an observable that is derived from other observables.
///
/// The value is only recomputed when absolutely needed. While nobody observes
/// it, it is computed for each read and nothing is kept.
///
/// A new value that [equals] the last one is no change. Without [equals] that is
/// [strictEquals].
IObservable<T> derived<T>(
  T Function(IReader reader) computeFn, {
  EqualityComparer<T> equals = strictEquals,
  void Function()? onLastObserverRemoved,
  String? debugName,
}) => Derived<T, Null, Never>(
  computeFn,
  equals,
  handleLastObserverRemoved: onLastObserverRemoved,
  debugName: debugName,
);

/// Like [derived], but [changeTracker] collects the changes since the last
/// computation, and [computeFn] can report what has changed.
IObservableWithChange<T, C> derivedHandleChanges<T, S, C>(
  T Function(IDerivedReader<C> reader, S changeSummary) computeFn, {
  required IChangeTracker<S> changeTracker,
  EqualityComparer<T> equals = strictEquals,
  String? debugName,
}) => Derived<T, S, C>(
  null,
  equals,
  trackingComputeFn: computeFn,
  changeTracker: changeTracker,
  debugName: debugName,
);

/// Like [derived], but disposes of the last value when there is a new one, or
/// when nobody observes it any more.
IObservable<T> derivedDisposable<T extends IDisposable?>(
  T Function(IReader reader) computeFn, {
  String? debugName,
}) {
  DisposableStore? store;
  return derived(
    (reader) {
      store?.clear();
      final result = computeFn(reader);
      if (result != null) {
        // Only now, because the store can be gone after the computation, when
        // that made somebody else read the value and leave again.
        (store ??= .new()).add<IDisposable>(result);
      }
      return result;
    },
    onLastObserverRemoved: () {
      store?.dispose();
      store = null;
    },
    debugName: debugName,
  );
}
