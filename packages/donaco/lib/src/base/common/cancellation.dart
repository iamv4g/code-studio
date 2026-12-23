import 'dart:async';

import 'errors.dart';
import 'event.dart';
import 'lifecycle.dart';

/// Tells an operation when nobody needs its result anymore.
class const CancellationToken._(
  /// A flag signalling is cancellation has been requested.
  final bool isCancellationRequested,

  /// An event which fires when cancellation is requested. This event
  /// only ever fires `once` as cancellation can only happen once. Listeners
  /// that are registered after cancellation will be called (next event loop
  /// run), but also only once.
  final Event<void> onCancellationRequested,
) {
  static const none = CancellationToken._(false, Event.none);

  static const cancelled = CancellationToken._(true, _kShortcutEvent);

  /// Cancels when any input is cancelled; the lifetime owns the forwarding
  /// subscriptions. A single distinct active input is returned directly and
  /// still reflects cancellation after lifetime disposal.
  factory any(List<CancellationToken> tokens, DisposableStore lifetime) {
    if (tokens.any((token) => token.isCancellationRequested)) {
      return cancelled;
    }
    final active = Set<CancellationToken>.identity()
      ..addAll(tokens)
      ..remove(none);
    if (active.length < 2) {
      return active.firstOrNull ?? none;
    }
    final source = CancellationTokenSource();
    lifetime.add(
      toDisposable(() {
        // Cancellation owns emitter disposal until every listener has been
        // notified.
        if (!source.token.isCancellationRequested) {
          source.dispose();
        }
      }),
    );
    final listeners = lifetime.add(DisposableStore());
    for (final token in active) {
      listeners.add(
        token.onCancellationRequested.listen((_) {
          listeners.dispose();
          source.cancel();
        }),
      );
    }
    return source.token;
  }

  void throwIfCanceled() {
    if (isCancellationRequested) {
      throw const CancellationError();
    }
  }
}

const _kShortcutEvent = Event<void>(_callSoon);

IDisposable _callSoon(void Function(void event) callback) {
  return _TimerDisposable(Timer(Duration.zero, () => callback(null)));
}

/// Unlike the result of [toDisposable] it does not count as a leak: the timer
/// ends by itself.
class _TimerDisposable(final Timer _handle) implements IDisposable {
  @override
  void dispose() => _handle.cancel();
}

class _MutableToken implements CancellationToken {
  bool _isCancelled = false;
  Emitter<void>? _emitter;

  void cancel() {
    if (!_isCancelled) {
      _isCancelled = true;
      if (_emitter case final emitter?) {
        emitter.fire(null);
        dispose();
      }
    }
  }

  @override
  bool get isCancellationRequested => _isCancelled;

  @override
  Event<void> get onCancellationRequested =>
      _isCancelled ? _kShortcutEvent : (_emitter ??= Emitter()).event;

  @override
  void throwIfCanceled() {
    if (_isCancelled) {
      throw const CancellationError();
    }
  }

  void dispose() {
    _emitter?.dispose();
    _emitter = null;
  }
}

/// Creates a [token] and cancels it, also together with a parent.
class CancellationTokenSource([CancellationToken? parent])
    implements IDisposable {
  this {
    _parentListener = parent?.onCancellationRequested.listen((_) => cancel());
  }

  CancellationToken? _token;
  IDisposable? _parentListener;

  // be lazy and create the token only when
  // actually needed
  CancellationToken get token => _token ??= _MutableToken();

  void cancel() {
    switch (_token) {
      case null:
        // save an object by returning the default
        // cancelled token when cancellation happens
        // before someone asks for the token
        _token = CancellationToken.cancelled;
      case final _MutableToken token:
        // actually cancel
        token.cancel();
      case _:
        break;
    }
  }

  @override
  void dispose({bool cancel = false}) {
    if (cancel) {
      this.cancel();
    }
    _parentListener?.dispose();
    switch (_token) {
      case null:
        // ensure to initialize with an empty token if we had none
        _token = CancellationToken.none;
      case final _MutableToken token:
        // actually dispose
        token.dispose();
      case _:
        break;
    }
  }
}

/// Returns a token that is cancelled when [store] is disposed of.
CancellationToken cancelOnDispose(DisposableStore store) {
  final source = CancellationTokenSource();
  store.add(_Canceller(source));
  return source.token;
}

/// Unlike the result of [toDisposable] it does not count as a leak.
class _Canceller(final CancellationTokenSource _source) implements IDisposable {
  @override
  void dispose() => _source.cancel();
}
