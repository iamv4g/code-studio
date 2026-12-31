import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/letter_case.dart' as letter_case;
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/commands/trim_trailing_whitespace_command.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_type_edit_operations.dart';
import '../../../common/cursor/cursor_type_operations.dart';
import '../../../common/cursor/cursor_word_operations.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';
import 'change_case.dart' as change_case;
import 'copy_lines_command.dart';
import 'line_edits.dart' as line_edits;
import 'line_edits.dart' show EditsWithCursors, sortLines, transposeLetters;
import 'move_lines_command.dart';

/// Changes the lines of the cursors, as a step of its own to undo.
class const LinesCommand._(
  super.id,
  final List<ICommand?> Function(ICommandEditor editor) _getCommands, {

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

/// Changes the lines of the cursors by edits, as a step of its own to undo.
class const LineEditsCommand._(
  super.id,
  final EditsWithCursors? Function(ITextModel model, List<Selection> selections)
  _getEdits, {

  /// Whether the view scrolls to where the cursors are afterwards.
  final bool _revealsCursors = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    if (_getEdits(viewModel.model, viewModel.selections) case (
      :final edits,
      :final selections,
    )) {
      editor
        ..pushUndoStop()
        ..executeEdits(id, edits, selections);
      if (_revealsCursors) {
        viewModel.revealAllCursors(kProgramSource, horizontally: true);
      }
      editor.pushUndoStop();
    }
  }
}

/// Sorts the lines of the selections, or all of them, as a step of its own to undo.
///
/// An application that wants another order than a dictionary in English has, such as
/// that of its user's language, makes one with [compare] and with an id of its own.
class const SortLinesEditorCommand(
  super.id, {
  required final bool isDescending,
  final Comparator<String>? compare,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final commands = sortLines(
      viewModel.model,
      viewModel.selections,
      isDescending: isDescending,
      compare: compare,
    );
    // Not even an end of the step before it.
    if (commands.every((command) => command == null)) return;
    editor
      ..pushUndoStop()
      ..executeCommands(id, commands)
      ..pushUndoStop();
  }
}

/// Deletes the white space at the end of all lines.
///
/// Its argument is whether the cursors stay where they are, with what is before
/// them; the settings write it as `{"reason": "auto-save"}`.
class const TrimTrailingWhitespaceEditorCommand._(super.id)
    extends EditorCommand<bool> {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  ({bool arguments}) parseArguments(Object? json) => (
    arguments: switch (json) {
      {'reason': 'auto-save'} => true,
      _ => false,
    },
  );

  @override
  void run(ICommandEditor editor, bool arguments, String source) {
    final selections = editor.viewModel.selections;
    // VS Code has it on, so that it is on without the setting.
    final trimsStrings = switch (editor.getSetting(
      'files.trimTrailingWhitespaceInRegexAndStrings',
    )) {
      null => true,
      final value => isTruthy(value),
    };
    editor
      ..pushUndoStop()
      ..executeCommands(id, [
        TrimTrailingWhitespaceCommand(selections.first, [
          if (arguments)
            for (final selection in selections) selection.position,
        ], trimInRegexesAndStrings: trimsStrings),
        // One command does it for all of the cursors.
        for (final _ in selections.skip(1)) null,
      ])
      ..pushUndoStop();
  }
}

/// Writes what is selected in another way, or the word of a cursor, as a step of its
/// own to undo.
class const CaseCommand._(super.id, final String Function(String text) _change)
    extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    editor
      ..pushUndoStop()
      ..executeEdits(id, [
        for (final range in _rangesOf(viewModel))
          .new(
            range: range,
            text: _change(viewModel.model.getValueInRange(range)),
          ),
      ])
      ..pushUndoStop();
  }

  /// In the order of the text. Those that overlap are one, such as the same word
  /// for two cursors.
  static List<Range> _rangesOf(ICursorViewModel viewModel) {
    final config = viewModel.cursorConfig;
    final words = WordOperations(
      .forSeparators(config.wordSeparators, config.wordSegmenterLocales),
      viewModel.model,
    );
    final ranges = <Range>[
      for (final selection in viewModel.selections)
        if (!selection.isEmpty)
          selection
        else if (words.getWordAtPosition(selection.position) case final word?)
          Range(
            selection.positionLineNumber,
            word.startColumn,
            selection.positionLineNumber,
            word.endColumn,
          ),
    ];
    mergeSort(ranges, compare: Range.compareRangesUsingStarts);
    final result = <Range>[];
    for (final range in ranges) {
      if (result.lastOrNull case final last? when last.isIntersecting(range)) {
        result.last = last.plusRange(range);
      } else {
        result.add(range);
      }
    }
    return result;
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
    ignored.add(math.max(previous, current));
    previous = math.min(previous, current);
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

List<ICommand?> _transpose(ICommandEditor editor) =>
    transposeLetters(editor.viewModel.model, editor.viewModel.selections);

/// The commands for whole lines, and for what is beside a cursor in its line.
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
  static const deleteLines = LineEditsCommand._(
    'editor.action.deleteLines',
    line_edits.deleteLines,
    revealsCursors: true,
  );
  static const deleteAllLeft = LineEditsCommand._(
    'deleteAllLeft',
    line_edits.deleteAllLeft,
  );
  static const deleteAllRight = LineEditsCommand._(
    'deleteAllRight',
    line_edits.deleteAllRight,
  );
  static const joinLines = LineEditsCommand._(
    'editor.action.joinLines',
    line_edits.joinLines,
  );

  /// Without a selection of several lines it is all of the text, as for the next.
  static const reverseLines = LineEditsCommand._(
    'editor.action.reverseLines',
    line_edits.reverseLines,
  );
  static const deleteDuplicateLines = LineEditsCommand._(
    'editor.action.removeDuplicateLines',
    line_edits.deleteDuplicateLines,
  );
  static const transposeLetters = LinesCommand._(
    'editor.action.transpose',
    _transpose,
  );
  static const trimTrailingWhitespace = TrimTrailingWhitespaceEditorCommand._(
    'editor.action.trimTrailingWhitespace',
  );

  static const sortLinesAscending = SortLinesEditorCommand(
    'editor.action.sortLinesAscending',
    isDescending: false,
  );
  static const sortLinesDescending = SortLinesEditorCommand(
    'editor.action.sortLinesDescending',
    isDescending: true,
  );
  static const toUpperCase = CaseCommand._(
    'editor.action.transformToUppercase',
    letter_case.toUpperCase,
  );
  static const toLowerCase = CaseCommand._(
    'editor.action.transformToLowercase',
    letter_case.toLowerCase,
  );
  static const toTitleCase = CaseCommand._(
    'editor.action.transformToTitlecase',
    change_case.toTitleCase,
  );
  static const toSnakeCase = CaseCommand._(
    'editor.action.transformToSnakecase',
    change_case.toSnakeCase,
  );
  static const toCamelCase = CaseCommand._(
    'editor.action.transformToCamelcase',
    change_case.toCamelCase,
  );
  static const toPascalCase = CaseCommand._(
    'editor.action.transformToPascalcase',
    change_case.toPascalCase,
  );
  static const toKebabCase = CaseCommand._(
    'editor.action.transformToKebabcase',
    change_case.toKebabCase,
  );

  static const all = <EditorCommand<Object?>>[
    copyLinesUp,
    copyLinesDown,
    duplicateSelection,
    moveLinesUp,
    moveLinesDown,
    indentLines,
    outdentLines,
    insertLineBefore,
    insertLineAfter,
    deleteLines,
    deleteAllLeft,
    deleteAllRight,
    joinLines,
    reverseLines,
    deleteDuplicateLines,
    transposeLetters,
    trimTrailingWhitespace,
    sortLinesAscending,
    sortLinesDescending,
    toUpperCase,
    toLowerCase,
    toTitleCase,
    toSnakeCase,
    toCamelCase,
    toPascalCase,
    toKebabCase,
  ];

  static const keyBindings = [
    KeyBinding(trimTrailingWhitespace, [
      .new(.keyK, ctrlCmd: true, then: .new(.keyX, ctrlCmd: true)),
    ], weight: KeyBindingWeight.editorContrib),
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
    KeyBinding(indentLines, [
      .new(.bracketRight, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(outdentLines, [
      .new(.bracketLeft, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(insertLineBefore, [
      .new(.enter, ctrlCmd: true, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(insertLineAfter, [
      .new(.enter, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(deleteLines, [
      .new(.keyK, ctrlCmd: true, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(
      deleteAllLeft,
      [],
      mac: [.new(.backspace, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      deleteAllRight,
      [],
      mac: [.new(.keyK, winCtrl: true), .new(.delete, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      joinLines,
      [],
      mac: [.new(.keyJ, winCtrl: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
