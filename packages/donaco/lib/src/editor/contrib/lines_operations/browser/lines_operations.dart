import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/core/range.dart';
import '../../../common/cursor/cursor_type_edit_operations.dart';
import '../../../common/cursor/cursor_type_operations.dart';
import '../../../common/editor_common.dart';
import 'copy_lines_command.dart';
import 'move_lines_command.dart';

/// Changes the lines of the cursors, as a step of its own to undo.
class const LinesCommand._(
  super.id,
  final List<ICommand> Function(ICommandEditor editor) _getCommands, {

  /// Whether what is typed afterwards is another step to undo.
  final bool _endsUndoStep = true,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    editor
      ..pushUndoStop()
      ..executeCommands(id, _getCommands(editor));
    if (_endsUndoStep) editor.pushUndoStop();
  }
}

List<ICommand> _copyLinesUp(ICommandEditor editor) =>
    _copyLines(editor, isCopyingDown: false);

List<ICommand> _copyLinesDown(ICommandEditor editor) =>
    _copyLines(editor, isCopyingDown: true);

/// In the order of the text, so that the first cursor in it becomes the primary
/// one, as upstream.
List<ICommand> _copyLines(
  ICommandEditor editor, {
  required bool isCopyingDown,
}) {
  final selections = editor.viewModel.selections;
  final order = [for (var i = 0; i < selections.length; i++) i]
    ..sort((a, b) {
      final result = Range.compareRangesUsingStarts(
        selections[a],
        selections[b],
      );
      return result == 0 ? a - b : result;
    });

  // Of the selections that would copy the same line, the one that was there first
  // does it.
  final ignored = <int>{};
  var previous = order.first;
  for (final current in order.skip(1)) {
    if (selections[previous].endLineNumber !=
        selections[current].startLineNumber) {
      continue;
    }
    if (previous < current) {
      ignored.add(current);
    } else {
      ignored.add(previous);
      previous = current;
    }
  }
  return [
    for (final i in order)
      CopyLinesCommand(
        selections[i],
        isCopyingDown: isCopyingDown,
        isNoop: ignored.contains(i),
      ),
  ];
}

List<ICommand> _duplicateSelection(ICommandEditor editor) => [
  for (final selection in editor.viewModel.selections)
    selection.isEmpty
        ? CopyLinesCommand(selection, isCopyingDown: true)
        : ReplaceCommandThatSelectsText(
            Range.fromPositions(selection.endPosition),
            editor.viewModel.model.getValueInRange(selection),
          ),
];

List<ICommand> _moveLinesUp(ICommandEditor editor) =>
    _moveLines(editor, isMovingDown: false);

List<ICommand> _moveLinesDown(ICommandEditor editor) =>
    _moveLines(editor, isMovingDown: true);

List<ICommand> _moveLines(ICommandEditor editor, {required bool isMovingDown}) {
  final config = editor.viewModel.cursorConfig;
  return [
    for (final selection in editor.viewModel.selections)
      MoveLinesCommand(
        selection,
        config.languageConfigurationService,
        isMovingDown: isMovingDown,
        autoIndent: config.autoIndent,
      ),
  ];
}

TypeOperations _typeOperations(ICommandEditor editor) =>
    TypeOperations(editor.viewModel.cursorConfig, editor.viewModel.model);

List<ICommand> _indentLines(ICommandEditor editor) =>
    _typeOperations(editor).indent(editor.viewModel.selections);

List<ICommand> _outdentLines(ICommandEditor editor) =>
    _typeOperations(editor).outdent(editor.viewModel.selections);

EnterOperation _enterOperation(ICommandEditor editor) =>
    EnterOperation(editor.viewModel.cursorConfig, editor.viewModel.model);

List<ICommand> _insertLineBefore(ICommandEditor editor) =>
    _enterOperation(editor).insertLineBefore(editor.viewModel.selections);

List<ICommand> _insertLineAfter(ICommandEditor editor) =>
    _enterOperation(editor).insertLineAfter(editor.viewModel.selections);

/// The commands that copy, move and indent whole lines.
abstract final class LinesCommands {
  static const copyLinesUp = LinesCommand._(
    'editor.action.copyLinesUpAction',
    _copyLinesUp,
  );
  static const copyLinesDown = LinesCommand._(
    'editor.action.copyLinesDownAction',
    _copyLinesDown,
  );

  /// Copies what is selected behind itself, or the line of a cursor.
  static const duplicateSelection = LinesCommand._(
    'editor.action.duplicateSelection',
    _duplicateSelection,
  );
  static const moveLinesUp = LinesCommand._(
    'editor.action.moveLinesUpAction',
    _moveLinesUp,
  );
  static const moveLinesDown = LinesCommand._(
    'editor.action.moveLinesDownAction',
    _moveLinesDown,
  );
  static const indentLines = LinesCommand._(
    'editor.action.indentLines',
    _indentLines,
  );
  static const outdentLines = LinesCommand._(
    'editor.action.outdentLines',
    _outdentLines,
  );
  static const insertLineBefore = LinesCommand._(
    'editor.action.insertLineBefore',
    _insertLineBefore,
    endsUndoStep: false,
  );
  static const insertLineAfter = LinesCommand._(
    'editor.action.insertLineAfter',
    _insertLineAfter,
    endsUndoStep: false,
  );

  static const all = [
    copyLinesUp,
    copyLinesDown,
    duplicateSelection,
    moveLinesUp,
    moveLinesDown,
    indentLines,
    outdentLines,
    insertLineBefore,
    insertLineAfter,
  ];

  static const keyBindings = [
    KeyBinding(
      copyLinesUp,
      [.new(.upArrow, alt: true, shift: true)],
      linux: [.new(.upArrow, ctrlCmd: true, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      copyLinesDown,
      [.new(.downArrow, alt: true, shift: true)],
      linux: [.new(.downArrow, ctrlCmd: true, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(moveLinesUp, [
      .new(.upArrow, alt: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(moveLinesDown, [
      .new(.downArrow, alt: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(insertLineBefore, [
      .new(.enter, ctrlCmd: true, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(insertLineAfter, [
      .new(.enter, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
