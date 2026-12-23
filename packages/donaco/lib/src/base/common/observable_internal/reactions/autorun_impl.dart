import '../../assert.dart';
import '../../errors.dart';
import '../../lifecycle.dart';
import '../../live_map.dart';
import '../base.dart';
import '../change_tracker.dart';

enum AutorunState {
  /// A dependency could have changed.
  /// We need to explicitly ask them if at least one dependency changed.
  dependenciesMightHaveChanged,

  /// A dependency changed and we need to recompute.
  stale,
  upToDate,
}

/// Runs a function again whenever something changes that it has read.
class AutorunObserver<S>(
  final void Function(IReader reader, S changeSummary) _runFn, {
  final IChangeTracker<S>? _changeTracker,
  String? debugName,
}) implements IObserver, IReader, IDisposable {
  this {
    _changeSummary = _changeTracker?.createChangeSummary(null);
    _run();
    trackDisposable(this);
  }

  final String debugName = debugName ?? '(anonymous)';

  AutorunState _state = .stale;
  int _updateCount = 0;
  bool _disposed = false;
  LiveSet<IObservable<Object?>> _dependencies = LiveSet();
  LiveSet<IObservable<Object?>> _dependenciesToBeRemoved = LiveSet();
  S? _changeSummary;
  bool _isRunning = false;
  int _iteration = 0;
  DisposableStore? _store;
  DisposableStore? _delayedStore;

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final observable in _dependencies) {
      observable.removeObserver(this); // Warning: external call!
    }
    _dependencies.clear();

    _store?.dispose();
    _delayedStore?.dispose();

    markAsDisposed(this);
  }

  void _run() {
    final emptySet = _dependenciesToBeRemoved;
    _dependenciesToBeRemoved = _dependencies;
    _dependencies = emptySet;

    _state = .upToDate;

    try {
      if (!_disposed) {
        final changeSummary = _changeSummary as S;
        final delayedStore = _delayedStore;
        _delayedStore = null;
        try {
          _isRunning = true;
          if (_changeTracker case final changeTracker?) {
            changeTracker.beforeUpdate(this, changeSummary);
            // Warning: external call!
            _changeSummary = changeTracker.createChangeSummary(changeSummary);
          }
          _store?.dispose();
          _store = null;

          _runFn(this, changeSummary); // Warning: external call!
        } catch (error, stackTrace) {
          onBugIndicatingError(error, stackTrace);
        } finally {
          _isRunning = false;
          delayedStore?.dispose();
        }
      }
    } finally {
      // We don't want our observed observables to think that they are (not even
      // temporarily) not being observed.
      // Thus, we only unsubscribe from observables that are definitely not read
      // anymore.
      for (final observable in _dependenciesToBeRemoved) {
        observable.removeObserver(this); // Warning: external call!
      }
      _dependenciesToBeRemoved.clear();
    }
  }

  @override
  String toString() => 'Autorun<$debugName>';

  // IObserver implementation
  @override
  void beginUpdate(IObservable<Object?> observable) {
    if (_state == .upToDate) {
      _checkIterations();
      _state = .dependenciesMightHaveChanged;
    }
    _updateCount++;
  }

  @override
  void endUpdate(IObservable<Object?> observable) {
    try {
      if (_updateCount == 1) {
        _iteration = 1;
        do {
          if (_checkIterations()) {
            return;
          }
          if (_state == .dependenciesMightHaveChanged) {
            _state = .upToDate;
            for (final dependency in _dependencies) {
              dependency.reportChanges(); // Warning: external call!
              if (_state == .stale) {
                // The other dependencies will refresh on demand
                break;
              }
            }
          }

          _iteration++;
          if (_state != .upToDate) {
            _run(); // Warning: indirect external call!
          }
        } while (_state != .upToDate);
      }
    } finally {
      _updateCount--;
    }

    assertFn(() => _updateCount >= 0);
  }

  @override
  void handlePossibleChange(IObservable<Object?> observable) {
    if (_state == .upToDate && _isDependency(observable)) {
      _checkIterations();
      _state = .dependenciesMightHaveChanged;
    }
  }

  @override
  void handleChange(IObservable<Object?> observable, Object? change) {
    if (_isDependency(observable)) {
      try {
        // Warning: external call!
        final shouldReact =
            _changeTracker?.handleChange(
              ChangeContext(observable, change),
              _changeSummary as S,
            ) ??
            true;
        if (shouldReact) {
          _checkIterations();
          _state = .stale;
        }
      } catch (error, stackTrace) {
        onBugIndicatingError(error, stackTrace);
      }
    }
  }

  bool _isDependency(IObservable<Object?> observable) =>
      // In this order a search mostly finds it at once, see [LiveSet].
      !_dependenciesToBeRemoved.contains(observable) &&
      _dependencies.contains(observable);

  // IReader implementation

  void _ensureNoRunning() {
    if (!_isRunning) {
      throw BugIndicatingError(
        'The reader object cannot be used outside its compute function!',
      );
    }
  }

  @override
  T readObservable<T>(IObservable<T> observable) {
    _ensureNoRunning();

    // In case the run action disposes the autorun
    if (_disposed) {
      return observable.get(); // warning: external call!
    }

    observable.addObserver(this); // warning: external call!
    try {
      return observable.get(); // warning: external call!
    } finally {
      // Also after an error, so that this runs again when it is over.
      // An observable is never in both sets.
      if (_dependenciesToBeRemoved.remove(observable)) {
        _dependencies.addAbsent(observable);
      } else {
        _dependencies.add(observable);
      }
    }
  }

  @override
  DisposableStore get store {
    _ensureNotDisposed();
    return _store ??= DisposableStore();
  }

  @override
  DisposableStore get delayedStore {
    _ensureNotDisposed();
    return _delayedStore ??= DisposableStore();
  }

  void _ensureNotDisposed() {
    _ensureNoRunning();
    if (_disposed) {
      throw BugIndicatingError('Cannot access store after dispose');
    }
  }

  bool _checkIterations() {
    if (_iteration > 100) {
      onBugIndicatingError(
        BugIndicatingError(
          "Autorun '$debugName' is stuck in an infinite update loop.",
        ),
      );
      return true;
    }
    return false;
  }
}
