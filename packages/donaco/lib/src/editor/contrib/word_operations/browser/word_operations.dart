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
WordOperations _wordsOf(ICommandEditor editor, {String? separators}) {
  final config = editor.viewModel.cursorConfig;
  return WordOperations(
    .forSeparators(
      separators ?? config.wordSeparators,
      config.wordSegmenterLocales,
    ),
    editor.viewModel.model,
  );
}

/// Moves the cursors over a word. With [_inSelectionMode] it selects the text
/// on the way.
class const MoveWordCommand._(
  super.id,
  final _Direction _direction,
  final WordNavigationType _type, {
  final bool _inSelectionMode = false,

  /// Whether it ignores the separators that the user has set. The commands for
  /// screen readers are tuned to what NVDA expects.
  final bool _usesDefaultSeparators = false,
}) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments) {
    final viewModel = editor.viewModel;
    final words = _wordsOf(
      editor,
      separators: _usesDefaultSeparators
          ? EditorOption.wordSeparators.defaultValue
          : null,
    );
    final selections = viewModel.selections;
    final hasMulticursor = selections.length > 1;

    Selection move(Selection selection) {
      final position = switch (_direction) {
        .left => words.moveWordLeft(
          selection.position,
          _type,
          hasMulticursor: hasMulticursor,
        ),
        .right => words.moveWordRight(selection.position, _type),
      };
      return Selection.fromPositions(
        _inSelectionMode ? selection.selectionStart : position,
        position,
      );
    }

    final result = [for (final selection in selections) move(selection)];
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

/// Deletes from each cursor over a word. With [_whitespaceHeuristics] white
/// space of more than one character counts as a word.
class const DeleteWordCommand._(
  super.id,
  final _Direction _direction,
  final WordNavigationType _type, {
  final bool _whitespaceHeuristics = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) => _isWritable(editor);

  @override
  void run(ICommandEditor editor, void arguments) {
    final viewModel = editor.viewModel;
    final config = viewModel.cursorConfig;
    final model = viewModel.model;
    final words = _wordsOf(editor);
    final context = DeleteWordContext(
      whitespaceHeuristics: _whitespaceHeuristics,
      autoClosingDelete: config.autoClosingDelete,
      autoClosingBrackets: config.autoClosingBrackets,
      autoClosingQuotes: config.autoClosingQuotes,
      autoClosingPairs: config.autoClosingPairs,
      autoClosedCharacters: viewModel.cursorAutoClosedCharacters,
    );
    _delete(
      id,
      editor,
      (selection) => switch (_direction) {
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
      },
    );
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
      {'onlyWord': final value} => _isOn(value),
      _ => false,
    },
  );

  /// As JavaScript takes a value for true.
  static bool _isOn(Object? value) =>
      !const [null, false, 0, ''].contains(value) &&
      !(value is double && value.isNaN);

  @override
  void run(ICommandEditor editor, bool arguments) {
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
  static const cursorWordStartLeft = MoveWordCommand._(
    'cursorWordStartLeft',
    .left,
    .wordStart,
  );
  static const cursorWordEndLeft = MoveWordCommand._(
    'cursorWordEndLeft',
    .left,
    .wordEnd,
  );
  static const cursorWordLeft = MoveWordCommand._(
    'cursorWordLeft',
    .left,
    .wordStartFast,
  );
  static const cursorWordStartLeftSelect = MoveWordCommand._(
    'cursorWordStartLeftSelect',
    .left,
    .wordStart,
    inSelectionMode: true,
  );
  static const cursorWordEndLeftSelect = MoveWordCommand._(
    'cursorWordEndLeftSelect',
    .left,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordLeftSelect = MoveWordCommand._(
    'cursorWordLeftSelect',
    .left,
    .wordStartFast,
    inSelectionMode: true,
  );
  static const cursorWordAccessibilityLeft = MoveWordCommand._(
    'cursorWordAccessibilityLeft',
    .left,
    .wordAccessibility,
    usesDefaultSeparators: true,
  );
  static const cursorWordAccessibilityLeftSelect = MoveWordCommand._(
    'cursorWordAccessibilityLeftSelect',
    .left,
    .wordAccessibility,
    inSelectionMode: true,
    usesDefaultSeparators: true,
  );
  static const cursorWordStartRight = MoveWordCommand._(
    'cursorWordStartRight',
    .right,
    .wordStart,
  );
  static const cursorWordEndRight = MoveWordCommand._(
    'cursorWordEndRight',
    .right,
    .wordEnd,
  );
  static const cursorWordRight = MoveWordCommand._(
    'cursorWordRight',
    .right,
    .wordEnd,
  );
  static const cursorWordStartRightSelect = MoveWordCommand._(
    'cursorWordStartRightSelect',
    .right,
    .wordStart,
    inSelectionMode: true,
  );
  static const cursorWordEndRightSelect = MoveWordCommand._(
    'cursorWordEndRightSelect',
    .right,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordRightSelect = MoveWordCommand._(
    'cursorWordRightSelect',
    .right,
    .wordEnd,
    inSelectionMode: true,
  );
  static const cursorWordAccessibilityRight = MoveWordCommand._(
    'cursorWordAccessibilityRight',
    .right,
    .wordAccessibility,
    usesDefaultSeparators: true,
  );
  static const cursorWordAccessibilityRightSelect = MoveWordCommand._(
    'cursorWordAccessibilityRightSelect',
    .right,
    .wordAccessibility,
    inSelectionMode: true,
    usesDefaultSeparators: true,
  );
  static const deleteWordStartLeft = DeleteWordCommand._(
    'deleteWordStartLeft',
    .left,
    .wordStart,
  );
  static const deleteWordEndLeft = DeleteWordCommand._(
    'deleteWordEndLeft',
    .left,
    .wordEnd,
  );
  static const deleteWordLeft = DeleteWordCommand._(
    'deleteWordLeft',
    .left,
    .wordStart,
    whitespaceHeuristics: true,
  );
  static const deleteWordStartRight = DeleteWordCommand._(
    'deleteWordStartRight',
    .right,
    .wordStart,
  );
  static const deleteWordEndRight = DeleteWordCommand._(
    'deleteWordEndRight',
    .right,
    .wordEnd,
  );
  static const deleteWordRight = DeleteWordCommand._(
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
