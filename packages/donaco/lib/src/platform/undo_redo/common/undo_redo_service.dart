import 'dart:async';

import '../../../base/common/errors.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/uri.dart';
import '../../../nls.dart';
import '../../dialogs/common/dialogs.dart';
import '../../notification/common/notification.dart';
import 'undo_redo.dart';

const _kNls = Nls('vs/platform/undoRedo/common/undoRedoService');

String _getResourceLabel(ResourceUri resource) =>
    resource.scheme == 'file' ? resource.fsPath : resource.path;

int _stackElementCounter = 0;

/// An element with its place in the stacks of its resources.
///
/// A group and a source with the id 0 stand for none.
sealed class _StackElement(
  final UndoRedoElement actual, {
  required final List<String> resourceLabels,
  required final List<String> strResources,
  required final int groupId,
  required final int groupOrder,
  required final int sourceId,
  required final int sourceOrder,
}) {
  final int id = ++_stackElementCounter;
  final String label = actual.label;
  final bool confirmBeforeUndo = actual.confirmBeforeUndo;
}

class _ResourceStackElement(
  super.actual, {
  required String resourceLabel,
  required String strResource,
  super.groupId = 0,
  super.groupOrder = 0,
  super.sourceId = 0,
  super.sourceOrder = 0,
}) extends _StackElement {
  this : super(resourceLabels: [resourceLabel], strResources: [strResource]);

  bool isValid = true;
}

enum _RemovedResourceReason { externalRemoval, noParallelUniverses }

typedef _ResourceReasonPair = ({
  String resourceLabel,
  _RemovedResourceReason reason,
});

/// The resources that an element cannot change any more.
extension type _RemovedResources._(Map<String, _ResourceReasonPair> _elements) {
  new() : this._({});

  String createMessage() {
    List<String> labels(_RemovedResourceReason reason) => [
      for (final element in _elements.values)
        if (element.reason == reason) element.resourceLabel,
    ];

    final externalRemoval = labels(.externalRemoval);
    final noParallelUniverses = labels(.noParallelUniverses);
    return [
      if (externalRemoval.isNotEmpty)
        // {0} is a list of filenames
        _kNls.localize(
          'externalRemoval',
          'The following files have been closed and modified on disk: {0}.',
          [externalRemoval.join(', ')],
        ),
      if (noParallelUniverses.isNotEmpty)
        // {0} is a list of filenames
        _kNls.localize(
          'noParallelUniverses',
          'The following files have been modified in an incompatible way: {0}.',
          [noParallelUniverses.join(', ')],
        ),
    ].join('\n');
  }

  bool get isEmpty => _elements.isEmpty;

  bool has(String strResource) => _elements.containsKey(strResource);

  /// Keeps the first reason.
  void add(
    String strResource,
    String resourceLabel,
    _RemovedResourceReason reason,
  ) => _elements.putIfAbsent(
    strResource,
    () => (resourceLabel: resourceLabel, reason: reason),
  );

  void delete(String strResource) => _elements.remove(strResource);
}

class _WorkspaceStackElement(
  IWorkspaceUndoRedoElement super.actual, {
  required super.resourceLabels,
  required super.strResources,
  required super.groupId,
  required super.groupOrder,
  required super.sourceId,
  required super.sourceOrder,
}) extends _StackElement {
  @override
  IWorkspaceUndoRedoElement get actual =>
      super.actual as IWorkspaceUndoRedoElement;

  _RemovedResources? removedResources;
  _RemovedResources? invalidatedResources;

  bool get canSplit => actual.split != null;

  void removeResource(
    String resourceLabel,
    String strResource,
    _RemovedResourceReason reason,
  ) => (removedResources ??= _RemovedResources()).add(
    strResource,
    resourceLabel,
    reason,
  );

  void setValid(
    String resourceLabel,
    String strResource, {
    required bool isValid,
  }) {
    if (!isValid) {
      (invalidatedResources ??= _RemovedResources()).add(
        strResource,
        resourceLabel,
        .externalRemoval,
      );
    } else if (invalidatedResources case final invalidated?) {
      invalidated.delete(strResource);
      if (invalidated.isEmpty) {
        invalidatedResources = null;
      }
    }
  }
}

class _ResourceEditStack(
  final String resourceLabel,
  final String _strResource,
) {
  List<_StackElement> _past = [];
  List<_StackElement> _future = [];
  bool locked = false;
  int versionId = 1;

  void dispose() {
    for (final element in _past) {
      _removeFrom(element, .externalRemoval);
    }
    for (final element in _future) {
      _removeFrom(element, .externalRemoval);
    }
    versionId++;
  }

  /// Tells an element of several resources that it is not in this stack any
  /// more.
  void _removeFrom(_StackElement element, _RemovedResourceReason reason) {
    if (element is _WorkspaceStackElement) {
      element.removeResource(resourceLabel, _strResource, reason);
    }
  }

  void flushAllElements() {
    _past = [];
    _future = [];
    versionId++;
  }

  void flushFutureElements() {
    _future = [];
    versionId++;
  }

  void _setElementValidFlag(_StackElement element, {required bool isValid}) {
    switch (element) {
      case _WorkspaceStackElement():
        element.setValid(resourceLabel, _strResource, isValid: isValid);
      case _ResourceStackElement():
        element.isValid = isValid;
    }
  }

  void setElementsValidFlag(
    bool Function(UndoRedoElement element) filter, {
    required bool isValid,
  }) {
    void visit(List<_StackElement> elements) {
      // By index, because the filter may push an element.
      for (var i = 0; i < elements.length; i++) {
        final element = elements[i];
        if (filter(element.actual)) {
          _setElementValidFlag(element, isValid: isValid);
        }
      }
    }

    visit(_past);
    visit(_future);
  }

  void pushElement(_StackElement element) {
    // remove the future
    for (final futureElement in _future) {
      _removeFrom(futureElement, .noParallelUniverses);
    }
    _future = [];
    _past.add(element);
    versionId++;
  }

  ResourceEditStackSnapshot createSnapshot(ResourceUri resource) =>
      ResourceEditStackSnapshot(resource, [
        for (final element in _past) element.id,
        for (final element in _future.reversed) element.id,
      ]);

  void restoreSnapshot(ResourceEditStackSnapshot snapshot) {
    final elements = snapshot.elements;
    var isOK = true;
    var snapshotIndex = 0;

    /// Returns whether [element] is the first one that is not in the snapshot.
    bool isFirstToRemove(_StackElement element) {
      final wasOK = isOK;
      if (snapshotIndex >= elements.length ||
          element.id != elements[snapshotIndex]) {
        isOK = false;
      }
      if (!isOK) {
        _removeFrom(element, .externalRemoval);
      }
      snapshotIndex++;
      return wasOK && !isOK;
    }

    var removePastAfter = -1;
    for (final (i, element) in _past.indexed) {
      if (isFirstToRemove(element)) {
        removePastAfter = i;
      }
    }
    var removeFutureBefore = -1;
    for (var i = _future.length - 1; i >= 0; i--) {
      if (isFirstToRemove(_future[i])) {
        removeFutureBefore = i;
      }
    }
    if (removePastAfter != -1) {
      _past = _past.sublist(0, removePastAfter);
    }
    if (removeFutureBefore != -1) {
      _future = _future.sublist(removeFutureBefore + 1);
    }
    versionId++;
  }

  PastFutureElements get elements => (
    past: [for (final element in _past) element.actual],
    future: [for (final element in _future) element.actual],
  );

  _StackElement? get closestPastElement => _past.lastOrNull;

  _StackElement? get closestFutureElement => _future.lastOrNull;

  bool get hasPastElements => _past.isNotEmpty;

  bool get hasFutureElements => _future.isNotEmpty;

  void splitPastWorkspaceElement(
    _WorkspaceStackElement toRemove,
    Map<String, _ResourceStackElement> individualMap,
  ) => _splitWorkspaceElement(_past, toRemove, individualMap);

  void splitFutureWorkspaceElement(
    _WorkspaceStackElement toRemove,
    Map<String, _ResourceStackElement> individualMap,
  ) => _splitWorkspaceElement(_future, toRemove, individualMap);

  void _splitWorkspaceElement(
    List<_StackElement> elements,
    _WorkspaceStackElement toRemove,
    Map<String, _ResourceStackElement> individualMap,
  ) {
    final index = elements.lastIndexOf(toRemove);
    if (index != -1) {
      if (individualMap[_strResource] case final individual?) {
        // gets replaced
        elements[index] = individual;
      } else {
        // gets deleted
        elements.removeAt(index);
      }
    }
    versionId++;
  }

  /// The stack can be empty: when an element is undone again while it is still
  /// being prepared, all of these calls move it.
  void moveBackward(_StackElement element) {
    if (_past.isNotEmpty) {
      _past.removeLast();
    }
    _future.add(element);
    versionId++;
  }

  /// The stack can be empty, see [moveBackward].
  void moveForward(_StackElement element) {
    if (_future.isNotEmpty) {
      _future.removeLast();
    }
    _past.add(element);
    versionId++;
  }
}

class _EditStackSnapshot(final List<_ResourceEditStack> editStacks) {
  final List<int> _versionIds = [
    for (final editStack in editStacks) editStack.versionId,
  ];

  bool get isValid {
    for (final (i, editStack) in editStacks.indexed) {
      if (_versionIds[i] != editStack.versionId) {
        return false;
      }
    }
    return true;
  }
}

/// Has no element, so that every check of an element refuses it.
final _missingEditStack = _ResourceEditStack('', '');

/// One registration. Two of the same computer are not equal.
class _KeyComputer(
  final String scheme,
  final IUriComparisonKeyComputer computer,
);

enum _UndoChoice { all, thisFile, cancel }

typedef _Match = ({_StackElement element, String strResource});

/// Says that an element cannot be undone or redone in all its resources, and
/// what was done instead.
class const _WorkspaceVerificationError([final FutureOr<void> returnValue]);

class UndoRedoService(
  final IDialogService _dialogService,
  final INotificationService _notificationService,
) implements IUndoRedoService {
  final Map<String, _ResourceEditStack> _editStacks = {};
  final List<_KeyComputer> _uriComparisonKeyComputers = [];

  @override
  IDisposable registerUriComparisonKeyComputer(
    String scheme,
    IUriComparisonKeyComputer uriComparisonKeyComputer,
  ) {
    final registration = _KeyComputer(scheme, uriComparisonKeyComputer);
    _uriComparisonKeyComputers.add(registration);
    return toDisposable(() => _uriComparisonKeyComputers.remove(registration));
  }

  @override
  String getUriComparisonKey(ResourceUri resource) {
    for (final _KeyComputer(:scheme, :computer) in _uriComparisonKeyComputers) {
      if (scheme == resource.scheme) {
        return computer.getComparisonKey(resource);
      }
    }
    return resource.toString();
  }

  @override
  void pushElement(
    UndoRedoElement element, {
    UndoRedoGroup? group,
    UndoRedoSource? source,
  }) {
    group ??= .none;
    source ??= .none;
    final _StackElement stackElement;
    switch (element) {
      case IResourceUndoRedoElement(:final resource):
        stackElement = _ResourceStackElement(
          element,
          resourceLabel: _getResourceLabel(resource),
          strResource: getUriComparisonKey(resource),
          groupId: group.id,
          groupOrder: group.nextOrder(),
          sourceId: source.id,
          sourceOrder: source.nextOrder(),
        );
      case IWorkspaceUndoRedoElement(:final resources):
        // The labels of the resources by their keys, in the order of the
        // element.
        final labels = <String, String>{};
        for (final resource in resources) {
          final resourceLabel = _getResourceLabel(resource);
          labels.putIfAbsent(
            getUriComparisonKey(resource),
            () => resourceLabel,
          );
        }
        stackElement = labels.length == 1
            ? _ResourceStackElement(
                element,
                resourceLabel: labels.values.single,
                strResource: labels.keys.single,
                groupId: group.id,
                groupOrder: group.nextOrder(),
                sourceId: source.id,
                sourceOrder: source.nextOrder(),
              )
            : _WorkspaceStackElement(
                element,
                resourceLabels: [...labels.values],
                strResources: [...labels.keys],
                groupId: group.id,
                groupOrder: group.nextOrder(),
                sourceId: source.id,
                sourceOrder: source.nextOrder(),
              );
    }
    _pushElement(stackElement);
  }

  void _pushElement(_StackElement element) {
    final strResources = element.strResources;
    for (var i = 0; i < strResources.length; i++) {
      final strResource = strResources[i];
      (_editStacks[strResource] ??= _ResourceEditStack(
        element.resourceLabels[i],
        strResource,
      )).pushElement(element);
    }
  }

  @override
  UndoRedoElement? getLastElement(ResourceUri resource) {
    final editStack = _editStacks[getUriComparisonKey(resource)];
    if (editStack == null || editStack.hasFutureElements) {
      return null;
    }
    return editStack.closestPastElement?.actual;
  }

  void _splitPastWorkspaceElement(
    _WorkspaceStackElement toRemove,
    _RemovedResources? ignoreResources,
  ) {
    final individualMap = _splitIntoIndividuals(toRemove);
    for (final strResource in toRemove.strResources) {
      if (ignoreResources != null && ignoreResources.has(strResource)) {
        continue;
      }
      _editStacks[strResource]!.splitPastWorkspaceElement(
        toRemove,
        individualMap,
      );
    }
  }

  void _splitFutureWorkspaceElement(
    _WorkspaceStackElement toRemove,
    _RemovedResources? ignoreResources,
  ) {
    final individualMap = _splitIntoIndividuals(toRemove);
    for (final strResource in toRemove.strResources) {
      if (ignoreResources != null && ignoreResources.has(strResource)) {
        continue;
      }
      _editStacks[strResource]!.splitFutureWorkspaceElement(
        toRemove,
        individualMap,
      );
    }
  }

  Map<String, _ResourceStackElement> _splitIntoIndividuals(
    _WorkspaceStackElement toRemove,
  ) {
    final individualMap = <String, _ResourceStackElement>{};
    for (final element in toRemove.actual.split!()) {
      final resourceLabel = _getResourceLabel(element.resource);
      final strResource = getUriComparisonKey(element.resource);
      individualMap[strResource] = _ResourceStackElement(
        element,
        resourceLabel: resourceLabel,
        strResource: strResource,
      );
    }
    return individualMap;
  }

  @override
  void removeElements(ResourceUri resource) =>
      _removeElements(getUriComparisonKey(resource));

  void _removeElements(String strResource) =>
      _editStacks.remove(strResource)?.dispose();

  @override
  void setElementsValidFlag(
    ResourceUri resource,
    bool Function(UndoRedoElement element) filter, {
    required bool isValid,
  }) => _editStacks[getUriComparisonKey(resource)]?.setElementsValidFlag(
    filter,
    isValid: isValid,
  );

  bool hasElements(ResourceUri resource) {
    final editStack = _editStacks[getUriComparisonKey(resource)];
    return editStack != null &&
        (editStack.hasPastElements || editStack.hasFutureElements);
  }

  @override
  ResourceEditStackSnapshot createSnapshot(ResourceUri resource) =>
      _editStacks[getUriComparisonKey(resource)]?.createSnapshot(resource) ??
      ResourceEditStackSnapshot(resource, const []);

  @override
  void restoreSnapshot(ResourceEditStackSnapshot snapshot) {
    final strResource = getUriComparisonKey(snapshot.resource);
    final editStack = _editStacks[strResource];
    if (editStack == null) {
      return;
    }
    editStack.restoreSnapshot(snapshot);
    if (!editStack.hasPastElements && !editStack.hasFutureElements) {
      // the edit stack is now empty, just remove it entirely
      editStack.dispose();
      _editStacks.remove(strResource);
    }
  }

  @override
  PastFutureElements getElements(ResourceUri resource) =>
      _editStacks[getUriComparisonKey(resource)]?.elements ??
      (past: [], future: []);

  /// Returns the element with the largest [order] of those that [candidate]
  /// takes from the stacks, if it is from the group or source with [id].
  _Match? _findClosestElement(
    int id, {
    required _StackElement? Function(_ResourceEditStack editStack) candidate,
    required int Function(_StackElement element) idOf,
    required int Function(_StackElement element) order,
  }) {
    if (id == 0) {
      return null;
    }
    _Match? match;
    for (final MapEntry(key: strResource, value: editStack)
        in _editStacks.entries) {
      final element = candidate(editStack);
      if (element != null &&
          idOf(element) == id &&
          (match == null || order(element) > order(match.element))) {
        match = (element: element, strResource: strResource);
      }
    }
    return match;
  }

  /// Finds an element with the [sourceId] and with the highest `sourceOrder`
  /// ready to be undone.
  _Match? _findClosestUndoElementWithSource(int sourceId) =>
      _findClosestElement(
        sourceId,
        candidate: (editStack) => editStack.closestPastElement,
        idOf: (element) => element.sourceId,
        order: (element) => element.sourceOrder,
      );

  @override
  bool canUndo(ResourceUri resource) =>
      _editStacks[getUriComparisonKey(resource)]?.hasPastElements ?? false;

  @override
  bool canUndoSource(UndoRedoSource source) =>
      _findClosestUndoElementWithSource(source.id) != null;

  void _onError(Object error, StackTrace stackTrace, _StackElement element) {
    onUnexpectedError(error, stackTrace);
    // An error occurred while undoing or redoing => drop the undo/redo stack
    // for all affected resources
    element.strResources.forEach(_removeElements);
    _notificationService.error(error);
  }

  void Function() _acquireLocks(_EditStackSnapshot editStackSnapshot) {
    // first, check if all locks can be acquired
    for (final editStack in editStackSnapshot.editStacks) {
      if (editStack.locked) {
        throw StateError('Cannot acquire edit stack lock');
      }
    }

    // can acquire all locks
    for (final editStack in editStackSnapshot.editStacks) {
      editStack.locked = true;
    }

    return () {
      // release all locks
      for (final editStack in editStackSnapshot.editStacks) {
        editStack.locked = false;
      }
    };
  }

  FutureOr<void> _safeInvokeWithLocks(
    _StackElement element,
    FutureOr<void> Function() invoke,
    _EditStackSnapshot editStackSnapshot,
    IDisposable? cleanup,
    FutureOr<void> Function() continuation,
  ) {
    final releaseLocks = _acquireLocks(editStackSnapshot);

    final FutureOr<void> result;
    try {
      result = invoke();
    } catch (error, stackTrace) {
      releaseLocks();
      cleanup?.dispose();
      _onError(error, stackTrace, element);
      return null;
    }

    if (result is Future<void>) {
      return result.then(
        (_) {
          releaseLocks();
          cleanup?.dispose();
          return continuation();
        },
        onError: (Object error, StackTrace stackTrace) {
          releaseLocks();
          cleanup?.dispose();
          _onError(error, stackTrace, element);
        },
      );
    }
    releaseLocks();
    cleanup?.dispose();
    return continuation();
  }

  Future<IDisposable?> _invokeWorkspacePrepare(
    _WorkspaceStackElement element,
  ) async => element.actual.prepareUndoRedo();

  FutureOr<void> _invokeResourcePrepare(
    _ResourceStackElement element,
    FutureOr<void> Function(IDisposable? cleanup) callback,
  ) => switch (element.actual) {
    // no preparation needed
    IResourceUndoRedoElement() => callback(null),
    final IWorkspaceUndoRedoElement actual => switch (actual
        .prepareUndoRedo()) {
      final Future<IDisposable?> cleanup => cleanup.then(callback),
      final IDisposable? cleanup => callback(cleanup),
    },
  };

  _EditStackSnapshot _getAffectedEditStacks(_WorkspaceStackElement element) =>
      _EditStackSnapshot([
        for (final strResource in element.strResources)
          _editStacks[strResource] ?? _missingEditStack,
      ]);

  /// Returns whether a split changes nothing, because none of the resources of
  /// [element] can be split, and [next] is still the same element.
  ///
  /// Upstream tries again without end then, unless it asks the user each time.
  bool _isStuck(
    _WorkspaceStackElement element,
    _RemovedResources? ignoreResources,
    _StackElement? next,
  ) =>
      ignoreResources != null &&
      identical(next, element) &&
      element.strResources.every(ignoreResources.has);

  _WorkspaceVerificationError _tryToSplitAndUndo(
    String strResource,
    _WorkspaceStackElement element,
    _RemovedResources? ignoreResources,
    String message,
  ) {
    if (element.canSplit &&
        // This try is confirmed, so that nobody is asked about one with a group.
        !(element.groupId != 0 &&
            _isStuck(
              element,
              ignoreResources,
              _editStacks[strResource]?.closestPastElement,
            ))) {
      _splitPastWorkspaceElement(element, ignoreResources);
      _notificationService.warn(message);
      return _WorkspaceVerificationError(
        _undo(strResource, undoConfirmed: true),
      );
    }
    // Cannot safely split this workspace element => flush all undo/redo stacks
    element.strResources.forEach(_removeElements);
    _notificationService.warn(message);
    return const _WorkspaceVerificationError();
  }

  _WorkspaceVerificationError? _checkWorkspaceUndo(
    String strResource,
    _WorkspaceStackElement element,
    _EditStackSnapshot editStackSnapshot, {
    required bool checkInvalidatedResources,
  }) {
    if (element.removedResources case final removedResources?) {
      return _tryToSplitAndUndo(
        strResource,
        element,
        removedResources,
        // {0} is a label for an operation. {1} is another message.
        _kNls.localize(
          'cannotWorkspaceUndo',
          "Could not undo '{0}' across all files. {1}",
          [element.label, removedResources.createMessage()],
        ),
      );
    }
    if (element.invalidatedResources case final invalidatedResources?
        when checkInvalidatedResources) {
      return _tryToSplitAndUndo(
        strResource,
        element,
        invalidatedResources,
        // {0} is a label for an operation. {1} is another message.
        _kNls.localize(
          'cannotWorkspaceUndo',
          "Could not undo '{0}' across all files. {1}",
          [element.label, invalidatedResources.createMessage()],
        ),
      );
    }

    // this must be the last past element in all the impacted resources!
    final cannotUndoDueToResources = [
      for (final editStack in editStackSnapshot.editStacks)
        if (!identical(editStack.closestPastElement, element))
          editStack.resourceLabel,
    ];
    if (cannotUndoDueToResources.isNotEmpty) {
      return _tryToSplitAndUndo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceUndoDueToChanges',
          "Could not undo '{0}' across all files because changes were made to "
              '{1}',
          [element.label, cannotUndoDueToResources.join(', ')],
        ),
      );
    }

    final cannotLockDueToResources = [
      for (final editStack in editStackSnapshot.editStacks)
        if (editStack.locked) editStack.resourceLabel,
    ];
    if (cannotLockDueToResources.isNotEmpty) {
      return _tryToSplitAndUndo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceUndoDueToInProgressUndoRedo',
          "Could not undo '{0}' across all files because there is already an "
              'undo or redo operation running on {1}',
          [element.label, cannotLockDueToResources.join(', ')],
        ),
      );
    }

    // check if new stack elements were added in the meantime...
    if (!editStackSnapshot.isValid) {
      return _tryToSplitAndUndo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceUndoDueToInMeantimeUndoRedo',
          "Could not undo '{0}' across all files because an undo or redo "
              'operation occurred in the meantime',
          [element.label],
        ),
      );
    }

    return null;
  }

  FutureOr<void> _workspaceUndo(
    String strResource,
    _WorkspaceStackElement element, {
    required bool undoConfirmed,
  }) {
    final affectedEditStacks = _getAffectedEditStacks(element);
    final verificationError = _checkWorkspaceUndo(
      strResource,
      element,
      affectedEditStacks,
      // invalidated resources will be checked after the prepare call
      checkInvalidatedResources: false,
    );
    if (verificationError != null) {
      return verificationError.returnValue;
    }
    return _confirmAndExecuteWorkspaceUndo(
      strResource,
      element,
      affectedEditStacks,
      undoConfirmed: undoConfirmed,
    );
  }

  Future<void> _confirmAndExecuteWorkspaceUndo(
    String strResource,
    _WorkspaceStackElement element,
    _EditStackSnapshot editStackSnapshot, {
    required bool undoConfirmed,
  }) async {
    // Upstream looks for another element of the group that can be undone, but
    // also finds this one.
    if (element.canSplit && element.groupId == 0) {
      // this element can be split

      final result = await _dialogService.prompt<_UndoChoice>(
        message: _kNls.localize(
          'confirmWorkspace',
          "Would you like to undo '{0}' across all files?",
          [element.label],
        ),
        buttons: [
          (
            // {0} denotes a number that is > 1, && denotes a mnemonic
            label: _kNls.localize('ok', '&&Undo in {0} Files', [
              editStackSnapshot.editStacks.length,
            ]),
            value: .all,
          ),
          (
            // && denotes a mnemonic
            label: _kNls.localize('nok', 'Undo this &&File'),
            value: .thisFile,
          ),
        ],
        cancelValue: .cancel,
      );

      switch (result) {
        case .cancel:
          return;
        case .thisFile:
          _splitPastWorkspaceElement(element, null);
          return _undo(strResource, undoConfirmed: true);
        case .all:
      }

      // At this point, it is possible that the element has been made invalid in
      // the meantime (due to the confirmation await)
      final verificationError1 = _checkWorkspaceUndo(
        strResource,
        element,
        editStackSnapshot,
        // invalidated resources will be checked after the prepare call
        checkInvalidatedResources: false,
      );
      if (verificationError1 != null) {
        return verificationError1.returnValue;
      }
    }

    // prepare
    final IDisposable? cleanup;
    try {
      cleanup = await _invokeWorkspacePrepare(element);
    } catch (error, stackTrace) {
      return _onError(error, stackTrace, element);
    }

    // At this point, it is possible that the element has been made invalid in
    // the meantime (due to the prepare await)
    final verificationError2 = _checkWorkspaceUndo(
      strResource,
      element,
      editStackSnapshot,
      // now also check that there are no more invalidated resources
      checkInvalidatedResources: true,
    );
    if (verificationError2 != null) {
      cleanup?.dispose();
      return verificationError2.returnValue;
    }

    for (final editStack in editStackSnapshot.editStacks) {
      editStack.moveBackward(element);
    }
    return _safeInvokeWithLocks(
      element,
      element.actual.undo,
      editStackSnapshot,
      cleanup,
      () => _continueUndoInGroup(element.groupId, undoConfirmed: undoConfirmed),
    );
  }

  FutureOr<void> _resourceUndo(
    _ResourceEditStack editStack,
    _ResourceStackElement element, {
    required bool undoConfirmed,
  }) {
    if (!element.isValid) {
      // invalid element => immediately flush edit stack!
      editStack.flushAllElements();
      return null;
    }
    if (editStack.locked) {
      _notificationService.warn(
        // {0} is a label for an operation.
        _kNls.localize(
          'cannotResourceUndoDueToInProgressUndoRedo',
          "Could not undo '{0}' because there is already an undo or redo "
              'operation running.',
          [element.label],
        ),
      );
      return null;
    }
    return _invokeResourcePrepare(element, (cleanup) {
      editStack.moveBackward(element);
      return _safeInvokeWithLocks(
        element,
        element.actual.undo,
        _EditStackSnapshot([editStack]),
        cleanup,
        () =>
            _continueUndoInGroup(element.groupId, undoConfirmed: undoConfirmed),
      );
    });
  }

  /// Finds another element with the same [groupId] and with the highest
  /// `groupOrder` ready to be undone.
  _Match? _findClosestUndoElementInGroup(int groupId) => _findClosestElement(
    groupId,
    candidate: (editStack) => editStack.closestPastElement,
    idOf: (element) => element.groupId,
    order: (element) => element.groupOrder,
  );

  FutureOr<void> _continueUndoInGroup(
    int groupId, {
    required bool undoConfirmed,
  }) {
    if (_findClosestUndoElementInGroup(groupId) case final match?) {
      return _undo(match.strResource, undoConfirmed: undoConfirmed);
    }
  }

  @override
  FutureOr<void> undo(ResourceUri resource) =>
      _undo(getUriComparisonKey(resource));

  @override
  FutureOr<void> undoSource(UndoRedoSource source) {
    if (_findClosestUndoElementWithSource(source.id) case final match?) {
      return _undo(match.strResource, sourceId: source.id);
    }
  }

  FutureOr<void> _undo(
    String strResource, {
    int sourceId = 0,
    bool undoConfirmed = false,
  }) {
    final editStack = _editStacks[strResource];
    final element = editStack?.closestPastElement;
    if (editStack == null || element == null) {
      return null;
    }

    // If this element is a part of a group, we need to make sure undoing in a
    // group is in order
    final match = _findClosestUndoElementInGroup(element.groupId);
    if (match != null && !identical(element, match.element)) {
      // there is an element in the same group that should be undone before this
      // one
      return _undo(
        match.strResource,
        sourceId: sourceId,
        undoConfirmed: undoConfirmed,
      );
    }

    final shouldPromptForConfirmation =
        element.sourceId != sourceId || element.confirmBeforeUndo;
    if (shouldPromptForConfirmation && !undoConfirmed) {
      // Hit a different source or the element asks for prompt before undo,
      // prompt for confirmation
      return _confirmAndContinueUndo(strResource, sourceId, element);
    }

    return switch (element) {
      _WorkspaceStackElement() => _workspaceUndo(
        strResource,
        element,
        undoConfirmed: undoConfirmed,
      ),
      _ResourceStackElement() => _resourceUndo(
        editStack,
        element,
        undoConfirmed: undoConfirmed,
      ),
    };
  }

  Future<void> _confirmAndContinueUndo(
    String strResource,
    int sourceId,
    _StackElement element,
  ) async {
    final isConfirmed = await _dialogService.confirm(
      message: _kNls.localize(
        'confirmDifferentSource',
        "Would you like to undo '{0}'?",
        [element.label],
      ),
      // && denotes a mnemonic
      primaryButton: _kNls.localize('confirmDifferentSource.yes', '&&Yes'),
      cancelButton: _kNls.localize('confirmDifferentSource.no', 'No'),
    );

    if (!isConfirmed) {
      return;
    }

    return _undo(strResource, sourceId: sourceId, undoConfirmed: true);
  }

  /// Finds an element with [sourceId] and with the lowest `sourceOrder` ready
  /// to be redone.
  _Match? _findClosestRedoElementWithSource(int sourceId) =>
      _findClosestElement(
        sourceId,
        candidate: (editStack) => editStack.closestFutureElement,
        idOf: (element) => element.sourceId,
        order: (element) => -element.sourceOrder,
      );

  @override
  bool canRedo(ResourceUri resource) =>
      _editStacks[getUriComparisonKey(resource)]?.hasFutureElements ?? false;

  @override
  bool canRedoSource(UndoRedoSource source) =>
      _findClosestRedoElementWithSource(source.id) != null;

  _WorkspaceVerificationError _tryToSplitAndRedo(
    String strResource,
    _WorkspaceStackElement element,
    _RemovedResources? ignoreResources,
    String message,
  ) {
    final editStack = _editStacks[strResource];
    final next = editStack?.closestFutureElement;
    // A restored snapshot can remove the resource from the element, but leave the
    // element in the stack. Upstream tries it again without end.
    final isLeftOver =
        identical(next, element) &&
        (element.removedResources?.has(strResource) ?? false);
    if (element.canSplit &&
        (isLeftOver || !_isStuck(element, ignoreResources, next))) {
      _splitFutureWorkspaceElement(element, ignoreResources);
      _notificationService.warn(message);
      if (isLeftOver) {
        // What the snapshot kept can still be undone. The stack stays, also when
        // it is empty, for a call that waits for the user.
        editStack!.flushFutureElements();
        return const _WorkspaceVerificationError();
      }
      return _WorkspaceVerificationError(_redo(strResource));
    }
    // Cannot safely split this workspace element => flush all undo/redo stacks
    element.strResources.forEach(_removeElements);
    _notificationService.warn(message);
    return const _WorkspaceVerificationError();
  }

  _WorkspaceVerificationError? _checkWorkspaceRedo(
    String strResource,
    _WorkspaceStackElement element,
    _EditStackSnapshot editStackSnapshot, {
    required bool checkInvalidatedResources,
  }) {
    if (element.removedResources case final removedResources?) {
      return _tryToSplitAndRedo(
        strResource,
        element,
        removedResources,
        // {0} is a label for an operation. {1} is another message.
        _kNls.localize(
          'cannotWorkspaceRedo',
          "Could not redo '{0}' across all files. {1}",
          [element.label, removedResources.createMessage()],
        ),
      );
    }
    if (element.invalidatedResources case final invalidatedResources?
        when checkInvalidatedResources) {
      return _tryToSplitAndRedo(
        strResource,
        element,
        invalidatedResources,
        // {0} is a label for an operation. {1} is another message.
        _kNls.localize(
          'cannotWorkspaceRedo',
          "Could not redo '{0}' across all files. {1}",
          [element.label, invalidatedResources.createMessage()],
        ),
      );
    }

    // this must be the last future element in all the impacted resources!
    final cannotRedoDueToResources = [
      for (final editStack in editStackSnapshot.editStacks)
        if (!identical(editStack.closestFutureElement, element))
          editStack.resourceLabel,
    ];
    if (cannotRedoDueToResources.isNotEmpty) {
      return _tryToSplitAndRedo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceRedoDueToChanges',
          "Could not redo '{0}' across all files because changes were made to "
              '{1}',
          [element.label, cannotRedoDueToResources.join(', ')],
        ),
      );
    }

    final cannotLockDueToResources = [
      for (final editStack in editStackSnapshot.editStacks)
        if (editStack.locked) editStack.resourceLabel,
    ];
    if (cannotLockDueToResources.isNotEmpty) {
      return _tryToSplitAndRedo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceRedoDueToInProgressUndoRedo',
          "Could not redo '{0}' across all files because there is already an "
              'undo or redo operation running on {1}',
          [element.label, cannotLockDueToResources.join(', ')],
        ),
      );
    }

    // check if new stack elements were added in the meantime...
    if (!editStackSnapshot.isValid) {
      return _tryToSplitAndRedo(
        strResource,
        element,
        null,
        // {0} is a label for an operation. {1} is a list of filenames.
        _kNls.localize(
          'cannotWorkspaceRedoDueToInMeantimeUndoRedo',
          "Could not redo '{0}' across all files because an undo or redo "
              'operation occurred in the meantime',
          [element.label],
        ),
      );
    }

    return null;
  }

  FutureOr<void> _workspaceRedo(
    String strResource,
    _WorkspaceStackElement element,
  ) {
    final affectedEditStacks = _getAffectedEditStacks(element);
    final verificationError = _checkWorkspaceRedo(
      strResource,
      element,
      affectedEditStacks,
      // invalidated resources will be checked after the prepare call
      checkInvalidatedResources: false,
    );
    if (verificationError != null) {
      return verificationError.returnValue;
    }
    return _executeWorkspaceRedo(strResource, element, affectedEditStacks);
  }

  Future<void> _executeWorkspaceRedo(
    String strResource,
    _WorkspaceStackElement element,
    _EditStackSnapshot editStackSnapshot,
  ) async {
    // prepare
    final IDisposable? cleanup;
    try {
      cleanup = await _invokeWorkspacePrepare(element);
    } catch (error, stackTrace) {
      return _onError(error, stackTrace, element);
    }

    // At this point, it is possible that the element has been made invalid in
    // the meantime (due to the prepare await)
    final verificationError = _checkWorkspaceRedo(
      strResource,
      element,
      editStackSnapshot,
      // now also check that there are no more invalidated resources
      checkInvalidatedResources: true,
    );
    if (verificationError != null) {
      cleanup?.dispose();
      return verificationError.returnValue;
    }

    for (final editStack in editStackSnapshot.editStacks) {
      editStack.moveForward(element);
    }
    return _safeInvokeWithLocks(
      element,
      element.actual.redo,
      editStackSnapshot,
      cleanup,
      () => _continueRedoInGroup(element.groupId),
    );
  }

  FutureOr<void> _resourceRedo(
    _ResourceEditStack editStack,
    _ResourceStackElement element,
  ) {
    if (!element.isValid) {
      // invalid element => immediately flush edit stack!
      editStack.flushAllElements();
      return null;
    }
    if (editStack.locked) {
      _notificationService.warn(
        // {0} is a label for an operation.
        _kNls.localize(
          'cannotResourceRedoDueToInProgressUndoRedo',
          "Could not redo '{0}' because there is already an undo or redo "
              'operation running.',
          [element.label],
        ),
      );
      return null;
    }

    return _invokeResourcePrepare(element, (cleanup) {
      editStack.moveForward(element);
      return _safeInvokeWithLocks(
        element,
        element.actual.redo,
        _EditStackSnapshot([editStack]),
        cleanup,
        () => _continueRedoInGroup(element.groupId),
      );
    });
  }

  /// Finds another element with the same [groupId] and with the lowest
  /// `groupOrder` ready to be redone.
  _Match? _findClosestRedoElementInGroup(int groupId) => _findClosestElement(
    groupId,
    candidate: (editStack) => editStack.closestFutureElement,
    idOf: (element) => element.groupId,
    order: (element) => -element.groupOrder,
  );

  FutureOr<void> _continueRedoInGroup(int groupId) {
    if (_findClosestRedoElementInGroup(groupId) case final match?) {
      return _redo(match.strResource);
    }
  }

  @override
  FutureOr<void> redo(ResourceUri resource) =>
      _redo(getUriComparisonKey(resource));

  @override
  FutureOr<void> redoSource(UndoRedoSource source) {
    if (_findClosestRedoElementWithSource(source.id) case final match?) {
      return _redo(match.strResource);
    }
  }

  FutureOr<void> _redo(String strResource) {
    final editStack = _editStacks[strResource];
    final element = editStack?.closestFutureElement;
    if (editStack == null || element == null) {
      return null;
    }

    // If this element is a part of a group, we need to make sure redoing in a
    // group is in order
    final match = _findClosestRedoElementInGroup(element.groupId);
    if (match != null && !identical(element, match.element)) {
      // there is an element in the same group that should be redone before this
      // one
      return _redo(match.strResource);
    }

    return switch (element) {
      _WorkspaceStackElement() => _workspaceRedo(strResource, element),
      _ResourceStackElement() => _resourceRedo(editStack, element),
    };
  }
}
