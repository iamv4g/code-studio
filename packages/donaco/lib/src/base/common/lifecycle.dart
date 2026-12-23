import 'dart:async';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'console.dart';
import 'errors.dart';

// #region Disposable Tracking

IDisposableTracker? _disposableTracker;

abstract interface class IDisposableTracker {
  /// Is called on construction of a disposable.
  void trackDisposable(IDisposable disposable);

  /// Is called when a disposable is registered as child of another disposable
  /// (e.g. [DisposableStore]).
  /// If parent is null, the disposable is removed from its former parent.
  void setParent(IDisposable child, IDisposable? parent);

  /// Is called after a disposable is disposed.
  void markAsDisposed(IDisposable disposable);

  /// Indicates that the given object is a singleton which does not need to be
  /// disposed.
  void markAsSingleton(IDisposable disposable);
}

class DisposableInfo(final IDisposable value, final int idx) {
  /// Capture the allocation site eagerly, but format its stack only when
  /// reporting a leak.
  StackTrace? source;
  IDisposable? parent;
  bool isSingleton = false;
}

/// Finds disposables that nobody disposed of. It is meant for tests.
class DisposableTracker implements IDisposableTracker {
  static int _idx = 0;

  final Map<IDisposable, DisposableInfo> _livingDisposables = .identity();

  DisposableInfo _getDisposableData(IDisposable d) =>
      _livingDisposables[d] ??= DisposableInfo(d, _idx++);

  @override
  void trackDisposable(IDisposable d, [StackTrace? source]) =>
      _getDisposableData(d).source ??= source ?? StackTrace.current;

  @override
  void setParent(IDisposable child, IDisposable? parent) =>
      _getDisposableData(child).parent = parent;

  @override
  void markAsDisposed(IDisposable x) => _livingDisposables.remove(x);

  @override
  void markAsSingleton(IDisposable disposable) =>
      _getDisposableData(disposable).isSingleton = true;

  DisposableInfo _getRootParent(
    DisposableInfo data,
    Map<DisposableInfo, DisposableInfo> cache,
  ) {
    if (cache[data] case final cacheValue?) {
      return cacheValue;
    }

    final parent = data.parent;
    return cache[data] = parent == null
        ? data
        : _getRootParent(_getDisposableData(parent), cache);
  }

  List<DisposableInfo> _getLeakingObjects() {
    final rootParentCache = Map<DisposableInfo, DisposableInfo>.identity();
    return [
      // Looking for the parents may add some.
      for (final info in _livingDisposables.values.toList())
        if (info.source != null &&
            !_getRootParent(info, rootParentCache).isSingleton)
          info,
    ];
  }

  List<IDisposable> getTrackedDisposables() => [
    for (final info in _getLeakingObjects()) info.value,
  ];

  /// Returns the disposables that leak and a text that describes the first
  /// [maxReported] of them, or null if there are none.
  ({List<DisposableInfo> leaks, String details})? computeLeakingDisposables({
    int maxReported = 10,
  }) {
    final leakingObjects = _getLeakingObjects();
    if (leakingObjects.isEmpty) {
      return null;
    }
    final leakingObjsSet = Set<IDisposable>.identity()
      ..addAll(leakingObjects.map((o) => o.value));

    // Remove all objects that are a child of other leaking objects. Assumes
    // there are no cycles.
    final uncoveredLeakingObjs = [
      for (final l in leakingObjects)
        if (!leakingObjsSet.contains(l.parent)) l,
    ];
    if (uncoveredLeakingObjs.isEmpty) {
      throw StateError('There are cyclic diposable chains!');
    }

    final stackTraceStarts = <String, Set<DisposableInfo>>{};
    for (final leaking in uncoveredLeakingObjs) {
      final stackTracePath = _getStackTracePath(leaking);
      for (var i = 0; i <= stackTracePath.length; i++) {
        stackTraceStarts
            .putIfAbsent(stackTracePath.take(i).join('\n'), Set.identity)
            .add(leaking);
      }
    }

    // Put earlier leaks first
    uncoveredLeakingObjs.sort((a, b) => a.idx.compareTo(b.idx));

    final message = StringBuffer();
    final count = uncoveredLeakingObjs.length;

    for (final (index, leaking)
        in uncoveredLeakingObjs.take(maxReported).indexed) {
      final stackTracePath = _getStackTracePath(leaking);
      // The last line comes first in the report.
      final stackTraceFormattedLines = <String>[];

      for (final (i, line) in stackTracePath.indexed) {
        final prevStarts = stackTraceStarts[stackTracePath.take(i).join('\n')]!;
        final continuations = prevStarts.groupListsBy(
          (d) => _getStackTracePath(d).elementAtOrNull(i),
        )..remove(line);
        for (final MapEntry(key: cont, value: set) in continuations.entries) {
          stackTraceFormattedLines.add(
            '    - stacktraces of ${set.length} other leaks continue with '
            '$cont',
          );
        }

        final starts = stackTraceStarts[stackTracePath.take(i + 1).join('\n')]!;
        stackTraceFormattedLines.add(
          '(shared with ${starts.length}/$count leaks) at $line',
        );
      }

      message.write(
        '\n\n\n==================== Leaking disposable ${index + 1}/$count: '
        '${leaking.value.runtimeType} ====================\n'
        '${stackTraceFormattedLines.reversed.join('\n')}\n'
        '============================================================\n\n',
      );
    }

    if (count > maxReported) {
      message.write(
        '\n\n\n... and ${count - maxReported} more leaking disposables\n\n',
      );
    }

    return (leaks: uncoveredLeakingObjs, details: message.toString());
  }

  /// A frame of the VM starts with its number, one of the web with `at`.
  static final _frameStart = RegExp(r'^#\d+\s+|at ');

  /// The frames of this file, and what the web puts before them.
  static final _ownFrame = RegExp(
    r'^(Error$|(\w+\.)*(StackTrace[_.]current|trackDisposable)\b)',
  );

  /// The frames that led to [leaking], the outermost first.
  static List<String> _getStackTracePath(DisposableInfo leaking) => [
    for (final line in '${leaking.source}'.split('\n'))
      if (line.trim().replaceFirst(_frameStart, '') case final frame
          when frame.isNotEmpty)
        frame,
  ].skipWhile(_ownFrame.hasMatch).toList().reversed.toList();
}

void setDisposableTracker(IDisposableTracker? tracker) =>
    _disposableTracker = tracker;

T trackDisposable<T extends IDisposable>(T x) {
  _disposableTracker?.trackDisposable(x);
  return x;
}

void markAsDisposed(IDisposable disposable) =>
    _disposableTracker?.markAsDisposed(disposable);

void _setParentOfDisposable(IDisposable child, IDisposable? parent) =>
    _disposableTracker?.setParent(child, parent);

/// Indicates that the given object is a singleton which does not need to be
/// disposed.
T markAsSingleton<T extends IDisposable>(T singleton) {
  _disposableTracker?.markAsSingleton(singleton);
  return singleton;
}

// #endregion

/// An object that performs a cleanup operation when [dispose] is called.
///
/// Some examples of how disposables are used:
///
/// - An event listener that removes itself when [dispose] is called.
/// - A resource such as a file system watcher that cleans up the resource when
///   [dispose] is called.
/// - The return value from registering a provider. When [dispose] is called,
///   the provider is unregistered.
abstract interface class IDisposable {
  void dispose();
}

/// Several errors of one operation.
class AggregateError(
  /// Each with the stack trace of its own.
  final List<AsyncError> errors,
  final String message,
) extends Error {
  @override
  String toString() => 'AggregateError: $message\n${errors.join('\n')}';
}

/// Collects the errors of several disposables, so that each has its turn.
class _DisposeErrors {
  final List<AsyncError> _errors = [];

  void dispose(IDisposable disposable) {
    try {
      disposable.dispose();
    } catch (error, stackTrace) {
      _errors.add(AsyncError(error, stackTrace));
    }
  }

  void throwIfAny() {
    switch (_errors) {
      case []:
        break;
      case [final single]:
        Error.throwWithStackTrace(single.error, single.stackTrace);
      case _:
        throw AggregateError(
          _errors,
          'Encountered errors while disposing of store',
        );
    }
  }
}

/// Disposes of what [find] gives for each of [keys], a collection that may
/// change meanwhile.
///
/// As an iterator of JavaScript does, this leaves out a key that was removed
/// before its turn, and reaches one that was added.
void _disposeLive<K>(Iterable<K> keys, IDisposable? Function(K key) find) {
  final errors = _DisposeErrors();
  var visited = <K>[];
  while (true) {
    // New keys come after the old ones.
    final next = keys.skip(visited.length).toList();
    if (next.isEmpty) {
      break;
    }
    for (final key in next) {
      if (find(key) case final disposable?) {
        errors.dispose(disposable);
      }
    }
    visited = [...visited, ...next].where((k) => find(k) != null).toList();
  }
  errors.throwIfAny();
}

extension DisposeAll on Iterable<IDisposable> {
  /// Disposes of the values that are in this collection now.
  ///
  /// When some of them throw, the others are disposed of nevertheless. Then it
  /// throws the error, or an [AggregateError] if there are several.
  void disposeAll() {
    final errors = _DisposeErrors();
    toList().forEach(errors.dispose);
    errors.throwIfAny();
  }
}

/// Combine multiple disposable values into a single [IDisposable].
IDisposable combinedDisposable(List<IDisposable> disposables) {
  final parent = toDisposable(disposables.disposeAll);
  for (final child in disposables) {
    _setParentOfDisposable(child, parent);
  }
  return parent;
}

class _FunctionDisposable(final void Function() _fn) implements IDisposable {
  this {
    trackDisposable(this);
  }

  bool _isDisposed = false;

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    markAsDisposed(this);
    _fn();
  }
}

/// Turn a function that implements dispose into an [IDisposable].
///
/// [fn] is the clean up function, guaranteed to be called only **once**.
IDisposable toDisposable(void Function() fn) => _FunctionDisposable(fn);

/// Manages a collection of disposable values.
///
/// This is the preferred way to manage multiple disposables. A
/// [DisposableStore] is safer to work with than a list of [IDisposable] as it
/// considers edge cases, such as registering the same value multiple times or
/// adding an item to a store that has already been disposed of.
class DisposableStore() implements IDisposable {
  this {
    trackDisposable(this);
  }

  final Set<IDisposable> _toDispose = .identity();
  bool _isDisposed = false;

  /// Dispose of all registered disposables and mark this object as disposed.
  ///
  /// Disposables added to this object later are not disposed of, and [add]
  /// warns about them.
  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }

    markAsDisposed(this);
    _isDisposed = true;
    clear();
  }

  /// Whether this object has been disposed of.
  bool get isDisposed => _isDisposed;

  /// Dispose of all registered disposables but do not mark this object as
  /// disposed.
  void clear() {
    try {
      _disposeLive(_toDispose, _toDispose.lookup);
    } finally {
      _toDispose.clear();
    }
  }

  /// Add a new disposable to the collection.
  T add<T extends IDisposable>(T o) {
    if (identical(o, Disposable.none)) {
      return o;
    }
    if (identical(o, this)) {
      throw ArgumentError('Cannot register a disposable on itself!');
    }

    _setParentOfDisposable(o, this);
    if (_isDisposed) {
      consoleWarn(
        'Trying to add a disposable to a DisposableStore that has already been '
        'disposed of. The added object will be leaked!',
        StackTrace.current,
      );
    } else {
      _toDispose.add(o);
    }

    return o;
  }

  /// Deletes a disposable from store and disposes of it. This will not throw or
  /// warn and proceed to dispose the disposable even when the disposable is not
  /// part in the store.
  void delete(IDisposable o) {
    if (identical(o, this)) {
      throw ArgumentError('Cannot dispose a disposable on itself!');
    }
    _toDispose.remove(o);
    o.dispose();
  }

  /// Deletes the value from the store, but does not dispose it.
  void deleteAndLeak(IDisposable o) {
    if (_toDispose.remove(o)) {
      _setParentOfDisposable(o, null);
    }
  }

  void assertNotDisposed() {
    if (_isDisposed) {
      onUnexpectedError(BugIndicatingError('Object disposed'));
    }
  }
}

class const _NoneDisposable() implements IDisposable {
  @override
  void dispose() {}
}

/// Abstract base class for a disposable object.
///
/// Subclasses can hand over disposables to [registerDisposable]. They will be
/// automatically cleaned up when this object is disposed of.
abstract class Disposable() implements IDisposable {
  this {
    trackDisposable(this);
    _setParentOfDisposable(store, this);
  }

  /// A disposable that does nothing when it is disposed of.
  static const IDisposable none = _NoneDisposable();

  @protected
  final DisposableStore store = DisposableStore();

  @override
  @mustCallSuper
  void dispose() {
    markAsDisposed(this);

    store.dispose();
  }

  /// Adds [o] to the collection of disposables managed by this object.
  @protected
  T registerDisposable<T extends IDisposable>(T o) {
    if (identical(o, this)) {
      throw ArgumentError('Cannot register a disposable on itself!');
    }
    return store.add(o);
  }
}

/// Manages the lifecycle of a disposable value that may be changed.
///
/// This ensures that when the disposable value is changed, the previously held
/// disposable is disposed of. You can also register a [MutableDisposable] on a
/// [Disposable] to ensure it is automatically cleaned up.
class MutableDisposable<T extends IDisposable>() implements IDisposable {
  this {
    trackDisposable(this);
  }

  T? _value;
  bool _isDisposed = false;

  /// The currently held disposable value, or null if this object has been
  /// disposed of.
  ///
  /// Setting a value disposes of the previous one, if any. It does nothing if
  /// this object has been disposed of or already holds the same value.
  ///
  /// Related helpers:
  /// - [clear] resets the value to null (and disposes the previous value).
  /// - [clearAndLeak] returns the old value without disposing it and removes
  ///   its parent.
  T? get value => _isDisposed ? null : _value;

  set value(T? value) {
    if (_isDisposed || identical(value, _value)) {
      return;
    }

    _value?.dispose();
    if (value != null) {
      _setParentOfDisposable(value, this);
    }
    _value = value;
  }

  /// Resets the stored value and disposed of the previously stored value.
  void clear() => value = null;

  @override
  void dispose() {
    _isDisposed = true;
    markAsDisposed(this);
    _value?.dispose();
    _value = null;
  }

  /// Clears the value, but does not dispose it.
  /// The old value is returned.
  T? clearAndLeak() {
    final oldValue = _value;
    _value = null;
    if (oldValue != null) {
      _setParentOfDisposable(oldValue, null);
    }
    return oldValue;
  }
}

/// Disposes of a value when the last of its users has released it. The one who
/// creates this object is the first user.
class RefCountedDisposable(final IDisposable _disposable) {
  int _counter = 1;

  void acquire() => _counter++;

  void release() {
    if (--_counter == 0) {
      _disposable.dispose();
    }
  }
}

abstract interface class IReference<T> implements IDisposable {
  T get object;
}

class _Reference<T>(@override final T object, final void Function() _release)
    implements IReference<T> {
  bool _isDisposed = false;

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    _release();
  }
}

class _CountedObject<T>(final T object) {
  int counter = 0;
}

/// Shares objects by their key. An object exists as long as there are
/// references to it.
///
/// [A] is what [createReferencedObject] needs besides the key, for example a
/// record, or [Never].
abstract class ReferenceCollection<T, A> {
  final Map<String, _CountedObject<T>> _references = {};

  /// Returns a new reference to the object of [key].
  ///
  /// The [arguments] count only if there is no such object yet.
  IReference<T> acquire(String key, [A? arguments]) {
    final reference = _references[key] ??= _CountedObject(
      createReferencedObject(key, arguments),
    );
    reference.counter++;

    return _Reference(reference.object, () {
      if (--reference.counter == 0) {
        destroyReferencedObject(key, reference.object);
        _references.remove(key);
      }
    });
  }

  @protected
  T createReferencedObject(String key, A? arguments);

  @protected
  void destroyReferencedObject(String key, T object);
}

void disposeOnReturn(void Function(DisposableStore store) fn) {
  final store = DisposableStore();
  try {
    fn(store);
  } finally {
    store.dispose();
  }
}

/// A map the manages the lifecycle of the values that it stores.
class DisposableMap<K, V extends IDisposable>([Map<K, V>? store])
    implements IDisposable {
  this {
    trackDisposable(this);
  }

  final Map<K, V> _store = store ?? {};
  bool _isDisposed = false;

  /// Disposes of all stored values and mark this object as disposed.
  ///
  /// Trying to use this object after it has been disposed of is an error.
  @override
  void dispose() {
    markAsDisposed(this);
    _isDisposed = true;
    clearAndDisposeAll();
  }

  /// Disposes of all stored values and clear the map, but DO NOT mark this
  /// object as disposed.
  void clearAndDisposeAll() {
    try {
      _disposeLive(_store.keys, get);
    } finally {
      _store.clear();
    }
  }

  bool has(K key) => _store.containsKey(key);

  int get size => _store.length;

  V? get(K key) => _store[key];

  void set(K key, V value, {bool skipDisposeOnOverwrite = false}) {
    if (_isDisposed) {
      consoleWarn(
        'Trying to add a disposable to a DisposableMap that has already been '
        'disposed of. The added object will be leaked!',
        StackTrace.current,
      );
    }

    if (!skipDisposeOnOverwrite) {
      _store[key]?.dispose();
    }

    _store[key] = value;
    _setParentOfDisposable(value, this);
  }

  /// Delete the value stored for [key] from this map and also dispose of it.
  void deleteAndDispose(K key) {
    _store[key]?.dispose();
    _store.remove(key);
  }

  /// Delete the value stored for [key] from this map but return it. The caller
  /// is responsible for disposing of the value.
  V? deleteAndLeak(K key) {
    final value = _store.remove(key);
    if (value != null) {
      _setParentOfDisposable(value, null);
    }
    return value;
  }

  Iterable<K> get keys => _store.keys;

  Iterable<V> get values => _store.values;

  Iterable<MapEntry<K, V>> get entries => _store.entries;
}
