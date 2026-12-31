import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/position.dart';
import '../../../common/cursor/cursor_move_operations.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';
import 'move_caret_command.dart';

/// Moves the selected text by one character, as a step of its own to undo.
class const MoveSelectedTextCommand._(super.id, {required final bool _isLeft})
    extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final (:edits, :selections) = moveSelectedText(
      viewModel.model,
      viewModel.selections,
      isLeft: _isLeft,
    );
    editor.pushUndoStop();
    if (edits.isNotEmpty) {
      editor.executeEdits(id, edits, selections);
      viewModel.revealAllCursors(source, horizontally: true);
    }
    editor.pushUndoStop();
  }
}

/// Exchanges the two characters around each cursor and goes behind them, or the two
/// before it at the end of a line, as a step of its own to undo. The line break
/// before a line counts as a character.
class const TransposeLettersCommand._(super.id) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final ICursorViewModel(:model, :selections) = editor.viewModel;
    final commands = [
      for (final selection in selections)
        selection.isEmpty ? _transposeAt(model, selection.position) : null,
    ];
    // Not even an end of the step before it.
    if (commands.every((command) => command == null)) return;
    editor
      ..pushUndoStop()
      ..executeCommands(id, commands)
      ..pushUndoStop();
  }

  static ICommand? _transposeAt(ITextModel model, Position position) {
    final Position(:lineNumber, :column) = position;
    final lastColumn = model.getLineMaxColumn(lineNumber);
    // Before the first character of the text, or behind the only one of its line.
    if (lineNumber == 1 && (column == 1 || (column == 2 && lastColumn == 2))) {
      return null;
    }
    final end = column == lastColumn
        ? position
        : rightPosition(model, position);
    final middle = leftPosition(model, end);
    final start = leftPosition(model, middle);
    String between(Position start, Position end) =>
        model.getValueInRange(.fromPositions(start, end));
    return ReplaceCommand(
      .fromPositions(start, end),
      between(middle, end) + between(start, middle),
    );
  }
}

/// The commands that move text around the cursors.
abstract final class CaretCommands {
  // The two names have a letter too many in VS Code.
  static const moveSelectedTextLeft = MoveSelectedTextCommand._(
    'editor.action.moveCarretLeftAction',
    isLeft: true,
  );
  static const moveSelectedTextRight = MoveSelectedTextCommand._(
    'editor.action.moveCarretRightAction',
    isLeft: false,
  );
  static const transposeLetters = TransposeLettersCommand._(
    'editor.action.transposeLetters',
  );

  static const all = <EditorCommand<Object?>>[
    moveSelectedTextLeft,
    moveSelectedTextRight,
    transposeLetters,
  ];

  static const keyBindings = [
    KeyBinding(
      transposeLetters,
      [],
      mac: [.new(.keyT, winCtrl: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
