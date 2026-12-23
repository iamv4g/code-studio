import '../errors.dart';
import '../lifecycle.dart';

/// Represents an observable value.
///
/// Implementations extend `BaseObservable`, which has the members below the
/// first four.
abstract interface class IObservable<T> {
  /// Returns the current value.
  ///
  /// Calls [IObserver.handleChange] if the observable notices that the value
  /// changed. Must not be called from [IObserver.handleChange]!
  T get();

  /// Forces the observable to check for changes and report them.
  ///
  /// Has the same effect as calling [get], but does not force the observable to
  /// actually construct the value, e.g. if change deltas are used. Calls
  /// [IObserver.handleChange] if the observable notices that the value changed.
  /// Must not be called from [IObserver.handleChange]!
  void reportChanges();

  /// Adds the observer to the set of subscribed observers.
  ///
  /// This method is idempotent.
  void addObserver(IObserver observer);

  /// Removes the observer from the set of subscribed observers.
  ///
  /// This method is idempotent.
  void removeObserver(IObserver observer);

  /// Reads the current value and subscribes the reader to this observable.
  ///
  /// Calls [IReader.readObservable] if a reader is given, otherwise [get].
  T read(IReader? reader);

  /// Makes sure this value is computed eagerly.
  IObservable<T> recomputeInitiallyAndOnChange(
    DisposableStore store, [
    void Function(T value)? handleValue,
  ]);

  /// Makes sure this value is cached.
  IObservable<T> keepObserved(DisposableStore store);

  /// Creates a derived observable that depends on this observable.
  ///
  /// Use the reader to read other observables.
  IObservable<R> map<R>(
    R Function(T value, IReader reader) fn, {
    String? debugName,
  });

  /// A human-readable name for debugging purposes.
  String get debugName;
}

/// An observable that says with each change what has changed.
///
/// Upstream has this as the only interface, with `unknown` for observables that
/// do not say it.
abstract interface class IObservableWithChange<T, C>
    implements IObservable<T> {}

/// Represents an observer that can be subscribed to an observable.
///
/// If an observer is subscribed to an observable and that observable didn't
/// signal a change through one of the observer methods, the observer can assume
/// that the observable didn't change. If an observable reported a possible
/// change, [IObservable.reportChanges] forces the observable to report an actual
/// change if there was one.
abstract interface class IObserver {
  /// Signals that the given observable might have changed and a transaction
  /// potentially modifying that observable started.
  ///
  /// Before the given observable can call this method again, it must call
  /// [endUpdate].
  ///
  /// Implementations must not get/read the value of other observables, as they
  /// might not have received this event yet! The method
  /// [IObservable.reportChanges] can be used to force the observable to report
  /// the changes.
  void beginUpdate(IObservable<Object?> observable);

  /// Signals that the transaction that potentially modified the given
  /// observable ended.
  ///
  /// This is a good place to react to (potential) changes.
  void endUpdate(IObservable<Object?> observable);

  /// Signals that the given observable might have changed.
  ///
  /// The method [IObservable.reportChanges] can be used to force the observable
  /// to report the changes. Implementations must not get/read the value of other
  /// observables, as they might not have received this event yet! The change
  /// should be processed lazily or in [endUpdate].
  void handlePossibleChange(IObservable<Object?> observable);

  /// Signals that the given [observable] changed.
  ///
  /// Implementations must not get/read the value of other observables, as they
  /// might not have received this event yet! The change should be processed
  /// lazily or in [endUpdate].
  ///
  /// [change] indicates how or why the value changed.
  void handleChange(IObservable<Object?> observable, Object? change);
}

/// A reader allows code to track what it depends on, so the caller knows when
/// the computed value or produced side-effect is no longer valid.
///
/// Use `derived` or `autorun` to turn code that needs a reader into an
/// observable or an effect. It can only be used while that code runs.
abstract interface class IReader {
  /// Reads the value of an observable and subscribes to it.
  T readObservable<T>(IObservable<T> observable);

  /// Items in this store get disposed just before the observable recomputes or
  /// reruns, or when it becomes unobserved.
  DisposableStore get store;

  /// Items in this store get disposed just after the observable recomputes or
  /// reruns, or when it becomes unobserved.
  ///
  /// This is important if the current run needs the undisposed result from the
  /// last run.
  ///
  /// Warning: Items in this store might still get disposed before dependents
  /// (that read the now disposed value in the past) are recomputed with the new
  /// (undisposed) value! A clean solution for this is ref counting.
  DisposableStore get delayedStore;
}

/// An observable whose value can be set.
abstract interface class ISettableObservable<T> implements IObservable<T> {
  /// Sets the value of the observable.
  ///
  /// Use a transaction to batch multiple changes, and null for a change of its
  /// own. It is not optional, so that nobody forgets it within a transaction.
  void set(T value, ITransaction? transaction);
}

/// Batches several changes, so that observers react once.
abstract interface class ITransaction {
  /// Calls [IObserver.beginUpdate] immediately and [IObserver.endUpdate] when
  /// the transaction ends.
  void updateObserver(IObserver observer, IObservable<Object?> observable);
}

/// Reports a bug that the caller recovers from.
void handleBugIndicatingErrorRecovery(String message) =>
    onUnexpectedError(StateError('BugIndicatingErrorRecovery: $message'));
