import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_word_operations.dart';
import '../../word_operations/browser/word_operations.dart';

/// Moves the cursors over a part of a word, such as `Case` in `camelCaseWord`.
class const _MoveWordPartCommand(
  super.id, {
  required final bool _isLeft,
  super.inSelectionMode,
}) extends MoveWordCommand {
  @override
  Position move(
    WordPartOperations words,
    Position position, {
    required bool hasMulticursor,
  }) => _isLeft
      ? words.moveWordPartLeft(position, hasMulticursor: hasMulticursor)
      : words.moveWordPartRight(position);
}

/// Deletes from each cursor over a part of a word.
class const _DeleteWordPartCommand(super.id, {required final bool _isLeft})
    extends DeleteWordCommand {
  this : super(whitespaceHeuristics: true);

  @override
  Range rangeOf(
    WordPartOperations words,
    Selection selection,
    DeleteWordContext context,
  ) => _isLeft
      ? words.deleteWordPartLeft(selection, context)
      : words.deleteWordPartRight(selection, context);
}

/// The commands that move over the parts of words and delete them.
abstract final class WordPartCommands {
  static const cursorWordPartLeft = _MoveWordPartCommand(
    'cursorWordPartLeft',
    isLeft: true,
  );
  static const cursorWordPartLeftSelect = _MoveWordPartCommand(
    'cursorWordPartLeftSelect',
    isLeft: true,
    inSelectionMode: true,
  );
  static const cursorWordPartRight = _MoveWordPartCommand(
    'cursorWordPartRight',
    isLeft: false,
  );
  static const cursorWordPartRightSelect = _MoveWordPartCommand(
    'cursorWordPartRightSelect',
    isLeft: false,
    inSelectionMode: true,
  );
  static const deleteWordPartLeft = _DeleteWordPartCommand(
    'deleteWordPartLeft',
    isLeft: true,
  );
  static const deleteWordPartRight = _DeleteWordPartCommand(
    'deleteWordPartRight',
    isLeft: false,
  );

  static const List<EditorCommand<Object?>> all = [
    cursorWordPartLeft,
    cursorWordPartLeftSelect,
    cursorWordPartRight,
    cursorWordPartRightSelect,
    deleteWordPartLeft,
    deleteWordPartRight,
    // Their names in older versions, which settings can still have.
    _MoveWordPartCommand('cursorWordPartStartLeft', isLeft: true),
    _MoveWordPartCommand(
      'cursorWordPartStartLeftSelect',
      isLeft: true,
      inSelectionMode: true,
    ),
  ];

  static const keyBindings = [
    KeyBinding(
      cursorWordPartLeft,
      [],
      mac: [.new(.leftArrow, winCtrl: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      cursorWordPartLeftSelect,
      [],
      mac: [.new(.leftArrow, winCtrl: true, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      cursorWordPartRight,
      [],
      mac: [.new(.rightArrow, winCtrl: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      cursorWordPartRightSelect,
      [],
      mac: [.new(.rightArrow, winCtrl: true, alt: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      deleteWordPartLeft,
      [],
      mac: [.new(.backspace, winCtrl: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      deleteWordPartRight,
      [],
      mac: [.new(.delete, winCtrl: true, alt: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
