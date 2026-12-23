import '../base.dart';
import '../transaction.dart';
import 'base_observable.dart';

/// A signal can be triggered to invalidate observers.
///
/// Signals don't have a value - when they are triggered they indicate a change.
/// However, signals can carry a delta that is passed to observers.
class ObservableSignal<C>({String? debugName})
    extends BaseObservable<void>
    implements IObservableWithChange<void, C> {
  @override
  final String debugName = debugName ?? 'Observable Signal';

  void trigger(ITransaction? tx, [C? change]) {
    if (tx == null) {
      transaction((tx) => trigger(tx, change));
      return;
    }

    for (final observer in observers) {
      tx.updateObserver(observer, this);
      observer.handleChange(this, change);
    }
  }

  @override
  void get() {}

  @override
  String toString() => debugName;
}
