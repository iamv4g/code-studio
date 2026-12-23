import '../../equals.dart';
import '../../event.dart';
import '../../lifecycle.dart';
import '../base.dart';
import '../transaction.dart';
import 'base_observable.dart';

/// Returns the value of [getValue], which can only change with an [event].
///
/// [getValue] gets the event, or null when there was none. Without observers it
/// is called for each read.
IObservable<T> observableFromEvent<T, A>(
  Event<A> event,
  T Function(A? args) getValue, {
  EqualityComparer<T> equals = strictEquals,
  String? debugName,
}) => FromEventObservable(event, getValue, equals, debugName: debugName);

class FromEventObservable<T, A>(
  final Event<A> _event,
  final T Function(A? args) _getValue,
  final EqualityComparer<T> _equals, {
  String? debugName,
}) extends BaseObservable<T> {
  @override
  final String debugName =
      'From Event${debugName == null ? '' : ': $debugName'}';

  T? _value;
  bool _hasValue = false;

  /// Whether an observer asked for the first value and got an error. It then has
  /// to know when there is one.
  bool _hasFailed = false;
  IDisposable? _subscription;

  @override
  void onFirstObserverAdded() => _subscription = _event.listen(_handleEvent);

  void _handleEvent(A? args) {
    final newValue = _getValue(args);
    final hadValue = _hasValue;
    if (hadValue && _equals(_value as T, newValue)) {
      return;
    }
    final isChange = hadValue || _hasFailed;
    _value = newValue;
    _hasValue = true;
    if (isChange) {
      transaction((tx) {
        for (final observer in observers) {
          tx.updateObserver(observer, this);
          observer.handleChange(this, null);
        }
      });
    }
  }

  @override
  void onLastObserverRemoved() {
    _subscription!.dispose();
    _subscription = null;
    _hasValue = false;
    _hasFailed = false;
    _value = null;
  }

  @override
  T get() {
    if (_subscription == null) {
      // no cache, as there are no subscribers to keep it updated
      return _getValue(null);
    }
    if (!_hasValue) {
      try {
        _handleEvent(null);
      } catch (_) {
        _hasFailed = true;
        rethrow;
      }
    }
    return _value as T;
  }

  /// After an error there is nothing to tell before the next event. A dependency
  /// that throws here would end the update of all who depend on it.
  @override
  void reportChanges() {
    if (!_hasFailed) {
      get();
    }
  }
}
