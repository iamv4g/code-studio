import '../base.dart';
import 'base_observable.dart';

/// An efficient observable whose value never changes.
class ConstObservable<T>(final T _value) extends ConvenientObservable<T> {
  @override
  String get debugName => toString();

  @override
  T get() => _value;

  @override
  void addObserver(IObserver observer) {}

  @override
  void removeObserver(IObserver observer) {}

  @override
  String toString() => 'Const: $_value';
}
