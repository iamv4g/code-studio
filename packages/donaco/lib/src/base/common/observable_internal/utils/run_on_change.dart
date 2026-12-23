import '../../lifecycle.dart';
import '../base.dart';
import '../change_tracker.dart';
import '../reactions/autorun.dart';

/// Calls [callback] with each new value, but not with the current one.
///
/// It also gets the value before, and what the observable says of the changes
/// since then. Changes without a description are left out. [C] has to be the
/// type of the changes of an [IObservableWithChange]; for others it is `Never`.
IDisposable runOnChange<T, C>(
  IObservable<T> observable,
  void Function(T value, T previousValue, List<C> deltas) callback,
) {
  // Stays empty while the computation of the value throws.
  (T,)? previous;
  return autorunHandleChanges((reader, changeSummary) {
    final value = observable.read(reader);
    final last = previous;
    if (last == null) {
      previous = (value,);
    } else if (changeSummary.didChange) {
      // An autorun can also run again without a change, when a computation sets
      // a value.
      previous = (value,);
      callback(value, last.$1, changeSummary.deltas);
    }
  }, changeTracker: _DeltaTracker<C>(observable));
}

class _Deltas<C> {
  final List<C> deltas = [];
  bool didChange = false;
}

class _DeltaTracker<C>(final IObservable<Object?> _observable)
    implements IChangeTracker<_Deltas<C>> {
  @override
  _Deltas<C> createChangeSummary(_Deltas<C>? previousChangeSummary) =>
      _Deltas();

  @override
  bool handleChange(ChangeContext context, _Deltas<C> changeSummary) {
    if (context.didChange(_observable)) {
      if (context.change case final change?) {
        changeSummary.deltas.add(change as C);
      }
      changeSummary.didChange = true;
    }
    return true;
  }

  @override
  void beforeUpdate(IReader reader, _Deltas<C> changeSummary) {}
}
