import 'base.dart';

/// Collects the changes of the observables that an autorun or a derived value
/// has read, until it runs again.
abstract interface class IChangeTracker<S> {
  S createChangeSummary(S? previousChangeSummary);

  /// Returns whether the change matters.
  bool handleChange(ChangeContext context, S changeSummary);

  void beforeUpdate(IReader reader, S changeSummary);
}

/// A change of one observable.
class const ChangeContext(
  final IObservable<Object?> changedObservable,
  final Object? change,
) {
  /// Returns if the given observable caused the change.
  bool didChange(IObservable<Object?> observable) =>
      identical(observable, changedObservable);
}

/// Subscribes to and records changes and the last value of the given
/// [observables].
IChangeTracker<RecordedChanges> recordChanges(
  List<IObservable<Object?>> observables,
) => _ChangeRecorder(observables);

/// What [recordChanges] has recorded.
class RecordedChanges {
  final Map<IObservable<Object?>, Object?> _values = .identity();

  /// The changes in their order.
  final List<({IObservable<Object?> observable, Object? change})> changes = [];

  /// Returns the value of an [observable] that is recorded.
  T valueOf<T>(IObservable<T> observable) => _values.containsKey(observable)
      ? _values[observable] as T
      : throw ArgumentError.value(observable, 'observable', 'is not recorded');
}

class _ChangeRecorder(final List<IObservable<Object?>> _observables)
    implements IChangeTracker<RecordedChanges> {
  @override
  RecordedChanges createChangeSummary(RecordedChanges? previousChangeSummary) =>
      RecordedChanges();

  @override
  bool handleChange(ChangeContext context, RecordedChanges changeSummary) {
    for (final observable in _observables) {
      if (context.didChange(observable)) {
        changeSummary.changes.add((
          observable: observable,
          change: context.change,
        ));
      }
    }
    return true;
  }

  @override
  void beforeUpdate(IReader reader, RecordedChanges changeSummary) {
    for (final observable in _observables) {
      changeSummary._values[observable] = observable.read(reader);
    }
  }
}
