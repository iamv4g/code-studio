import '../../event.dart';
import '../../lifecycle.dart';
import '../base.dart';
import '../transaction.dart';
import 'base_observable.dart';

/// Returns a signal that is triggered by each [event].
IObservable<void> observableSignalFromEvent(
  Event<Object?> event, {
  String? debugName,
}) => _FromEventObservableSignal(
  event,
  debugName ?? 'Observable Signal From Event',
);

class _FromEventObservableSignal(
  final Event<Object?> _event,
  @override final String debugName,
) extends BaseObservable<void> {
  IDisposable? _subscription;

  @override
  void onFirstObserverAdded() => _subscription = _event.listen(_handleEvent);

  void _handleEvent(Object? _) => transaction((tx) {
    for (final observer in observers) {
      tx.updateObserver(observer, this);
      observer.handleChange(this, null);
    }
  });

  @override
  void onLastObserverRemoved() {
    _subscription!.dispose();
    _subscription = null;
  }

  @override
  void get() {}
}
