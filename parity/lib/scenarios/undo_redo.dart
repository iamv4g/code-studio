import 'dart:async';

import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers `undoRedoService.ts`. Questions, preparations and elements can stay
/// open until a later operation ends them.
///
/// Where upstream would try again without end, undoRedo.ts gives its service the
/// rule of this port, see port/notes/platform.md.
class UndoRedoScenario extends Scenario {
  const UndoRedoScenario();

  @override
  String get name => 'undoRedo';

  @override
  Object? generate(Rng rng) => [
    for (var i = 2 + rng.below(14); i > 0; i--)
      switch (rng.below(20)) {
        < 8 => [
          'push',
          // The resources as bits. Without the second bit it has one resource.
          rng.below(2) == 0 ? 1 << rng.below(3) : rng.below(8),
          rng.below(2), // is an element of a workspace
          rng.below(5) - 2, // group
          rng.below(6) - 3, // source
          rng.below(8), // 0: confirm before undo
          rng.below(2), // can be split
          rng.below(3) == 0 ? rng.below(5) : 0, // prepare
          rng.below(4) == 0 ? rng.below(6) : 0, // undo and redo
        ],
        < 11 => ['undo', rng.below(3)],
        < 13 => ['redo', rng.below(3)],
        13 => ['undoSource', rng.below(2)],
        14 => ['redoSource', rng.below(2)],
        < 17 => ['end', rng.below(3)],
        17 => switch (rng.below(3)) {
          0 => ['remove', rng.below(3)],
          1 => ['snapshot', rng.below(3)],
          _ => ['restore', rng.below(3)],
        },
        18 => ['valid', rng.below(3), rng.below(3), rng.below(3)],
        _ => ['computer', rng.below(2)],
      },
  ];

  @override
  Object? run(Object? input) {
    final log = <Object?>[];
    final microtasks = <void Function()>[];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => log.add('unexpected');
    runZoned(
      () => _Run(log, () {
        while (microtasks.isNotEmpty) {
          microtasks.removeAt(0)();
        }
      }).run((input! as List<Object?>).cast()),
      zoneSpecification: ZoneSpecification(
        scheduleMicrotask: (_, _, _, callback) => microtasks.add(callback),
      ),
    );
    errorHandler.unexpectedErrorHandler = previous;
    return log;
  }
}

class _Run(final List<Object?> _log, final void Function() _settle)
    implements IDialogService, INotificationService, IUriComparisonKeyComputer {
  late final UndoRedoService _service = UndoRedoService(this, this);
  final _resources = [
    ResourceUri.parse('file:///dir/a'),
    ResourceUri.parse('test:/b'),
    ResourceUri.parse('test:/c'),
  ];
  final _groups = [UndoRedoGroup(), UndoRedoGroup()];
  final _sources = [UndoRedoSource(), UndoRedoSource()];
  final _snapshots = <ResourceEditStackSnapshot>[];

  /// What waits for an operation `end`.
  final _open = <void Function(int choice)>[];
  IDisposable? _computer;
  int _elements = 0;

  // How many calls have ended is compared, but not in which order. An await and
  // a returned future take another number of microtasks than in JavaScript, so
  // that independent calls that end within one operation can change places. For
  // the same reason all microtasks run after each operation, as they do between
  // two events: calls that overlap within one run can also give another result.
  // The tests check what a caller that awaits its own call relies on.
  int _done = 0;
  int _failed = 0;

  void run(List<List<Object?>> operations) {
    for (final operation in operations) {
      try {
        _apply(operation.first! as String, operation.skip(1).toList().cast());
      } on Object {
        _log.add('threw');
      }
      _settle();
      _logState();
    }
    for (var i = 0; i < 30 && _open.isNotEmpty; i++) {
      _open.removeAt(0)(0);
      _settle();
    }
    _logState();
  }

  void _apply(String name, List<int> arguments) {
    final i = arguments[0];
    switch (name) {
      case 'push':
        _push(arguments);
      case 'undo':
        _logResult(_service.undo(_resources[i]));
      case 'redo':
        _logResult(_service.redo(_resources[i]));
      case 'undoSource':
        _logResult(_service.undoSource(_sources[i]));
      case 'redoSource':
        _logResult(_service.redoSource(_sources[i]));
      case 'end':
        if (_open.isNotEmpty) _open.removeAt(0)(i);
      case 'remove':
        _service.removeElements(_resources[i]);
      case 'snapshot':
        _snapshots.add(_service.createSnapshot(_resources[i]));
        _log.add(_snapshots.last.elements.length);
      case 'restore':
        if (i < _snapshots.length) _service.restoreSnapshot(_snapshots[i]);
      case 'valid':
        _service.setElementsValidFlag(
          _resources[i],
          (element) => element.label.length % 3 != arguments[1],
          isValid: arguments[2] == 0,
        );
      case 'computer':
        _computer?.dispose();
        _computer = i == 0
            ? null
            : _service.registerUriComparisonKeyComputer('test', this);
    }
  }

  void _push(List<int> arguments) {
    final [bits, workspace, group, source, confirm, split, prepare, act] =
        arguments;
    final label = 'e${'x' * (_elements++ % 3)}$_elements';
    final resources = [
      for (final (i, resource) in _resources.indexed)
        if (bits & (1 << i) != 0) resource,
    ];
    final element = workspace == 0 && resources.length == 1
        ? _Resource(this, label, resources.single, confirm == 0, act)
        : _Workspace(
            this,
            label,
            resources,
            confirm == 0,
            act,
            canSplit: split == 1,
            prepare: prepare,
          );
    _service.pushElement(
      element,
      group: group < 0 ? null : _groups[group % 2],
      source: source < 0 ? null : _sources[source % 2],
    );
  }

  void _logResult(FutureOr<void> result) {
    if (result is Future<void>) {
      _log.add('future');
      result.then((_) => _done++, onError: (_) => _failed++);
    }
  }

  void _logState() => _log.add([
    _done,
    _failed,
    for (final resource in _resources) ...[
      _service.canUndo(resource),
      _service.canRedo(resource),
      _service.hasElements(resource),
      _service.getLastElement(resource)?.label,
      for (final elements in [
        _service.getElements(resource).past,
        _service.getElements(resource).future,
      ])
        [for (final element in elements) element.label],
    ],
    for (final source in _sources) ...[
      _service.canUndoSource(source),
      _service.canRedoSource(source),
    ],
  ]);

  /// Waits for an operation `end`, and fails if [fails].
  Future<T> _wait<T>(T Function(int choice) result, {bool fails = false}) {
    final completer = Completer<T>();
    _open.add(
      (choice) => fails
          ? completer.completeError(_Thrown())
          : completer.complete(result(choice)),
    );
    return completer.future;
  }

  FutureOr<void> act(String name, String label, int mode) {
    _log.add([name, label]);
    switch (mode) {
      case 1:
        return _wait((_) {});
      case 2:
        throw _Thrown();
      case 3:
        return _wait((_) {}, fails: true);
      // Runs into the lock.
      case 4:
        _logResult(_service.undo(_resources[0]));
      case 5:
        _logResult(_service.redo(_resources[1]));
    }
  }

  FutureOr<IDisposable?> prepare(String label, int mode) {
    _log.add(['prepare', label]);
    final cleanup = toDisposable(() => _log.add(['cleanup', label]));
    return switch (mode) {
      1 => cleanup,
      2 => _wait((_) => cleanup),
      3 => throw _Thrown(),
      4 => _wait((_) => cleanup, fails: true),
      _ => null,
    };
  }

  @override
  Future<bool> confirm({
    required String message,
    required String primaryButton,
    required String cancelButton,
  }) {
    _log.add([message, primaryButton, cancelButton]);
    return _wait((choice) => choice != 2);
  }

  @override
  Future<T> prompt<T>({
    required String message,
    required List<({String label, T value})> buttons,
    required T cancelValue,
  }) {
    _log.add([message, for (final button in buttons) button.label]);
    return _wait((choice) => choice == 2 ? cancelValue : buttons[choice].value);
  }

  @override
  void warn(String message) => _log.add(message);

  @override
  void error(Object error) => _log.add(error is _Thrown ? 'error' : 'other');

  @override
  void warnWithChoices(
    NotificationText message,
    List<({String label, void Function() run})> choices,
  ) => throw StateError('$message');

  @override
  String getComparisonKey(ResourceUri uri) => 'shared';
}

class _Thrown implements Exception {}

class _Resource(
  final _Run _run,
  @override final String label,
  @override final ResourceUri resource,
  @override final bool confirmBeforeUndo,
  final int _mode,
) implements IResourceUndoRedoElement {
  @override
  String get code => 'code';

  @override
  FutureOr<void> undo() => _run.act('undo', label, _mode);

  @override
  FutureOr<void> redo() => _run.act('redo', label, _mode);
}

class _Workspace(
  final _Run _run,
  @override final String label,
  @override final List<ResourceUri> resources,
  @override final bool confirmBeforeUndo,
  final int _mode, {
  required final bool canSplit,
  required final int prepare,
}) implements IWorkspaceUndoRedoElement {
  @override
  late final List<IResourceUndoRedoElement> Function()? split = !canSplit
      ? null
      : () => [
          // The first resource is left out, so that some have no element.
          for (final resource in resources.skip(_mode == 1 ? 1 : 0))
            _Resource(_run, '$label${resource.path}', resource, false, 0),
        ];

  @override
  String get code => 'code';

  @override
  FutureOr<IDisposable?> prepareUndoRedo() => _run.prepare(label, prepare);

  @override
  FutureOr<void> undo() => _run.act('undo', label, _mode);

  @override
  FutureOr<void> redo() => _run.act('redo', label, _mode);
}
