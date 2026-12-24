import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'console.dart';
import 'errors.dart';
import 'lifecycle.dart';
import 'observable_internal/base.dart';

/// An event that can be subscribed to.
///
/// Many methods return another event. Where one takes a [DisposableStore], it
/// MUST be given whenever the returned event is accessible to "third parties",
/// e.g. the event is a public property. Otherwise a leaked listener on the
/// returned event causes it to leak a listener on the original event.
class const Event<T>(
  /// Calls the listener with every event until the result is disposed of.
  ///
  /// An [Emitter] calls its listeners at once and in order.
  final IDisposable Function(void Function(T event) listener) listen,
) {
  /// An event that never happens.
  static const Event<Never> none = Event(_listenToNone);

  static IDisposable _listenToNone(void Function(Never event) listener) =>
      Disposable.none;

  /// Given a collection of events, returns a single event which emits whenever
  /// any of the provided events emit.
  factory any(List<Event<T>> events) {
    final copy = [...events];
    return Event(
      (listener) => combinedDisposable([
        for (final event in copy) event.listen(listener),
      ]),
    );
  }

  /// Creates an event that fires with the new value when the observable
  /// changes.
  ///
  /// The listeners share one [Emitter], which is added to [store].
  factory fromObservable(IObservable<T> observable, [DisposableStore? store]) {
    late final Emitter<T> emitter;
    final observer = _ListenerObserver(
      observable,
      () => emitter.fire(observable.get()),
    );
    emitter = Emitter(
      onWillAddFirstListener: observer.attach,
      onDidRemoveLastListener: observer.dispose,
    );
    store?.add(emitter);
    return emitter.event;
  }

  /// Creates an event that fires when the observable changes.
  ///
  /// Each listener is attached to the observable directly.
  static Event<void> fromObservableLight(IObservable<Object?> observable) =>
      Event(
        (listener) =>
            _ListenerObserver(observable, () => listener(null))..attach(),
      );

  /// Returns another event which only fires once.
  Event<T> once() => Event((listener) {
    // we need this, in case the event fires during the listener call
    var didFire = false;
    IDisposable? result;
    final subscription = result = listen((e) {
      if (didFire) {
        return;
      }
      if (result case final result?) {
        result.dispose();
      } else {
        didFire = true;
      }

      listener(e);
    });

    if (didFire) {
      subscription.dispose();
    }

    return subscription;
  });

  /// Wraps an event in another event that fires only when some condition is
  /// met.
  ///
  /// The event will fire for the object if [test] returns true. The new
  /// [Emitter] is added to [disposable].
  Event<T> filter(bool Function(T event) test, [DisposableStore? disposable]) =>
      _snapshot(
        Event(
          (listener) => listen((e) {
            if (test(e)) {
              listener(e);
            }
          }),
        ),
        disposable,
      );

  static Event<T> _snapshot<T>(Event<T> event, DisposableStore? disposable) {
    IDisposable? listener;
    late final Emitter<T> emitter;
    emitter = Emitter(
      onWillAddFirstListener: () => listener = event.listen(emitter.fire),
      onDidRemoveLastListener: () => listener?.dispose(),
    );
    disposable?.add(emitter);

    return emitter.event;
  }

  /// Creates a new event that will debounce events based on [delay] and give
  /// an object made of all events that fired.
  ///
  /// [merge] reduces all events into a single event. When [delay] is null, the
  /// events of a microtask are put together. With [leading] the first event
  /// fires without debouncing.
  ///
  /// With [flushOnListenerRemove] all debounced events fire when a listener is
  /// removed. If this is not specified, some events could go missing. Use this
  /// if it's important that all events are processed, even if the listener gets
  /// disposed before the debounced event fires.
  ///
  /// The new [Emitter] gets [leakWarningThreshold] and is added to
  /// [disposable].
  Event<O> debounce<O>(
    O Function(O? last, T event) merge, {
    Duration? delay = const Duration(milliseconds: 100),
    bool leading = false,
    bool flushOnListenerRemove = false,
    int? leakWarningThreshold,
    DisposableStore? disposable,
  }) {
    var subscription = Disposable.none;
    O? output;
    Timer? timer;
    var isMicrotaskPending = false;
    var numDebouncedCalls = 0;
    void Function()? doFire;

    late final Emitter<O> emitter;
    void fireOutput() {
      final merged = output;
      output = null;
      timer = null;
      isMicrotaskPending = false;
      if (!leading || numDebouncedCalls > 1) {
        // There may be none when the event fired again while the leading one
        // was delivered, or when a removed listener made the events fire before
        // their time was over. Upstream then fires `undefined`.
        if (merged is O) {
          emitter.fire(merged);
        }
      }
      numDebouncedCalls = 0;
    }

    emitter = Emitter(
      leakWarningThreshold: leakWarningThreshold,
      onWillAddFirstListener: () {
        subscription = listen((cur) {
          numDebouncedCalls++;
          final merged = merge(output, cur);
          output = merged;

          if (leading && timer == null) {
            emitter.fire(merged);
            output = null;
          }

          doFire = fireOutput;

          if (delay != null) {
            timer?.cancel();
            timer = Timer(delay, fireOutput);
          } else if (!isMicrotaskPending) {
            isMicrotaskPending = true;
            scheduleMicrotask(fireOutput);
          }
        });
      },
      onWillRemoveListener: () {
        if (flushOnListenerRemove && numDebouncedCalls > 0) {
          doFire?.call();
        }
      },
      onDidRemoveLastListener: () {
        doFire = null;
        subscription.dispose();
      },
    );
    disposable?.add(emitter);

    return emitter.event;
  }

  /// Wraps the event in a [ChainableSynthesis], allowing a more functional
  /// programming style.
  ///
  /// Every listener has steps of its own.
  ///
  /// ```dart
  /// final onEnterPress = onKeyPress.chain(
  ///   (chain) => chain
  ///       .map(StandardKeyboardEvent.new)
  ///       .filter((e) => e.keyCode == .enter),
  /// );
  /// ```
  Event<R> chain<R>(
    ChainableSynthesis<R> Function(ChainableSynthesis<T> chain) synthesize,
  ) => Event((listener) {
    final steps = <_Step>[];
    synthesize(ChainableSynthesis._(steps));
    return listen((value) {
      Object? result = value;
      for (final step in steps) {
        result = step(result);
        if (identical(result, _kHaltChainable)) {
          return;
        }
      }
      listener(result as R);
    });
  });

  /// Adds a listener to an event and calls the listener immediately with
  /// [initial] as the event object.
  IDisposable runAndSubscribe(void Function(T? event) handler, [T? initial]) {
    handler(initial);
    return listen(handler);
  }
}

/// Calls a function when an observable has changed.
///
/// Unlike the result of [toDisposable] it does not count as a leak.
class _ListenerObserver(
  final IObservable<Object?> _observable,
  final void Function() _onDidChange,
) implements IObserver, IDisposable {
  int _counter = 0;
  bool _hasChanged = false;

  void attach() {
    _observable
      ..addObserver(this)
      // Communicate to the observable that we received its current value and
      // would like to be notified about future changes.
      ..reportChanges();
  }

  @override
  void dispose() => _observable.removeObserver(this);

  @override
  void beginUpdate(IObservable<Object?> observable) => _counter++;

  @override
  void endUpdate(IObservable<Object?> observable) {
    _counter--;
    if (_counter == 0) {
      _observable.reportChanges();
      if (_hasChanged) {
        _hasChanged = false;
        _onDidChange();
      }
    }
  }

  @override
  void handlePossibleChange(IObservable<Object?> observable) {}

  @override
  void handleChange(IObservable<Object?> observable, Object? change) =>
      _hasChanged = true;
}

const _kHaltChainable = Object();

typedef _Step = Object? Function(Object? value);

/// The steps of [Event.chain].
class ChainableSynthesis<T>._(final List<_Step> _steps) {
  ChainableSynthesis<O> _add<O>(Object? Function(T value) step) {
    _steps.add((value) => step(value as T));
    return ._(_steps);
  }

  ChainableSynthesis<O> map<O>(O Function(T i) fn) => _add(fn);

  ChainableSynthesis<T> forEach(void Function(T i) fn) => _add((v) {
    fn(v);
    return v;
  });

  ChainableSynthesis<T> filter(bool Function(T e) fn) =>
      _add((v) => fn(v) ? v : _kHaltChainable);

  ChainableSynthesis<R> reduce<R>(
    R Function(R? last, T event) merge, [
    R? initial,
  ]) {
    var last = initial;
    return _add((v) => last = merge(last, v));
  }

  /// Leaves out an event that is equal to the one before.
  ///
  /// Without [equals] two objects are equal if they are identical, and two
  /// numbers or strings if they have the same value.
  ChainableSynthesis<T> latch([
    bool Function(T a, T b) equals = _strictEquals,
  ]) {
    var firstCall = true;
    late T cache;
    return _add((value) {
      final shouldEmit = firstCall || !equals(value, cache);
      firstCall = false;
      cache = value;
      return shouldEmit ? value : _kHaltChainable;
    });
  }

  static bool _strictEquals(Object? a, Object? b) =>
      a is num || a is String ? a == b : identical(a, b);
}

int _globalLeakWarningThreshold = -1;

/// Sets [Emitter.new]'s default of `leakWarningThreshold` until the result is
/// disposed of.
IDisposable setGlobalLeakWarningThreshold(int n) {
  final oldValue = _globalLeakWarningThreshold;
  _globalLeakWarningThreshold = n;
  return _ThresholdRestorer(oldValue);
}

/// Unlike the result of [toDisposable] it does not count as a leak, and works
/// each time.
class _ThresholdRestorer(final int _oldValue) implements IDisposable {
  @override
  void dispose() => _globalLeakWarningThreshold = _oldValue;
}

class _LeakageMonitor(
  final ErrorListener _errorHandler,
  final int threshold, [
  String? name,
]) {
  static int _id = 1;

  final String name = name ?? (_id++).toRadixString(16).padLeft(3, '0');

  /// How many listeners each stack trace has.
  final Map<String, int> _stacks = {};
  double _warnCountdown = 0;

  static final _generatedName = RegExp(r'^[0-9a-f]+$', caseSensitive: false);

  /// Null for a name that looks like a generated one.
  String? get emitterName => _generatedName.hasMatch(name) ? null : name;

  void dispose() => _stacks.clear();

  /// Records a listener, warns when there are too many, and returns the
  /// function that takes the listener back.
  void Function()? check(String stack, int listenerCount) {
    if (threshold <= 0 || listenerCount < threshold) {
      return null;
    }

    _stacks[stack] = (_stacks[stack] ?? 0) + 1;
    _warnCountdown -= 1;

    if (_warnCountdown <= 0) {
      // only warn on first exceed and then every time the limit
      // is exceeded by 50% again
      _warnCountdown = threshold * 0.5;

      final (topStack, topCount) = getMostFrequentStack()!;
      final message =
          '[$name] potential listener LEAK detected, having $listenerCount '
          'listeners already. MOST frequent listener ($topCount):';
      final error = ListenerLeakError(
        .of(topCount, listenerCount),
        message,
        .fromString(topStack),
        listenerCount,
        emitterName,
      );
      consoleWarn(message, error.stackTrace);
      _errorHandler(error, error.stackTrace);
    }

    return () {
      final count = _stacks[stack] ?? 0;
      if (count <= 1) {
        _stacks.remove(stack);
      } else {
        _stacks[stack] = count - 1;
      }
    };
  }

  (String, int)? getMostFrequentStack() {
    (String, int)? top;
    for (final MapEntry(key: stack, value: count) in _stacks.entries) {
      if (top == null || top.$2 < count) {
        top = (stack, count);
      }
    }
    return top;
  }
}

/// Whether one place adds most of the listeners.
enum ListenerLeakKind {
  dominated,
  popular;

  factory of(int topCount, int listenerCount) =>
      topCount / listenerCount > 0.3 ? dominated : popular;
}

/// Error that is logged when going over the configured listener threshold
class ListenerLeakError(
  final ListenerLeakKind kind,

  /// The detailed message including listener count and most frequent stack.
  ///
  /// It is not used as the [message], so that errors can be grouped by the name
  /// of the emitter, if it has one, and by [kind].
  final String details,

  /// Where the most frequent listener was added.
  @override final StackTrace stackTrace,
  final int listenerCount, [
  String? emitterName,
]) extends Error {
  final String message = (emitterName ?? '').isEmpty
      ? 'potential listener LEAK detected, ${kind.name}'
      : '[$emitterName] potential listener LEAK detected, ${kind.name}';

  @override
  String toString() => 'ListenerLeakError: $message\n$details';
}

/// SEVERE error that is logged when having gone way over the configured
/// listener threshold so that the emitter refuses to accept more listeners
class ListenerRefusalError(
  super.kind,
  super.details,
  super.stackTrace,
  super.listenerCount, [
  super.emitterName,
]) extends ListenerLeakError {
  @override
  String toString() => 'ListenerRefusalError: $message\n$details';
}

/// A listener of [_emitter], which removes it when it is disposed of.
class _Listener<T>(
  final Emitter<T> _emitter,
  final void Function(T event) _callback,
  final void Function()? _removeMonitor,
) implements IDisposable {
  /// Takes any [value], because a delivery queue serves emitters of different
  /// types.
  void deliver(Object? value) => _callback(value as T);

  bool _isDisposed = false;

  /// The place in the list of the emitter, once it has one. Upstream searches
  /// for it.
  int _index = 0;

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    markAsDisposed(this);
    _removeMonitor?.call();
    _emitter._removeListener(this);
  }
}

const _kCompactionThreshold = 2;

/// The Emitter can be used to expose an Event to the public
/// to fire it from the insides.
///
/// ```dart
/// class Document {
///   final _onDidChange = Emitter<String>();
///
///   Event<String> get onDidChange => _onDidChange.event;
///
///   void _doIt() {
///     //...
///     _onDidChange.fire(value);
///   }
/// }
/// ```
///
/// An event without a value is an `Event<void>`, fired with `fire(null)`.
class Emitter<T>({
  /// Called *before* the very first listener is added
  final void Function()? _onWillAddFirstListener,

  /// Called *after* the very first listener is added
  final void Function()? _onDidAddFirstListener,

  /// Called after a listener is added
  final void Function()? _onDidAddListener,

  /// Called *after* remove the very last listener
  final void Function()? _onDidRemoveLastListener,

  /// Called *before* a listener is removed
  final void Function()? _onWillRemoveListener,

  /// Called when a listener throws an error.
  final ErrorListener _onListenerError = onUnexpectedError,

  /// Number of listeners that are allowed before assuming a leak. Default to
  /// the value of [setGlobalLeakWarningThreshold].
  int? leakWarningThreshold,

  /// Human-readable name for the emitter, included in leak warning error
  /// messages to help identify which emitter is leaking.
  final String? _leakWarningName,

  /// Pass in a delivery queue, which is useful for ensuring
  /// in order event delivery across multiple emitters.
  EventDeliveryQueue? deliveryQueue,
}) implements IDisposable {
  final int? _leakWarningThreshold =
      _globalLeakWarningThreshold > 0 || (leakWarningThreshold ?? 0) != 0
      ? leakWarningThreshold ?? _globalLeakWarningThreshold
      : null;
  _LeakageMonitor? _leakageMon;
  bool _disposed = false;

  /// A listener, or list of listeners. A single listener is the most common
  /// for event emitters (#185789), so we optimize that special case to avoid
  /// wrapping it in an array (just like Node.js itself.) At most one of
  /// [_listener] and [_listeners] is set.
  ///
  /// A list of listeners never 'downgrades' back to a plain function if
  /// listeners are removed, for two reasons:
  ///
  ///  1. That's complicated (especially with the deliveryQueue)
  ///  2. A listener with >1 listener is likely to have >1 listener again at
  ///     some point, and swapping between arrays and functions may[citation
  ///     needed] introduce unnecessary work and garbage.
  _Listener<T>? _listener;

  /// The array listeners can be 'sparse', to avoid reallocating the array
  /// whenever any listener is added or removed. If more than
  /// `1 / _kCompactionThreshold` of the array is empty, only then is it
  /// resized.
  List<_Listener<T>?>? _listeners;

  /// Always to be defined if [_listeners] is. It's no longer a true
  /// queue, but holds the dispatching 'state'. If [fire] is called on an
  /// emitter, any work left in it is finished first.
  EventDeliveryQueue? _deliveryQueue = deliveryQueue;

  @protected
  int size = 0;

  _LeakageMonitor _getLeakageMonitor(int threshold) => _leakageMon ??=
      _LeakageMonitor(_onListenerError, threshold, _leakWarningName);

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;

    // It is bad to have listeners at the time of disposing an emitter, it is
    // worst to have listeners keep the emitter alive via the reference that's
    // embedded in their disposables. Therefore we unset all remaining
    // listeners.
    if (_deliveryQueue case final queue? when identical(queue._current, this)) {
      queue._reset();
    }
    if (_listener != null || _listeners != null) {
      _listener = null;
      _listeners = null;
      size = 0;
    }
    _onDidRemoveLastListener?.call();
    _leakageMon?.dispose();
  }

  /// For the public to allow to subscribe
  /// to events from this Emitter
  late final Event<T> event = Event(_listen);

  IDisposable _listen(void Function(T event) callback) {
    final threshold = _leakWarningThreshold;
    if (threshold != null && size > threshold * threshold) {
      final leakageMon = _getLeakageMonitor(threshold);
      final message =
          '[${leakageMon.name}] REFUSES to accept new listeners because it '
          'exceeded its threshold by far ($size vs $threshold)';
      final (stack, count) =
          leakageMon.getMostFrequentStack() ?? ('UNKNOWN stack', -1);
      final error = ListenerRefusalError(
        .of(count, size),
        '$message. HINT: Stack shows most frequent listener ($count-times)',
        .fromString(stack),
        size,
        _leakWarningName,
      );
      consoleWarn(message, error.stackTrace);
      _onListenerError(error, error.stackTrace);

      return Disposable.none;
    }

    if (_disposed) {
      // todo: should we warn if a listener is added to a disposed emitter? This
      // happens often
      return Disposable.none;
    }

    void Function()? removeMonitor;
    if (threshold != null && size >= (threshold * 0.2).ceil()) {
      final leakageMon = _getLeakageMonitor(threshold);
      if (size + 1 >= threshold) {
        // check and record this emitter for potential leakage
        removeMonitor = leakageMon.check('${StackTrace.current}', size + 1);
      }
    }

    final contained = _Listener(this, callback, removeMonitor);
    if (_listeners case final listeners?) {
      contained._index = listeners.length;
      listeners.add(contained);
    } else if (_listener case final listener?) {
      _deliveryQueue ??= EventDeliveryQueue();
      contained._index = 1;
      _listeners = [listener, contained];
      _listener = null;
    } else {
      _onWillAddFirstListener?.call();
      // As in upstream, this forgets the listeners that the callback added.
      _listeners = null;
      _listener = contained;
      _onDidAddFirstListener?.call();
    }
    _onDidAddListener?.call();

    size++;

    return trackDisposable(contained);
  }

  void _removeListener(_Listener<T> listener) {
    _onWillRemoveListener?.call();

    if (_listener == null && _listeners == null) {
      return; // expected if a listener gets disposed
    }

    if (size == 1) {
      _listener = null;
      _listeners = null;
      _onDidRemoveLastListener?.call();
      size = 0;
      return;
    }

    // size > 1 which requires that listeners be a list:
    final listeners = _listeners!;

    final index = listener._index;
    if (index >= listeners.length || !identical(listeners[index], listener)) {
      throw StateError('Attempted to dispose unknown listener');
    }

    size--;
    listeners[index] = null;

    final queue = _deliveryQueue!;
    final adjustDeliveryQueue = identical(queue._current, this);
    if (size * _kCompactionThreshold <= listeners.length) {
      var n = 0;
      for (var i = 0; i < listeners.length; i++) {
        if (listeners[i] case final listener?) {
          listener._index = n;
          listeners[n++] = listener;
        } else if (adjustDeliveryQueue && n < queue._end) {
          queue._end--;
          if (n < queue._i) {
            queue._i--;
          }
        }
      }
      listeners.length = n;
    }
  }

  /// Delivers items in the queue. Assumes the queue is ready to go.
  void _deliverQueue(EventDeliveryQueue queue) =>
      queue._current!._deliverOwn(queue, _onListenerError);

  /// Delivers the items of a queue whose current emitter this is.
  void _deliverOwn(EventDeliveryQueue queue, ErrorListener onError) {
    // The listeners may have changed during a delivery that this one finishes.
    // There can be a single one, which was added after it began and gets
    // nothing, or none at all, which is an error as in upstream.
    final listeners = _listener == null ? _listeners : <_Listener<T>?>[];
    while (queue._i < queue._end) {
      // important: _i is incremented before calling the listener because it
      // might reenter this method
      final index = queue._i++;
      // An error from [_onListenerError] can leave a queue whose end is that of
      // another emitter.
      if (index < listeners!.length) {
        if (listeners[index] case final listener?) {
          try {
            listener.deliver(queue._value);
          } catch (e, stackTrace) {
            onError(e, stackTrace);
          }
        }
      }
    }
    queue._reset();
  }

  /// To be kept private to fire an event to
  /// subscribers
  void fire(T event) {
    if (_deliveryQueue case final queue? when queue._current != null) {
      _deliverQueue(queue);
    }

    if (_listener case final listener?) {
      try {
        listener.deliver(event);
      } catch (e, stackTrace) {
        _onListenerError(e, stackTrace);
      }
    } else if (_listeners case final listeners?) {
      final queue = _deliveryQueue!;
      queue._enqueue(this, event, listeners.length);
      _deliverQueue(queue);
    }
  }

  bool get hasListeners => size > 0;

  @visibleForTesting
  bool get hasLeakageMonitor => _leakageMon != null;
}

/// The state of a delivery, which several emitters can share.
class EventDeliveryQueue {
  /// Index in current's listener list.
  int _i = -1;

  /// The last index in the listener's list to deliver.
  int _end = 0;

  /// Emitter currently being dispatched on. It always has a list of listeners.
  Emitter<Object?>? _current;

  /// Currently emitting value. Defined whenever [_current] is.
  Object? _value;

  void _enqueue(Emitter<Object?> emitter, Object? value, int end) {
    _i = 0;
    _end = end;
    _current = emitter;
    _value = value;
  }

  void _reset() {
    // force any current emission loop to stop, mainly for during dispose
    _i = _end;
    _current = null;
    _value = null;
  }
}

/// Keeps its events back while it is paused.
class PauseableEmitter<T>({
  super.onWillAddFirstListener,
  super.onDidAddFirstListener,
  super.onDidAddListener,
  super.onDidRemoveLastListener,
  super.onWillRemoveListener,
  super.onListenerError,
  super.leakWarningThreshold,
  super.leakWarningName,
  super.deliveryQueue,

  /// Creates a single composite event of those that were kept back. Without it
  /// each of them is fired.
  final T Function(List<T> events)? _merge,
}) extends Emitter<T> {
  int _isPaused = 0;
  final Queue<T> _eventQueue = Queue();

  bool get isPaused => _isPaused != 0;

  void pause() => _isPaused++;

  void resume() {
    if (_isPaused != 0 && --_isPaused == 0) {
      if (_merge case final merge?) {
        // use the merge function to create a single composite
        // event. make a copy in case firing pauses this emitter
        if (_eventQueue.isNotEmpty) {
          final events = _eventQueue.toList();
          _eventQueue.clear();
          super.fire(merge(events));
        }
      } else {
        // no merging, fire each event individually and test
        // that this emitter isn't paused halfway through
        while (!isPaused && _eventQueue.isNotEmpty) {
          super.fire(_eventQueue.removeFirst());
        }
      }
    }
  }

  @override
  void fire(T event) {
    // Not [hasListeners], because a callback that adds listeners can make the
    // size negative.
    if (size != 0) {
      if (isPaused) {
        _eventQueue.add(event);
      } else {
        super.fire(event);
      }
    }
  }
}

abstract interface class IValueWithChangeEvent<T> {
  Event<void> get onDidChange;

  T get value;
}
