import 'dart:async';

import '../../../base/common/lifecycle.dart';
import '../../../base/common/uri.dart';

/// Something that can be undone and redone.
sealed class UndoRedoElement {
  /// A user presentable label. May be localized.
  String get label;

  /// A code describing the operation. Will not be localized.
  String get code;

  /// Whether to ask the user before this element is undone.
  bool get confirmBeforeUndo;

  FutureOr<void> undo();

  FutureOr<void> redo();
}

/// An element that changes one resource.
abstract interface class IResourceUndoRedoElement implements UndoRedoElement {
  ResourceUri get resource;
}

/// An element that can change several resources.
abstract interface class IWorkspaceUndoRedoElement implements UndoRedoElement {
  List<ResourceUri> get resources;

  /// Splits this element into one for each resource. Null if that cannot be
  /// done.
  List<IResourceUndoRedoElement> Function()? get split;

  /// Runs before [undo] or [redo].
  ///
  /// This is a good place to prepare everything such that the calls to [undo]
  /// or [redo] are synchronous. A disposable that is returned is disposed of
  /// after them.
  FutureOr<IDisposable?> prepareUndoRedo();
}

typedef PastFutureElements = ({
  List<UndoRedoElement> past,
  List<UndoRedoElement> future,
});

abstract interface class IUriComparisonKeyComputer {
  String getComparisonKey(ResourceUri uri);
}

class const ResourceEditStackSnapshot(
  final ResourceUri resource,
  final List<int> elements,
);

/// Elements that are undone and redone together.
class UndoRedoGroup._(final int id) {
  new() : this._(++_lastId);

  static int _lastId = 0;
  int _order = 1;

  int nextOrder() => id == 0 ? 0 : _order++;

  static final none = UndoRedoGroup._(0);
}

/// Where elements come from, to undo and redo only those.
class UndoRedoSource._(final int id) {
  new() : this._(++_lastId);

  static int _lastId = 0;
  int _order = 1;

  int nextOrder() => id == 0 ? 0 : _order++;

  static final none = UndoRedoSource._(0);
}

abstract interface class IUndoRedoService {
  /// Register an URI -> string hasher.
  /// This is useful for making multiple URIs share the same undo-redo stack.
  IDisposable registerUriComparisonKeyComputer(
    String scheme,
    IUriComparisonKeyComputer uriComparisonKeyComputer,
  );

  /// Get the hash used internally for a certain URI.
  /// This uses any registered [IUriComparisonKeyComputer].
  String getUriComparisonKey(ResourceUri resource);

  /// Add a new element to the `undo` stack.
  /// This will destroy the `redo` stack.
  void pushElement(
    UndoRedoElement element, {
    UndoRedoGroup? group,
    UndoRedoSource? source,
  });

  /// Get the last pushed element for a resource.
  /// If the last pushed element has been undone, returns null.
  UndoRedoElement? getLastElement(ResourceUri resource);

  /// Get all the elements associated with a resource.
  /// This includes the past and the future.
  PastFutureElements getElements(ResourceUri resource);

  /// Validate or invalidate stack elements associated with a resource.
  void setElementsValidFlag(
    ResourceUri resource,
    bool Function(UndoRedoElement element) filter, {
    required bool isValid,
  });

  /// Remove elements that target [resource].
  void removeElements(ResourceUri resource);

  /// Create a snapshot of the current elements on the undo-redo stack for a
  /// resource.
  ResourceEditStackSnapshot createSnapshot(ResourceUri resource);

  /// Attempt (as best as possible) to restore a certain snapshot previously
  /// created with [createSnapshot] for a resource.
  void restoreSnapshot(ResourceEditStackSnapshot snapshot);

  bool canUndo(ResourceUri resource);

  bool canUndoSource(UndoRedoSource source);

  /// Undoes the last element of [resource].
  ///
  /// It is done when this returns, unless the user has to be asked or an
  /// element needs time. Then the result is a future.
  FutureOr<void> undo(ResourceUri resource);

  /// Undoes the last element from [source], as [undo] does.
  FutureOr<void> undoSource(UndoRedoSource source);

  bool canRedo(ResourceUri resource);

  bool canRedoSource(UndoRedoSource source);

  /// Redoes the last undone element of [resource], as [undo] does.
  FutureOr<void> redo(ResourceUri resource);

  /// Redoes the last undone element from [source], as [undo] does.
  FutureOr<void> redoSource(UndoRedoSource source);
}
