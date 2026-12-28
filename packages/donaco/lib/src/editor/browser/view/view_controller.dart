import '../../../base/common/platform.dart';
import '../../../base/common/strings.dart';
import '../../common/config/editor_options.dart';
import '../../common/core/position.dart';
import '../../common/core/selection.dart';
import '../../common/cursor/cursor_type_edit_operations.dart' show ReplacedText;
import '../../common/editor_common.dart';
import '../../common/model.dart';
import '../core_commands.dart';
import '../editor_extensions.dart';

/// A press of a button of the mouse, or a move while it is held.
class const MouseDispatchData({
  /// Where the mouse is in the view.
  required final Position position,

  /// The column in the view under the mouse, which can be behind the end of the
  /// line. The first is 1.
  required final int mouseColumn,

  /// Whether to scroll to the cursor afterwards.
  final bool reveals = true,

  /// Whether the button was pressed on the numbers of the lines.
  final bool startedOnLineNumbers = false,

  /// Whether the selection goes on to [position]: the mouse is dragged, or Shift
  /// was held when the button was pressed.
  final bool inSelectionMode = false,

  /// 1 for a click, 2 for a double click, and so on.
  final int mouseDownCount = 1,
  final bool altKey = false,
  final bool ctrlKey = false,
  final bool metaKey = false,
  final bool shiftKey = false,

  /// Whether it is the button in the middle and not the left one.
  final bool middleButton = false,

  /// Whether the mouse is on text that is not in the model.
  final bool onInjectedText = false,
});

/// What the keyboard does to the text of an editor.
abstract interface class ICommandDelegate {
  void type(String text);

  /// Puts [text] in the place of some characters around the cursor and moves it
  /// by [positionDelta] afterwards. With [replaced] only where that text is.
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
  });

  void startComposition();
  void endComposition();

  /// [multicursorText] has the text of each cursor if there were more than one
  /// when it was copied, and [mode] its language if that is known.
  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    String? mode,
    bool isBlock,
  });
  void cut();
}

/// Turns what the user does with the mouse into the commands of the editor.
class ViewController(final ICommandEditor _editor) {
  /// Selects [selection] of the text, for the keyboard.
  void setSelection(Selection selection) =>
      CoreNavigationCommands.setSelection.execute(_editor, selection);

  /// Puts the cursor at [viewPosition].
  void moveTo(Position viewPosition, {bool reveals = true}) =>
      _move(CoreNavigationCommands.moveTo, viewPosition, reveals: reveals);

  void dispatchMouse(MouseDispatchData data) {
    final MouseDispatchData(
      :position,
      :reveals,
      inSelectionMode: isDrag,
      :mouseDownCount,
    ) = data;
    final (:addsCursor, :hasOtherModifier) = _readModifiers(data);

    if (data.middleButton && !_hasSelectionClipboard) {
      // With this option the contribution that scrolls takes the button.
      if (!_getOption(.scrollOnMiddleClick)) {
        _selectColumns(data, continues: isDrag);
      }
      return;
    }
    if (data.startedOnLineNumbers) {
      // The whole line counts, also when the mouse is on the text by now.
      if (addsCursor && !isDrag) {
        _createCursor(position, wholeLine: true);
      } else {
        _move(
          switch ((addsCursor, isDrag)) {
            (true, _) => CoreNavigationCommands.lastCursorLineSelect,
            (false, true) => CoreNavigationCommands.lineSelectDrag,
            (false, false) => CoreNavigationCommands.lineSelect,
          },
          position,
          reveals: reveals,
        );
      }
      return;
    }
    switch (mouseDownCount) {
      case >= 4:
        CoreNavigationCommands.selectAll.execute(_editor, null, kMouseSource);
      case 3:
        _move(
          switch ((addsCursor, isDrag)) {
            (true, true) => CoreNavigationCommands.lastCursorLineSelectDrag,
            (true, false) => CoreNavigationCommands.lastCursorLineSelect,
            (false, true) => CoreNavigationCommands.lineSelectDrag,
            (false, false) => CoreNavigationCommands.lineSelect,
          },
          position,
          reveals: reveals,
        );
      case 2:
        if (data.onInjectedText) return;
        if (!addsCursor && !isDrag) {
          if (_findBlock(position) case final block?) {
            CoreNavigationCommands.setSelection.execute(
              _editor,
              block,
              kMouseSource,
            );
            return;
          }
        }
        _move(
          switch ((addsCursor, isDrag)) {
            (true, _) => CoreNavigationCommands.lastCursorWordSelect,
            (false, true) => CoreNavigationCommands.wordSelectDrag,
            (false, false) => CoreNavigationCommands.wordSelect,
          },
          position,
          reveals: reveals,
        );
      default:
        if (addsCursor) {
          // With another key beside it the click belongs to something else, such
          // as the one that opens a link.
          if (hasOtherModifier) return;
          if (data.shiftKey) {
            _selectColumns(data, continues: true);
          } else if (isDrag) {
            _move(
              CoreNavigationCommands.lastCursorMoveToSelect,
              position,
              reveals: reveals,
            );
          } else {
            _createCursor(position, wholeLine: false);
          }
        } else if (!isDrag) {
          moveTo(position, reveals: reveals);
        } else if (data.altKey || _getOption(.columnSelection)) {
          _selectColumns(data, continues: true);
        } else {
          _move(
            CoreNavigationCommands.moveToSelect,
            position,
            reveals: reveals,
          );
        }
    }
  }

  T _getOption<T>(EditorOption<T> option) =>
      _editor.viewModel.getEditorOption(option);

  /// Whether the middle button pastes what is selected.
  bool get _hasSelectionClipboard =>
      operatingSystem == .linux && _getOption(.selectionClipboard);

  /// Whether the key that adds a cursor is held, and whether another one is.
  /// Shift does not count.
  ({bool addsCursor, bool hasOtherModifier}) _readModifiers(
    MouseDispatchData data,
  ) {
    final MouseDispatchData(:altKey, :ctrlKey, :metaKey) = data;
    return switch (_getOption(.multiCursorModifier)) {
      .alt => (addsCursor: altKey, hasOtherModifier: ctrlKey || metaKey),
      .ctrlCmd when operatingSystem == .macintosh => (
        addsCursor: metaKey,
        hasOtherModifier: ctrlKey || altKey,
      ),
      .ctrlCmd => (addsCursor: ctrlKey, hasOtherModifier: altKey || metaKey),
    };
  }

  /// The place in the text. One in the indentation of a wrapped line becomes the
  /// first of the line, here and where the commands check the place in the view.
  Position _toModel(Position viewPosition) => _editor
      .viewModel
      .coordinatesConverter
      .convertViewPositionToModelPosition(viewPosition);

  void _move(
    EditorCommand<MoveToArguments> command,
    Position viewPosition, {
    required bool reveals,
  }) {
    command.execute(
      _editor,
      MoveToArguments(
        position: _toModel(viewPosition),
        viewPosition: viewPosition,
        reveals: reveals,
      ),
      kMouseSource,
    );
  }

  void _createCursor(Position viewPosition, {required bool wholeLine}) {
    CoreNavigationCommands.createCursor.execute(
      _editor,
      CreateCursorArguments(
        position: _toModel(viewPosition),
        viewPosition: viewPosition,
        wholeLine: wholeLine,
      ),
      kMouseSource,
    );
  }

  void _selectColumns(MouseDispatchData data, {required bool continues}) {
    CoreNavigationCommands.columnSelect.execute(
      _editor,
      ColumnSelectArguments(
        position: _toModel(data.position),
        viewPosition: data.position,
        mouseColumn: data.mouseColumn,
        continues: continues,
      ),
      kMouseSource,
    );
  }

  /// What is between two brackets or quotes, if [viewPosition] is on the inner
  /// side of one of them.
  Selection? _findBlock(Position viewPosition) {
    if (!_getOption(.doubleClickSelectsBlock)) return null;
    final position = _toModel(viewPosition);
    return _findBracketContent(position) ?? _findStringContent(position);
  }

  Selection? _findBracketContent(Position position) {
    final brackets = _editor.viewModel.model.bracketPairs;
    // Behind an opening bracket. In front of the first column is none.
    final before = position.copyWith(column: position.column - 1);
    if (brackets.matchBracket(before) case (final open, final close)
        when open.endPosition == position) {
      return .fromPositions(position, close.startPosition);
    }
    // Before a closing bracket
    if (brackets.matchBracket(position) case (final open, final close)
        when close.startPosition == position) {
      return .fromPositions(open.endPosition, position);
    }
    return null;
  }

  Selection? _findStringContent(Position position) {
    final Position(:lineNumber, :column) = position;
    final ITextModel(:tokenization) = _editor.viewModel.model;
    if (!tokenization.hasAccurateTokensForLine(lineNumber)) {
      if (!tokenization.isCheapToTokenize(lineNumber)) return null;
      tokenization.forceTokenization(lineNumber);
    }

    final tokens = tokenization.getLineTokens(lineNumber);
    var first = tokens.findTokenIndexAtOffset(column - 1);
    var last = first;
    while (first > 0 && tokens.getStandardTokenType(first - 1) == .string) {
      first--;
    }
    // Behind the last token the type is .other.
    while (tokens.getStandardTokenType(last + 1) == .string) {
      last++;
    }
    final start = tokens.getStartOffset(first);
    final end = tokens.getEndOffset(last);
    if (column != start + 2 && column != end) return null;

    // Some themes and languages have the quotes in tokens of their own, or
    // divide the text.
    final line = _editor.viewModel.model.getLineContent(lineNumber);
    // A faulty tokenizer says that it reaches beyond the line.
    if (end > line.length ||
        !const ['"', "'", '`'].contains(line[start]) ||
        line[end - 1] != line[start] ||
        containsRtl(line.substring(start, end))) {
      return null;
    }
    // A quote alone is both ends, and is selected from the right to the left.
    return Selection(lineNumber, start + 2, lineNumber, end);
  }
}
