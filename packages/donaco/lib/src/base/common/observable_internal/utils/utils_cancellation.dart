import 'dart:async';

import '../../cancellation.dart';
import '../../errors.dart';
import '../../lifecycle.dart';
import '../base.dart';
import '../reactions/autorun.dart';

/// Completes when the observable's state matches the [predicate].
///
/// Completes with an error if [isError] gives one for the state, or with the
/// state itself if [isError] returns true. Ends with a [CancellationError] when
/// [cancellationToken] is canceled.
Future<T> waitForState<T>(
  IObservable<T> observable,
  bool Function(T state) predicate, {
  Object? Function(T state)? isError,
  CancellationToken? cancellationToken,
}) {
  final completer = Completer<T>();
  IDisposable? run;
  IDisposable? cancellationListener;

  void stop() {
    // Not set yet in the first run
    run?.dispose();
    // A long-lived token would otherwise keep this listener, and the observable
    // it captures, until it is cancelled.
    cancellationListener?.dispose();
  }

  void cancel() {
    stop();
    if (!completer.isCompleted) {
      completer.completeError(const CancellationError());
    }
  }

  run = autorun((reader) {
    final state = observable.read(reader);
    final isFinished = predicate(state);
    final error = isError?.call(state) ?? false;
    // One of the two functions can have canceled the token.
    if (completer.isCompleted || !isFinished && error == false) {
      return;
    }
    stop();
    if (error == false) {
      completer.complete(state);
    } else {
      completer.completeError(
        error == true ? state ?? StateError('The state is an error') : error,
      );
    }
  }, debugName: 'waitForState');

  if (completer.isCompleted) {
    run.dispose();
  } else if (cancellationToken?.isCancellationRequested ?? false) {
    cancel();
  } else {
    cancellationListener = cancellationToken?.onCancellationRequested.listen(
      (_) => cancel(),
    );
  }
  return completer.future;
}
