import '../../errors.dart';
import '../../lifecycle.dart';
import '../base.dart';

/// Makes sure the observable keeps its cache until the result is disposed of.
IDisposable keepObserved(IObservable<Object?> observable) {
  final observer = _KeepAliveObserver<Object?>(forceRecompute: false);
  observable.addObserver(observer);
  return toDisposable(() => observable.removeObserver(observer));
}

/// This converts the given observable into an autorun.
///
/// [handleValue] gets the value now and after each update. If there is no value
/// because its computation threw, the error is reported instead.
IDisposable recomputeInitiallyAndOnChange<T>(
  IObservable<T> observable, [
  void Function(T value)? handleValue,
]) {
  final observer = _KeepAliveObserver<T>(
    forceRecompute: true,
    handleValue: handleValue,
  );
  observable.addObserver(observer);
  observer
    ..beginUpdate(observable)
    ..endUpdate(observable);

  return toDisposable(() => observable.removeObserver(observer));
}

class _KeepAliveObserver<T>({
  required final bool _forceRecompute,
  final void Function(T value)? _handleValue,
}) implements IObserver {
  int _counter = 0;

  @override
  void beginUpdate(IObservable<Object?> observable) => _counter++;

  @override
  void endUpdate(IObservable<Object?> observable) {
    try {
      if (_counter == 1 && _forceRecompute) {
        final T value;
        try {
          if (_handleValue == null) {
            observable.reportChanges();
            return;
          }
          value = observable.get() as T;
        } catch (error, stackTrace) {
          // It would leave the other observers without the end of their update.
          onBugIndicatingError(error, stackTrace);
          return;
        }
        _handleValue(value);
      }
    } finally {
      _counter--;
    }
  }

  @override
  void handlePossibleChange(IObservable<Object?> observable) {}

  @override
  void handleChange(IObservable<Object?> observable, Object? change) {}
}
