import 'package:meta/meta.dart';

import '../../lifecycle.dart';
import '../../live_map.dart';
import '../base.dart';
import '../utils/utils.dart' as utils;
import 'derived.dart';

/// Has the members of [IObservable] that follow from the others.
abstract class ConvenientObservable<T>() implements IObservable<T> {
  @override
  void reportChanges() => get();

  @override
  T read(IReader? reader) =>
      reader == null ? get() : reader.readObservable(this);

  @override
  IObservable<R> map<R>(
    R Function(T value, IReader reader) fn, {
    String? debugName,
  }) => derived(
    (reader) => fn(read(reader), reader),
    debugName: debugName ?? '${this.debugName} (mapped)',
  );

  @override
  IObservable<T> recomputeInitiallyAndOnChange(
    DisposableStore store, [
    void Function(T value)? handleValue,
  ]) {
    store.add(utils.recomputeInitiallyAndOnChange(this, handleValue));
    return this;
  }

  @override
  IObservable<T> keepObserved(DisposableStore store) {
    store.add(utils.keepObserved(this));
    return this;
  }
}

extension FlattenObservable<T> on IObservable<IObservable<T>> {
  /// Flattens nested observables to a single observable.
  IObservable<T> flatten() => derived(
    (reader) => read(reader).read(reader),
    debugName: '$debugName (flattened)',
  );
}

/// Keeps the observers.
abstract class BaseObservable<T>() extends ConvenientObservable<T> {
  /// Can change while something iterates over it: an observer that is told of a
  /// change may add and remove others.
  @protected
  final LiveSet<IObserver> observers = LiveSet();

  @override
  void addObserver(IObserver observer) {
    final wasEmpty = observers.isEmpty;
    observers.add(observer);
    if (wasEmpty) {
      onFirstObserverAdded();
    }
  }

  @override
  void removeObserver(IObserver observer) {
    final deleted = observers.remove(observer);
    if (deleted && observers.isEmpty) {
      onLastObserverRemoved();
    }
  }

  @protected
  void onFirstObserverAdded() {}

  @protected
  void onLastObserverRemoved() {}
}
