import 'base.dart';

/// Starts a transaction in which many observables can be changed at once.
///
/// Reactions run on demand or when the transaction ends.
void transaction(void Function(ITransaction tx) fn) {
  final tx = TransactionImpl();
  try {
    fn(tx);
  } finally {
    tx.finish();
  }
}

class TransactionImpl implements ITransaction {
  List<({IObserver observer, IObservable<Object?> observable})>?
  _updatingObservers = [];

  @override
  void updateObserver(IObserver observer, IObservable<Object?> observable) {
    final updatingObservers = _updatingObservers;
    if (updatingObservers == null) {
      // This happens when a transaction is used in a callback or async function.
      // If an async transaction is used, make sure the promise awaits all users
      // of the transaction (e.g. no race).
      handleBugIndicatingErrorRecovery('Transaction already finished!');
      // Error recovery
      transaction((tx) => tx.updateObserver(observer, observable));
      return;
    }

    // When this gets called while finish is active, they will still get
    // considered
    updatingObservers.add((observer: observer, observable: observable));
    observer.beginUpdate(observable);
  }

  void finish() {
    final updatingObservers = _updatingObservers;
    if (updatingObservers == null) {
      handleBugIndicatingErrorRecovery(
        'transaction.finish() has already been called!',
      );
      return;
    }

    // By index, because more can be added.
    for (var i = 0; i < updatingObservers.length; i++) {
      final (:observer, :observable) = updatingObservers[i];
      observer.endUpdate(observable);
    }
    // Prevent anyone from updating observers from now on.
    _updatingObservers = null;
  }
}
