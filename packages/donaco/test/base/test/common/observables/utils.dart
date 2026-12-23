import 'package:donaco/src/base/common/observable.dart';

/// An observable value that writes down how it is used.
class LoggingObservableValue<T>(
  @override final String debugName,
  var T _value,
  final Log _logger,
) extends BaseObservable<T> implements ISettableObservable<T> {
  @override
  void onFirstObserverAdded() => _logger.log('$debugName.firstObserverAdded');

  @override
  void onLastObserverRemoved() => _logger.log('$debugName.lastObserverRemoved');

  @override
  T get() {
    _logger.log('$debugName.get');
    return _value;
  }

  @override
  void set(T value, ITransaction? transaction) {
    if (_value == value) {
      return;
    }

    if (transaction == null) {
      _transaction((tx) => set(value, tx));
      return;
    }

    _logger.log('$debugName.set (value $value)');

    _value = value;

    for (final observer in observers) {
      transaction.updateObserver(observer, this);
      observer.handleChange(this, null);
    }
  }

  @override
  String toString() => '$debugName: $_value';
}

/// The parameter of [LoggingObservableValue.set] hides the function.
void _transaction(void Function(ITransaction tx) fn) => transaction(fn);

class Log {
  final List<String> _entries = [];

  void log(String message) => _entries.add(message);

  List<String> getAndClearEntries() {
    final entries = [..._entries];
    _entries.clear();
    return entries;
  }
}
