import '../../assert.dart';
import '../../equals.dart';
import '../../errors.dart';
import '../../lifecycle.dart';
import '../../live_map.dart';
import '../base.dart';
import '../change_tracker.dart';
import 'base_observable.dart';

abstract interface class IDerivedReader<C> implements IReader {
  /// Call this to report a change delta or to force report a change, even if the
  /// new value is the same as the old value.
  void reportChange(C change);
}

enum DerivedState {
  /// Initial state, no previous value, recomputation needed
  initial,

  /// A dependency could have changed.
  /// We need to explicitly ask them if at least one dependency changed.
  dependenciesMightHaveChanged,

  /// A dependency changed and we need to recompute.
  /// After recomputation, we need to check the previous value to see if we
  /// changed as well.
  stale,

  /// No change reported, our cached value is up to date.
  upToDate,
}

/// A value that is computed from other observables.
///
/// It has either [_computeFn] or [_trackingComputeFn]. A closure that turns one
/// into the other would lie on the stack for each derived of a chain.
class Derived<T, S, C>(
  final T Function(IReader reader)? _computeFn,
  final EqualityComparer<T> _equals, {
  final T Function(IDerivedReader<C> reader, S changeSummary)?
  _trackingComputeFn,
  final IChangeTracker<S>? _changeTracker,
  final void Function()? _handleLastObserverRemoved,
  String? debugName,
}) extends BaseObservable<T>
    implements IObservableWithChange<T, C>, IDerivedReader<C>, IObserver {
  this {
    assert((_computeFn == null) != (_trackingComputeFn == null));
    _changeSummary = _changeTracker?.createChangeSummary(null);
  }

  @override
  final String debugName = debugName ?? '(anonymous)';

  DerivedState _state = .initial;
  T? _value;

  /// Whether there was a value since somebody observes this one.
  bool _hasValue = false;

  /// Why there is no value.
  (Object error, StackTrace stackTrace)? _error;

  int _updateCount = 0;
  LiveSet<IObservable<Object?>> _dependencies = LiveSet();
  LiveSet<IObservable<Object?>> _dependenciesToBeRemoved = LiveSet();
  S? _changeSummary;
  bool _isUpdating = false;
  bool _didReportChange = false;
  bool _isInBeforeUpdate = false;
  bool _isReaderValid = false;
  DisposableStore? _store;
  DisposableStore? _delayedStore;
  Set<IObserver>? _removedObserverToCallEndUpdateOn;

  @override
  void onLastObserverRemoved() {
    // We are not tracking changes anymore, thus we have to assume that our cache
    // is invalid.
    _state = .initial;
    _value = null;
    _hasValue = false;
    _error = null;
    for (final dependency in _dependencies) {
      dependency.removeObserver(this);
    }
    _dependencies.clear();

    _store?.dispose();
    _store = null;
    _delayedStore?.dispose();
    _delayedStore = null;

    _handleLastObserverRemoved?.call();
  }

  /// Returns the value, and throws if there is none because [_computeFn] threw.
  ///
  /// While this is observed the error is also reported, and [_computeFn] is not
  /// called again until a dependency changes. If there was a value before, that
  /// one stays.
  @override
  T get() {
    if (observers.isEmpty) {
      return _computeWithoutObservers();
    }
    _update();
    if (_hasValue) {
      return _value as T;
    }
    // Upstream returns undefined.
    if (null is T) {
      return null as T;
    }
    if (_error case (final error, final stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    // The first computation reads itself. Upstream gives undefined here, too.
    throw BugIndicatingError('Cyclic deriveds are not supported yet!');
  }

  /// Unlike [get] this does not throw while this is observed.
  @override
  void reportChanges() {
    if (observers.isEmpty) {
      _computeWithoutObservers();
    } else {
      _update();
    }
  }

  T _computeWithoutObservers() {
    // Without observers, we don't know when to clean up stuff.
    // Thus, we don't cache anything to prevent memory leaks.
    try {
      _isReaderValid = true;
      S? changeSummary;
      if (_changeTracker case final changeTracker?) {
        final summary = changeTracker.createChangeSummary(null);
        changeSummary = summary;
        changeTracker.beforeUpdate(this, summary);
      }
      return switch (_computeFn) {
        final computeFn? => computeFn(this),
        null => _trackingComputeFn!(this, changeSummary as S),
      };
    } finally {
      _isReaderValid = false;
      // Clear new dependencies, unless the computation brought an observer, who
      // needs them. Upstream clears them then, too, and keeps them after an error.
      if (observers.isEmpty) {
        onLastObserverRemoved();
      }
    }
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  void _update() {
    do {
      // We might not get a notification for a dependency that changed while it is
      // updating, thus we also have to ask all our dependencies if they changed in
      // this case.
      if (_state == .dependenciesMightHaveChanged) {
        for (final dependency in _dependencies) {
          // might call [handleChange] indirectly, which could make us stale
          dependency.reportChanges();

          if (_state == .stale) {
            // The other dependencies will refresh on demand, so early break
            break;
          }
        }
      }

      // We called report changes of all dependencies.
      // If we are still not stale, we can assume to be up to date again.
      if (_state == .dependenciesMightHaveChanged) {
        _state = .upToDate;
      }

      if (_state != .upToDate) {
        _recompute();
      }
      // In case recomputation changed one of our dependencies, we need to
      // recompute again.
    } while (_state != .upToDate);
  }

  /// Calls [_computeFn].
  ///
  /// The deriveds that it reads are computed within this call. So what is to do
  /// before and after it is in other methods, and little stays on the stack:
  /// that decides how long a chain of deriveds can be.
  void _recompute() {
    final computation = _startComputation();
    if (computation == null) {
      return;
    }
    final T value;
    try {
      // might call [handleChange] indirectly, which could invalidate us
      value = switch (_computeFn) {
        final computeFn? => computeFn(this),
        null => _trackingComputeFn!(this, computation.changeSummary),
      };
    } catch (error, stackTrace) {
      _handleFailure(error, stackTrace, computation.delayedStore);
      return;
    }
    _handleValue(value, computation);
  }

  /// Returns null after an error.
  _Computation<T, S>? _startComputation() {
    _didReportChange = false;

    final emptySet = _dependenciesToBeRemoved;
    _dependenciesToBeRemoved = _dependencies;
    _dependencies = emptySet;

    final changeSummary = _changeSummary as S;
    _isReaderValid = true;
    if (_changeTracker case final changeTracker?) {
      try {
        _updateChangeSummary(changeTracker, changeSummary);
      } catch (error, stackTrace) {
        _handleError(error, stackTrace);
        return null;
      }
    }

    final computation = _Computation<T, S>(
      changeSummary,
      wasComputed: _state != .initial,
      hadValue: _hasValue,
      oldValue: _value,
      delayedStore: _delayedStore,
    );
    _state = .upToDate;
    _delayedStore = null;
    if (_store case final store?) {
      try {
        store.dispose();
      } catch (error, stackTrace) {
        _handleFailure(error, stackTrace, computation.delayedStore);
        return null;
      }
      _store = null;
    }
    return computation;
  }

  void _updateChangeSummary(IChangeTracker<S> changeTracker, S changeSummary) {
    // Another computation that runs meanwhile resets [_isInBeforeUpdate]. It
    // then decides whether there is one more.
    late final bool isAlone;
    try {
      _isInBeforeUpdate = true;
      try {
        changeTracker.beforeUpdate(this, changeSummary);
      } finally {
        isAlone = _isInBeforeUpdate;
        _isInBeforeUpdate = false;
      }
      _changeSummary = changeTracker.createChangeSummary(changeSummary);
    } catch (_) {
      // Otherwise upstream tries it again without end.
      if (isAlone) {
        // This asks the dependencies once more, because one that was not read
        // may have changed without having said so. A change of an old one is a
        // reason to try again, too.
        _state = .dependenciesMightHaveChanged;
        _isReaderValid = false;
        _dependenciesToBeRemoved
          ..forEach(_dependencies.add)
          ..clear();
      }
      rethrow;
    }
  }

  void _handleValue(T value, _Computation<T, S> computation) {
    _value = value;
    _hasValue = true;
    _error = null;
    final bool didChange;
    try {
      _endComputation(computation.delayedStore);
      didChange =
          _didReportChange ||
          switch (computation.oldValue) {
            _ when !computation.wasComputed => false,
            // Upstream compares with undefined after an error.
            final T oldValue when computation.hadValue || null is T => !_equals(
              oldValue,
              value,
            ),
            _ => true,
          };
    } catch (error, stackTrace) {
      _handleError(error, stackTrace);
      return;
    }

    if (!_didReportChange && didChange) {
      for (final observer in observers) {
        observer.handleChange(this, null);
      }
    } else {
      _didReportChange = false;
    }
  }

  void _handleFailure(
    Object error,
    StackTrace stackTrace,
    DisposableStore? delayedStore,
  ) {
    try {
      _endComputation(delayedStore);
    } catch (error, stackTrace) {
      _handleError(error, stackTrace);
      return;
    }
    _handleError(error, stackTrace);
  }

  void _endComputation(DisposableStore? delayedStore) {
    _isReaderValid = false;
    // We don't want our observed observables to think that they are (not even
    // temporarily) not being observed.
    // Thus, we only unsubscribe from observables that are definitely not read
    // anymore.
    if (_dependenciesToBeRemoved.isNotEmpty) {
      for (final observable in _dependenciesToBeRemoved) {
        observable.removeObserver(this);
      }
      _dependenciesToBeRemoved.clear();
    }

    delayedStore?.dispose();
  }

  void _handleError(Object error, StackTrace stackTrace) {
    if (!_hasValue) {
      _error = (error, stackTrace);
    }
    onBugIndicatingError(error, stackTrace);
    _didReportChange = false;
  }

  @override
  String toString() => 'LazyDerived<$debugName>';

  // IObserver Implementation

  @override
  void beginUpdate(IObservable<Object?> observable) {
    if (_isUpdating) {
      throw BugIndicatingError('Cyclic deriveds are not supported yet!');
    }

    _updateCount++;
    _isUpdating = true;
    try {
      final propagateBeginUpdate = _updateCount == 1;
      if (_state == .upToDate) {
        _state = .dependenciesMightHaveChanged;
        // If we propagate begin update, that will already signal a possible
        // change.
        if (!propagateBeginUpdate) {
          for (final observer in observers) {
            observer.handlePossibleChange(this);
          }
        }
      }
      if (propagateBeginUpdate) {
        for (final observer in observers) {
          // This signals a possible change
          observer.beginUpdate(this);
        }
      }
    } finally {
      _isUpdating = false;
    }
  }

  @override
  void endUpdate(IObservable<Object?> observable) {
    _updateCount--;
    if (_updateCount == 0) {
      if (observers.only case final observer?) {
        observer.endUpdate(this);
      } else {
        // End update could change the observer list.
        for (final observer in [...observers]) {
          observer.endUpdate(this);
        }
      }
      if (_removedObserverToCallEndUpdateOn case final removed?) {
        _removedObserverToCallEndUpdateOn = null;
        for (final observer in removed) {
          observer.endUpdate(this);
        }
      }
    }
    assertFn(() => _updateCount >= 0);
  }

  @override
  void handlePossibleChange(IObservable<Object?> observable) {
    // In all other states, observers already know that we might have changed.
    if (_state == .upToDate && _isDependency(observable)) {
      _state = .dependenciesMightHaveChanged;
      for (final observer in observers) {
        observer.handlePossibleChange(this);
      }
    }
  }

  @override
  void handleChange(IObservable<Object?> observable, Object? change) {
    if (_isDependency(observable) || _isInBeforeUpdate) {
      var shouldReact = false;
      try {
        shouldReact =
            _changeTracker?.handleChange(
              ChangeContext(observable, change),
              _changeSummary as S,
            ) ??
            true;
      } catch (error, stackTrace) {
        onBugIndicatingError(error, stackTrace);
      }

      final wasUpToDate = _state == .upToDate;
      if (shouldReact &&
          (_state == .dependenciesMightHaveChanged || wasUpToDate)) {
        _state = .stale;
        if (wasUpToDate) {
          for (final observer in observers) {
            observer.handlePossibleChange(this);
          }
        }
      }
    }
  }

  bool _isDependency(IObservable<Object?> observable) =>
      // In this order a search mostly finds it at once, see [LiveSet].
      !_dependenciesToBeRemoved.contains(observable) &&
      _dependencies.contains(observable);

  // IReader Implementation

  void _ensureReaderValid() {
    if (!_isReaderValid) {
      throw BugIndicatingError(
        'The reader object cannot be used outside its compute function!',
      );
    }
  }

  @override
  R readObservable<R>(IObservable<R> observable) {
    _ensureReaderValid();

    // Subscribe before getting the value to enable caching
    observable.addObserver(this);
    final R value;
    try {
      // This might call [handleChange] indirectly, which could invalidate us
      value = observable.get();
    } catch (_) {
      // So that this is computed again when the error is over
      _addDependency(observable);
      rethrow;
    }
    // Which is why we only add the observable to the dependencies now
    _addDependency(observable);
    return value;
  }

  @pragma('vm:never-inline')
  void _addDependency(IObservable<Object?> observable) {
    // An observable is never in both sets.
    if (_dependenciesToBeRemoved.remove(observable)) {
      _dependencies.addAbsent(observable);
    } else {
      _dependencies.add(observable);
    }
  }

  @override
  void reportChange(C change) {
    _ensureReaderValid();

    _didReportChange = true;
    for (final observer in observers) {
      observer.handleChange(this, change);
    }
  }

  @override
  DisposableStore get store {
    _ensureReaderValid();
    return _store ??= DisposableStore();
  }

  @override
  DisposableStore get delayedStore {
    _ensureReaderValid();
    return _delayedStore ??= DisposableStore();
  }

  @override
  void addObserver(IObserver observer) {
    final shouldCallBeginUpdate =
        _updateCount > 0 && !observers.contains(observer);
    super.addObserver(observer);

    if (shouldCallBeginUpdate &&
        !(_removedObserverToCallEndUpdateOn?.remove(observer) ?? false)) {
      observer.beginUpdate(this);
    }
  }

  @override
  void removeObserver(IObserver observer) {
    if (_updateCount > 0 && observers.contains(observer)) {
      (_removedObserverToCallEndUpdateOn ??= .identity()).add(observer);
    }
    super.removeObserver(observer);
  }
}

/// What [Derived._recompute] needs again after the call of its function.
class _Computation<T, S>(
  final S changeSummary, {
  required final bool wasComputed,
  required final bool hadValue,
  required final T? oldValue,
  required final DisposableStore? delayedStore,
});
