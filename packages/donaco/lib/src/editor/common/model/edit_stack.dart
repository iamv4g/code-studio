import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';

import '../../../base/common/errors.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/path.dart';
import '../../../base/common/uri.dart';
import '../../../nls.dart';
import '../../../platform/undo_redo/common/undo_redo.dart';
import '../core/edit_operation.dart';
import '../core/selection.dart';
import '../core/text_change.dart';
import '../model.dart';
import '../text_model_edit_source.dart';

/// The length of the part of a long text of which characters are deleted.
const _kCutLength = 256;

const _kNls = Nls('vs/editor/common/model/editStack');

/// The changes of a [SingleModelEditStackElement]: open for more, or as bytes.
sealed class _EditStackData;

/// The bytes take less memory than the changes.
class _SerializedEditStackData(SingleModelEditStackData data)
    implements _EditStackData {
  static const _isWeb = bool.fromEnvironment('dart.library.js_interop');

  /// What [SingleModelEditStackData.serialize] gave, as a [Uint8List] on the VM
  /// and as a [ByteBuffer] on the web. There a list is an object of its own of
  /// about 100 bytes beside its buffer. The list spans all of the buffer.
  final Object _kept = _isWeb ? data.serialize().buffer : data.serialize();

  Uint8List get bytes => switch (_kept) {
    final ByteBuffer buffer => buffer.asUint8List(),
    final kept => kept as Uint8List,
  };
}

/// The changes of one model between two versions, with the state of the cursors
/// before and after them.
class SingleModelEditStackData({
  required final int beforeVersionId,
  required var int afterVersionId,
  required final EndOfLineSequence beforeEol,
  required var EndOfLineSequence afterEol,
  required final List<Selection>? beforeCursorState,
  required var List<Selection>? afterCursorState,
  required List<TextChange> changes,
}) implements _EditStackData {
  List<TextChange> _changes = changes;

  /// The parts of the new text of the last change while someone types at its
  /// end, or null.
  List<String>? _typed;
  int _typedLength = 0;

  /// Whether [_changes] went through [compressConsecutiveTextChanges]. The
  /// changes of the first edit can still have some without effect.
  bool _isCompressed = false;

  List<TextChange> get changes {
    if (_typed case final typed?) {
      final last = _changes.last;
      // Somebody else may have the list.
      _changes = [
        ..._changes.take(_changes.length - 1),
        TextChange(last.oldPosition, '', last.newPosition, typed.join()),
      ];
      _typed = null;
    }
    return _changes;
  }

  /// Adds [textChanges] if they only replace the end of what the last change
  /// has inserted, by a character or, with an input method, by other ones.
  ///
  /// The result is that of [compressConsecutiveTextChanges], which would copy
  /// the whole text for each character.
  bool _appendTyped(List<TextChange> textChanges) {
    if (_changes.isEmpty ||
        _changes.length > 1 && !_isCompressed ||
        textChanges.length != 1) {
      return false;
    }
    final last = _changes.last;
    final next = textChanges.single;
    final length = _typed == null ? last.newLength : _typedLength;
    final newLength = length - next.oldLength + next.newLength;
    if (last.oldText.isNotEmpty ||
        next.oldPosition < last.newPosition ||
        next.oldEnd != last.newPosition + length ||
        // Then nothing of the change is left.
        newLength == 0) {
      return false;
    }
    final typed = _typed ??= [last.newText];
    for (var left = next.oldLength; left > 0;) {
      final part = typed.removeLast();
      final kept = part.length - left;
      // To delete a long text from its end then copies it once in a while, not
      // for each character.
      final cut = kept - _kCutLength;
      if (cut > 0) {
        typed.add(part.substring(0, cut));
      }
      if (kept > 0) {
        typed.add(part.substring(math.max(0, cut), kept));
      }
      left -= part.length;
    }
    typed.add(next.newText);
    _typedLength = newLength;
    return true;
  }

  factory create(ITextModel model, List<Selection>? beforeCursorState) {
    final alternativeVersionId = model.alternativeVersionId;
    final eol = model.endOfLineSequence;
    return SingleModelEditStackData(
      beforeVersionId: alternativeVersionId,
      afterVersionId: alternativeVersionId,
      beforeEol: eol,
      afterEol: eol,
      beforeCursorState: beforeCursorState,
      afterCursorState: beforeCursorState,
      changes: [],
    );
  }

  /// Reads what [serialize] has written. A state of the cursors that was null
  /// is an empty list.
  factory deserialize(Uint8List source) {
    final data = ByteData.sublistView(source);
    final (selections: beforeCursorState, end: afterStart) = _readSelections(
      data,
      10,
    );
    final (selections: afterCursorState, end: changesStart) = _readSelections(
      data,
      afterStart,
    );
    var offset = changesStart + 4;
    final changes = <TextChange>[];
    for (var i = data.getUint32(changesStart); i > 0; i--) {
      final (:change, :end) = TextChange.read(source, offset);
      changes.add(change);
      offset = end;
    }
    return SingleModelEditStackData(
      beforeVersionId: data.getUint32(0),
      afterVersionId: data.getUint32(4),
      beforeEol: .values[data.getUint8(8)],
      afterEol: .values[data.getUint8(9)],
      beforeCursorState: beforeCursorState,
      afterCursorState: afterCursorState,
      changes: changes,
    );
  }

  void append(
    List<TextChange> textChanges, {
    required EndOfLineSequence afterEol,
    required int afterVersionId,
    required List<Selection>? afterCursorState,
  }) {
    if (textChanges.isNotEmpty) {
      if (!_appendTyped(textChanges)) {
        _isCompressed = _changes.isNotEmpty;
        _changes = compressConsecutiveTextChanges(changes, textChanges);
      }
    }
    this.afterEol = afterEol;
    this.afterVersionId = afterVersionId;
    this.afterCursorState = afterCursorState;
  }

  static int _writeSelectionsSize(List<Selection>? selections) =>
      4 + 4 * 4 * (selections?.length ?? 0);

  static int _writeSelections(
    ByteData b,
    List<Selection>? selections,
    int offset,
  ) {
    b.setUint32(offset, selections?.length ?? 0);
    offset += 4;
    for (final selection in selections ?? const <Selection>[]) {
      b
        ..setUint32(offset, selection.selectionStartLineNumber)
        ..setUint32(offset + 4, selection.selectionStartColumn)
        ..setUint32(offset + 8, selection.positionLineNumber)
        ..setUint32(offset + 12, selection.positionColumn);
      offset += 16;
    }
    return offset;
  }

  static ({List<Selection> selections, int end}) _readSelections(
    ByteData b,
    int offset,
  ) {
    final count = b.getUint32(offset);
    offset += 4;
    return (
      selections: [
        for (var i = offset; i < offset + 16 * count; i += 16)
          Selection(
            b.getUint32(i),
            b.getUint32(i + 4),
            b.getUint32(i + 8),
            b.getUint32(i + 12),
          ),
      ],
      end: offset + 16 * count,
    );
  }

  Uint8List serialize() {
    final necessarySize =
        4 // beforeVersionId
        +
        4 // afterVersionId
        +
        1 // beforeEol
        +
        1 // afterEol
        +
        _writeSelectionsSize(beforeCursorState) +
        _writeSelectionsSize(afterCursorState) +
        4 // change count
        +
        changes.fold<int>(0, (size, change) => size + change.writeSize);

    final b = Uint8List(necessarySize);
    final data = ByteData.sublistView(b)
      ..setUint32(0, beforeVersionId)
      ..setUint32(4, afterVersionId)
      ..setUint8(8, beforeEol.index)
      ..setUint8(9, afterEol.index);
    var offset = _writeSelections(data, beforeCursorState, 10);
    offset = _writeSelections(data, afterCursorState, offset);
    data.setUint32(offset, changes.length);
    offset += 4;
    for (final change in changes) {
      offset = change.write(b, offset);
    }
    return b;
  }
}

/// Prepares the models of an element before it is undone or redone.
abstract interface class IUndoRedoDelegate {
  FutureOr<IDisposable?> prepareUndoRedo(MultiModelEditStackElement element);
}

/// An element of the undo service with changes of text models.
sealed class EditStackElement {
  bool matchesResource(ResourceUri resource);

  /// Takes [model] for the changes of its resource.
  void setModel(ITextModel model);

  /// Lets go of the model of [resource], which is disposed of. Until there is
  /// another one its changes cannot be undone.
  void releaseModel(ResourceUri resource);

  /// Whether the next changes of [model] can become a part of this element.
  bool canAppend(ITextModel model);

  void append(
    ITextModel model,
    List<TextChange> textChanges, {
    required EndOfLineSequence afterEol,
    required int afterVersionId,
    required List<Selection>? afterCursorState,
  });

  /// Ends this element, so that the next changes make a new one.
  void close();

  void open();

  /// About how many bytes the changes of [resource] take.
  int heapSize(ResourceUri resource);
}

class SingleModelEditStackElement._(
  @override final String label,
  @override final String code,
  var ITextModel? _model,
  var ResourceUri _resource,
  var _EditStackData _data,
) extends EditStackElement implements IResourceUndoRedoElement {
  new(
    String label,
    String code,
    ITextModel model,
    List<Selection>? beforeCursorState,
  ) : this._(
        label,
        code,
        model,
        model.uri,
        SingleModelEditStackData.create(model, beforeCursorState),
      );

  /// The model of [resource], or null when it was released.
  ITextModel? get model => _model;

  @override
  ResourceUri get resource => _resource;

  @override
  bool get confirmBeforeUndo => false;

  @override
  String toString() => _opened.changes.join(', ');

  @override
  bool matchesResource(ResourceUri resource) => _resource == resource;

  @override
  void setModel(ITextModel model) {
    _model = model;
    _resource = model.uri;
  }

  @override
  void releaseModel(ResourceUri resource) {
    _model = null;
    _resource = resource;
  }

  @override
  bool canAppend(ITextModel model) =>
      identical(_model, model) && _data is SingleModelEditStackData;

  @override
  void append(
    ITextModel model,
    List<TextChange> textChanges, {
    required EndOfLineSequence afterEol,
    required int afterVersionId,
    required List<Selection>? afterCursorState,
  }) {
    if (_data case final SingleModelEditStackData data) {
      data.append(
        textChanges,
        afterEol: afterEol,
        afterVersionId: afterVersionId,
        afterCursorState: afterCursorState,
      );
    }
  }

  SingleModelEditStackData get _opened => switch (_data) {
    final SingleModelEditStackData data => data,
    _SerializedEditStackData(:final bytes) => .deserialize(bytes),
  };

  /// Closes this element and returns its bytes.
  Uint8List _close() {
    final data = switch (_data) {
      final SingleModelEditStackData data => _SerializedEditStackData(data),
      final _SerializedEditStackData data => data,
    };
    _data = data;
    return data.bytes;
  }

  @override
  void close() => _close();

  @override
  void open() => _data = _opened;

  /// Closes this element and returns its changes with its model.
  (ITextModel, SingleModelEditStackData) _read() {
    final model = _model;
    if (model == null) {
      throw StateError('Invalid SingleModelEditStackElement');
    }
    return (model, .deserialize(_close()));
  }

  @override
  void undo() {
    final (model, data) = _read();
    model.applyUndo(
      data.changes,
      data.beforeEol,
      data.beforeVersionId,
      data.beforeCursorState,
      fromAlternativeVersionId: data.afterVersionId,
    );
  }

  @override
  void redo() {
    final (model, data) = _read();
    model.applyRedo(
      data.changes,
      data.afterEol,
      data.afterVersionId,
      data.afterCursorState,
      fromAlternativeVersionId: data.beforeVersionId,
    );
  }

  @override
  int heapSize(ResourceUri resource) => _close().length + 168 /*heap overhead*/;
}

/// Changes of several models that are undone and redone together.
class MultiModelEditStackElement(
  @override final String label,
  @override final String code,
  List<SingleModelEditStackElement> editStackElements,
) extends EditStackElement implements IWorkspaceUndoRedoElement {
  bool _isOpen = true;

  final List<SingleModelEditStackElement> _editStackElementsArr = [
    ...editStackElements,
  ];
  final Map<ResourceUri, SingleModelEditStackElement> _editStackElementsMap = {
    for (final element in editStackElements) element.resource: element,
  };

  /// Prepares the models before [undo] and [redo].
  IUndoRedoDelegate? delegate;

  @override
  List<ResourceUri> get resources => [
    for (final element in _editStackElementsArr) element.resource,
  ];

  @override
  bool get confirmBeforeUndo => false;

  @override
  FutureOr<IDisposable?> prepareUndoRedo() => delegate?.prepareUndoRedo(this);

  /// The resources whose model was released.
  List<ResourceUri> get missingModels => [
    for (final element in _editStackElementsArr)
      if (element.model == null) element.resource,
  ];

  @override
  bool matchesResource(ResourceUri resource) =>
      _editStackElementsMap.containsKey(resource);

  @override
  void setModel(ITextModel model) =>
      _editStackElementsMap[model.uri]?.setModel(model);

  @override
  void releaseModel(ResourceUri resource) =>
      _editStackElementsMap[resource]?.releaseModel(resource);

  @override
  bool canAppend(ITextModel model) =>
      _isOpen && (_editStackElementsMap[model.uri]?.canAppend(model) ?? false);

  @override
  void append(
    ITextModel model,
    List<TextChange> textChanges, {
    required EndOfLineSequence afterEol,
    required int afterVersionId,
    required List<Selection>? afterCursorState,
  }) => _editStackElementsMap[model.uri]!.append(
    model,
    textChanges,
    afterEol: afterEol,
    afterVersionId: afterVersionId,
    afterCursorState: afterCursorState,
  );

  @override
  void close() => _isOpen = false;

  /// Does nothing: this element cannot be opened again.
  @override
  void open() {}

  @override
  void undo() {
    _isOpen = false;

    for (final element in _editStackElementsArr) {
      element.undo();
    }
  }

  @override
  void redo() {
    for (final element in _editStackElementsArr) {
      element.redo();
    }
  }

  @override
  int heapSize(ResourceUri resource) =>
      _editStackElementsMap[resource]?.heapSize(resource) ?? 0;

  @override
  List<IResourceUndoRedoElement> Function() get split =>
      () => _editStackElementsArr;

  @override
  String toString() {
    final elements = _editStackElementsArr.map(
      (element) =>
          '${PathStyle.posix.basename(element.resource.path)}: $element',
    );
    return '{${elements.join(', ')}}';
  }
}

/// Puts the changes of a model on the stack of the undo service.
class EditStack(
  final ITextModel _model,
  final IUndoRedoService _undoRedoService,
) {
  EditStackElement? get _lastElement =>
      switch (_undoRedoService.getLastElement(_model.uri)) {
        final EditStackElement element => element,
        _ => null,
      };

  void pushStackElement() => _lastElement?.close();

  void popStackElement() => _lastElement?.open();

  void clear() => _undoRedoService.removeElements(_model.uri);

  EditStackElement _getOrCreateEditStackElement(
    List<Selection>? beforeCursorState,
    UndoRedoGroup? group,
  ) {
    if (_lastElement case final lastElement?
        when lastElement.canAppend(_model)) {
      return lastElement;
    }
    final newElement = SingleModelEditStackElement(
      _kNls.localize('edit', 'Typing'),
      'undoredo.textBufferEdit',
      _model,
      beforeCursorState,
    );
    _undoRedoService.pushElement(newElement, group: group);
    return newElement;
  }

  void pushEol(EndOfLineSequence eol) {
    final editStackElement = _getOrCreateEditStackElement(null, null);
    _model.setEol(eol);
    _append(editStackElement, const [], null);
  }

  void _append(
    EditStackElement element,
    List<TextChange> textChanges,
    List<Selection>? afterCursorState,
  ) => element.append(
    _model,
    textChanges,
    afterEol: _model.endOfLineSequence,
    afterVersionId: _model.alternativeVersionId,
    afterCursorState: afterCursorState,
  );

  List<Selection>? pushEditOperation(
    List<Selection>? beforeCursorState,
    List<SingleEditOperation> editOperations,
    CursorStateComputer? cursorStateComputer, {
    UndoRedoGroup? group,
    TextModelEditSource? reason,
  }) {
    final editStackElement = _getOrCreateEditStackElement(
      beforeCursorState,
      group,
    );
    final inverseEditOperations = _model.applyEdits(
      editOperations,
      computeUndoEdits: true,
      reason: reason ?? .pushEditOperation,
    )!;
    if (_model.isDisposed) {
      return null; // By who heard of what the edit changes in the view.
    }
    final afterCursorState = _computeCursorState(
      cursorStateComputer,
      inverseEditOperations,
    );
    final textChanges = [
      for (final operation in inverseEditOperations) operation.textChange,
    ];
    // Changes at the same place keep their order.
    mergeSort(
      textChanges,
      compare: (a, b) => a.oldPosition.compareTo(b.oldPosition),
    );
    _append(editStackElement, textChanges, afterCursorState);
    return afterCursorState;
  }

  static List<Selection>? _computeCursorState(
    CursorStateComputer? cursorStateComputer,
    List<ValidEditOperation> inverseEditOperations,
  ) {
    try {
      return cursorStateComputer?.call(inverseEditOperations);
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
      return null;
    }
  }
}
