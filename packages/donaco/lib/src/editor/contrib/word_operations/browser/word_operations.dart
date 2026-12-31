import 'package:meta/meta.dart';

import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/commands/replace_command.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_word_operations.dart';
import '../../../common/cursor_common.dart';

enum _Direction { left, right }

/// The word operations in the text of [editor]. [separators] take the place of
/// those that the user has set.
WordPartOperations _wordsOf(ICommandEditor editor, {String? separators}) {
  final config = editor.viewModel.cursorConfig;
  return WordPartOperations(
    .forSeparators(
      separators ?? config.wordSeparators,
      config.wordSegmenterLocales,
    ),
    editor.viewModel.model,
  );
}

/// Moves the cursors by [move]. With [_inSelectionMode] it selects the text on the
/// way.
abstract class const MoveWordCommand(
  super.id, {
  final bool _inSelectionMode = false,

  /// Whether it ignores the separators that the user has set. The commands for
  /// screen readers are tuned to what NVDA expects.
  final bool _usesDefaultSeparators = false,
}) extends SimpleEditorCommand {
  /// Where a cursor at [position] goes.
  @protected
  Position move(
    WordPartOperations words,
    Position position, {
    required bool hasMulticursor,
  });

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final words = _wordsOf(
      editor,
      separators: _usesDefaultSeparators
          ? EditorOption.wordSeparators.defaultValue
          : null,
    );
    final selections = viewModel.selections;
    final hasMulticursor = selections.length > 1;

    Selection moveIn(Selection selection) {
      final position = move(
        words,
        selection.position,
        hasMulticursor: hasMulticursor,
      );
      return Selection.fromPositions(
        _inSelectionMode ? selection.selectionStart : position,
        position,
      );
    }

    final result = [for (final selection in selections) moveIn(selection)];
    viewModel.model.pushStackElement();
    viewModel.setCursorStates(
      'moveWordCommand',
      .explicit,
      PartialModelCursorState.fromSelections(result),
    );
    if (result case [final only]) {
      viewModel.revealPosition(only.position, smooth: true);
    }
  }
}

class const _MoveByWordCommand(
  super.id,
  final _Direction _direction,
  final WordNavigationType _type, {
  super.inSelectionMode,
  super.usesDefaultSeparators,
}) extends MoveWordCommand {
  @override
  Position move(
    WordPartOperations words,
    Position position, {
    required bool hasMulticursor,
  }) => switch (_direction) {
    .left => words.moveWordLeft(
      position,
      _type,
      hasMulticursor: hasMulticursor,
    ),
    .right => words.moveWordRight(position, _type),
  };
}

bool _isWritable(ICommandEditor editor) =>
    !editor.viewModel.cursorConfig.readOnly;

/// Runs the command [id], which deletes what [rangeOf] has for each selection.
void _delete(
  String id,
  ICommandEditor editor,
  Range Function(Selection selection) rangeOf,
) {
  final commands = [
    for (final selection in editor.viewModel.selections)
      ReplaceCommand(rangeOf(selection), ''),
  ];
  editor
    ..pushUndoStop()
    ..executeCommands(id, commands)
    ..pushUndoStop();
}

/// Deletes what [rangeOf] has for each cursor. With [_whitespaceHeuristics] white
/// space of more than one character counts as a word.
abstract class const DeleteWordCommand(
  super.id, {
  final bool _whitespaceHeuristics = false,
}) extends SimpleEditorCommand {
  /// What to delete for [selection].
  @protected
  Range rangeOf(
    WordPartOperations words,
    Selection selection,
    DeleteWordContext context,
  );

  @override
  bool isEnabled(ICommandEditor editor) => _isWritable(editor);

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final config = viewModel.cursorConfig;
    final words = _wordsOf(editor);
    final context = DeleteWordContext(
      whitespaceHeuristics: _whitespaceHeuristics,
      autoClosingDelete: config.autoClosingDelete,
      autoClosingBrackets: config.autoClosingBrackets,
      autoClosingQuotes: config.autoClosingQuotes,
      autoClosingPairs: config.autoClosingPairs,
      autoClosedCharacters: viewModel.cursorAutoClosedCharacters,
    );
    _delete(id, editor, (selection) => rangeOf(words, selection, context));
  }
}

class const _DeleteByWordCommand(
  super.id,
  final _Direction _direction,
  final WordNavigationType _type, {
  super.whitespaceHeuristics,
}) extends DeleteWordCommand {
  @override
  Range rangeOf(
    WordPartOperations words,
    Selection selection,
    DeleteWordContext context,
  ) {
    final model = words.model;
    return switch (_direction) {
      .left =>
        words.deleteWordLeft(selection, context, _type) ??
            const Range(1, 1, 1, 1),
      .right =>
        words.deleteWordRight(selection, context, _type) ??
            Range.fromPositions(
              Position(
                model.lineCount,
                model.getLineMaxColumn(model.lineCount),
              ),
            ),
    };
  }
}

/// Deletes the word at each cursor. The argument says whether to leave the
/// white space around it; the settings write it as `{"onlyWord": true}`.
class const DeleteInsideWordCommand._(super.id) extends EditorCommand<bool> {
  @override
  bool isEnabled(ICommandEditor editor) => _isWritable(editor);

  @override
  ({bool arguments}) parseArguments(Object? json) => (
    arguments: switch (json) {
      {'onlyWord': final value} => isTruthy(value),
      _ => false,
    },
  );

  @override
  void run(ICommandEditor editor, bool arguments, String source) {
    final words = _wordsOf(editor);
    _delete(
      id,
      editor,
      (selection) => words.deleteInsideWord(selection, onlyWord: arguments),
    );
  }
}

/// The commands that move over words and delete them.
abstract final class WordCommands {
  static const cursorWordStartLeft = _MoveByWordCommand(
    'cursorWordStartLeft',
    .left,
    .wordStart,
  );
  static const cursorWordEndLeft = _MoveByWordCommand(
    'cursorWordEndLeft',
    .left,
    .wordEnd,
  );
  static const cursorWordLeft = _MoveByWordCommand(
    'cursorWordLeft',
    .left,
    .wordStartFast,
  );
  static const cursorWordStartLeftSelect = _MoveByWordCommand(
    'cursorWordStartLeftSelect',
    .left,
    .wordStart,
    inSelectionMode: true,
  );
  static const cursorWordEndLeftSelect = _MoveByWordCommand(
    'cursorWordEndLeftSelect',
    .left,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordLeftSelect = _MoveByWordCommand(
    'cursorWordLeftSelect',
    .left,
    .wordStartFast,
    inSelectionMode: true,
  );
  static const cursorWordAccessibilityLeft = _MoveByWordCommand(
    'cursorWordAccessibilityLeft',
    .left,
    .wordAccessibility,
    usesDefaultSeparators: true,
  );
  static const cursorWordAccessibilityLeftSelect = _MoveByWordCommand(
    'cursorWordAccessibilityLeftSelect',
    .left,
    .wordAccessibility,
    inSelectionMode: true,
    usesDefaultSeparators: true,
  );
  static const cursorWordStartRight = _MoveByWordCommand(
    'cursorWordStartRight',
    .right,
    .wordStart,
  );
  static const cursorWordEndRight = _MoveByWordCommand(
    'cursorWordEndRight',
    .right,
    .wordEnd,
  );
  static const cursorWordRight = _MoveByWordCommand(
    'cursorWordRight',
    .right,
    .wordEnd,
  );
  static const cursorWordStartRightSelect = _MoveByWordCommand(
    'cursorWordStartRightSelect',
    .right,
    .wordStart,
    inSelectionMode: true,
  );
  static const cursorWordEndRightSelect = _MoveByWordCommand(
    'cursorWordEndRightSelect',
    .right,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordRightSelect = _MoveByWordCommand(
    'cursorWordRightSelect',
    .right,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordAccessibilityRight = _MoveByWordCommand(
    'cursorWordAccessibilityRight',
    .right,
    .wordAccessibility,
    usesDefaultSeparators: true,
  );
  static const cursorWordAccessibilityRightSelect = _MoveByWordCommand(
    'cursorWordAccessibilityRightSelect',
    .right,
    .wordAccessibility,
    inSelectionMode: true,
    usesDefaultSeparators: true,
  );
  static const deleteWordStartLeft = _DeleteByWordCommand(
    'deleteWordStartLeft',
    .left,
    .wordStart,
  );
  static const deleteWordEndLeft = _DeleteByWordCommand(
    'deleteWordEndLeft',
    .left,
    .wordEnd,
  );
  static const deleteWordLeft = _DeleteByWordCommand(
    'deleteWordLeft',
    .left,
    .wordStart,
    whitespaceHeuristics: true,
  );
  static const deleteWordStartRight = _DeleteByWordCommand(
    'deleteWordStartRight',
    .right,
    .wordStart,
  );
  static const deleteWordEndRight = _DeleteByWordCommand(
    'deleteWordEndRight',
    .right,
    .wordEnd,
  );
  static const deleteWordRight = _DeleteByWordCommand(
    'deleteWordRight',
    .right,
    .wordEnd,
    whitespaceHeuristics: true,
  );
  static const deleteInsideWord = DeleteInsideWordCommand._('deleteInsideWord');

  static const List<EditorCommand<Object?>> all = [
    cursorWordStartLeft,
    cursorWordEndLeft,
    cursorWordLeft,
    cursorWordStartLeftSelect,
    cursorWordEndLeftSelect,
    cursorWordLeftSelect,
    cursorWordStartRight,
    cursorWordEndRight,
    cursorWordRight,
    cursorWordStartRightSelect,
    cursorWordEndRightSelect,
    cursorWordRightSelect,
    cursorWordAccessibilityLeft,
    cursorWordAccessibilityLeftSelect,
    cursorWordAccessibilityRight,
    cursorWordAccessibilityRightSelect,
    deleteWordStartLeft,
    deleteWordEndLeft,
    deleteWordLeft,
    deleteWordStartRight,
    deleteWordEndRight,
    deleteWordRight,
    deleteInsideWord,
  ];

  static const keyBindings = [
    KeyBinding(
      cursorWordLeft,
      [.new(.leftArrow, ctrlCmd: true)],
      mac: [.new(.leftArrow, alt: true)],
      weight: KeyBindingWeight.editorContrib,
      isOffForScreenReaderOnWindows: true,
    ),
    KeyBinding(
      cursorWordLeftSelect,
      [.new(.leftArrow, ctrlCmd: true, shift: true)],
      mac: [.new(.leftArrow, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
      isOffForScreenReaderOnWindows: true,
    ),
    KeyBinding(
      cursorWordEndRight,
      [.new(.rightArrow, ctrlCmd: true)],
      mac: [.new(.rightArrow, alt: true)],
      weight: KeyBindingWeight.editorContrib,
      isOffForScreenReaderOnWindows: true,
    ),
    KeyBinding(
      cursorWordEndRightSelect,
      [.new(.rightArrow, ctrlCmd: true, shift: true)],
      mac: [.new(.rightArrow, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
      isOffForScreenReaderOnWindows: true,
    ),
    KeyBinding(
      deleteWordLeft,
      [.new(.backspace, ctrlCmd: true)],
      mac: [.new(.backspace, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      deleteWordRight,
      [.new(.delete, ctrlCmd: true)],
      mac: [.new(.delete, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
