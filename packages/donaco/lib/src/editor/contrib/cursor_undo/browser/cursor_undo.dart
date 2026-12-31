import 'package:collection/collection.dart';

import '../../../../base/common/lifecycle.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/selection.dart';
import '../../../common/view_model_event_dispatcher.dart';

/// A class and no record: to take the first of 50 records out of a list is 28 µs on the
/// VM, which asks for the type of each one that it moves, and that with every key.
class const _Place({
  required final List<Selection> selections,
  required final double scrollTop,
  required final double scrollLeft,
});

/// Where the cursors of one editor were, until its text changes.
class CursorUndo(final CodeEditor _editor) extends Disposable {
  static const contribution = EditorContribution(CursorUndo.new);

  static const _maxLength = 50;
  static const _equality = ListEquality<Selection>();

  this {
    registerDisposable(_editor.onDidChangeText.listen((_) => _forget()));
    registerDisposable(_editor.onDidChangeContent.listen((_) => _forget()));
    registerDisposable(_editor.onDidChangeCursor.listen(_remember));
  }

  final List<_Place> _before = [];
  final List<_Place> _after = [];
  bool _isMoving = false;

  void _forget() {
    _before.clear();
    _after.clear();
  }

  void _remember(CursorStateChangedEvent event) {
    final CursorStateChangedEvent(:oldSelections) = event;
    if (_isMoving ||
        oldSelections == null ||
        event.oldModelVersionId != event.modelVersionId ||
        _equality.equals(_before.lastOrNull?.selections, oldSelections)) {
      return;
    }
    if (_before.length == _maxLength) _before.removeAt(0);
    _before.add(_placeOf(oldSelections));
    _after.clear();
  }

  _Place _placeOf(List<Selection> selections) => .new(
    selections: selections,
    scrollTop: _editor.scrollTop.toDouble(),
    scrollLeft: _editor.scrollLeft.toDouble(),
  );

  /// Puts the cursors and the text in view back to where they were.
  void undo() => _move(from: _before, to: _after);

  /// Takes the last [undo] back.
  void redo() => _move(from: _after, to: _before);

  void _move({required List<_Place> from, required List<_Place> to}) {
    if (from.isEmpty) return;
    to.add(_placeOf(_editor.selections));
    final _Place(:selections, :scrollTop, :scrollLeft) = from.removeLast();
    _isMoving = true;
    try {
      _editor
        ..setSelections(selections)
        ..scrollTo(top: scrollTop, left: scrollLeft);
    } finally {
      _isMoving = false;
    }
  }
}

class const _CursorUndoCommand(
  super.id,
  final void Function(CursorUndo places) _run,
) extends SimpleEditorCommand {
  /// Also with nothing to undo, so that its key does nothing else then.
  @override
  bool isEnabled(ICommandEditor editor) =>
      editor.getContribution(CursorUndo.contribution) != null;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    if (editor.getContribution(CursorUndo.contribution) case final places?) {
      _run(places);
    }
  }
}

/// The commands that move the cursors back to where they were.
abstract final class CursorUndoCommands {
  static const EditorCommand<void> cursorUndo = _CursorUndoCommand(
    'cursorUndo',
    _undo,
  );
  static const EditorCommand<void> cursorRedo = _CursorUndoCommand(
    'cursorRedo',
    _redo,
  );

  static void _undo(CursorUndo places) => places.undo();
  static void _redo(CursorUndo places) => places.redo();

  static const all = [cursorUndo, cursorRedo];

  static const keyBindings = [
    KeyBinding(cursorUndo, [
      .new(.keyU, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
