import '../../equals.dart';
import '../base.dart';
import '../transaction.dart';
import 'base_observable.dart';

/// Creates an observable value.
///
/// Observers get informed when the value changes. Setting a value that [equals]
/// the current one is no change. Without [equals] that is [strictEquals].
class ObservableValue<T>(
  var T _value, {
  final EqualityComparer<T> _equals = strictEquals,
  String? debugName,
}) extends BaseObservable<T> implements ISettableObservable<T> {
  @override
  final String debugName = debugName ?? 'ObservableValue';

  @override
  T get() => _value;

  @override
  void set(T value, ITransaction? transaction) =>
      _set(value, transaction, null);

  void _set(T value, ITransaction? transaction, Object? change) {
    if (change == null && _equals(_value, value)) {
      return;
    }

    final own = transaction == null ? TransactionImpl() : null;
    final tx = transaction ?? own!;
    try {
      _value = value;
      for (final observer in observers) {
        tx.updateObserver(observer, this);
        observer.handleChange(this, change);
      }
    } finally {
      own?.finish();
    }
  }

  @override
  String toString() => '$debugName: $_value';
}

/// An observable value that can say what has changed.
class ObservableValueWithChange<T, C>(
  super._value, {
  super.equals,
  super.debugName,
}) extends ObservableValue<T> implements IObservableWithChange<T, C> {
  /// With a [change] the observers are informed also when the value is the same.
  @override
  void set(T value, ITransaction? transaction, [C? change]) =>
      _set(value, transaction, change);
}
