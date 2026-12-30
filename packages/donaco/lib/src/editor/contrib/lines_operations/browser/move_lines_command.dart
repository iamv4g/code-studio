import '../../../../base/common/strings.dart' as strings;
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages/auto_indent.dart';
import '../../../common/languages/enter_action.dart';
import '../../../common/languages/language_configuration.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/model.dart';
import '../../../common/tokens/line_tokens.dart';
import '../../indentation/common/indent_utils.dart';

/// Moves the lines of [_selection] over the line below or above them, and gives
/// them the indentation of the new place if [_autoIndent] is
/// [EditorAutoIndentStrategy.full].
class MoveLinesCommand(
  final Selection _selection,
  final ILanguageConfigurationService _languageConfigurationService, {
  required final bool _isMovingDown,
  required final EditorAutoIndentStrategy _autoIndent,
}) implements ICommand {
  String? _selectionId;

  /// Whether the selection ends at the start of the line below those that move.
  bool _movesEndPositionDown = false;

  /// Whether the selection ended in an indentation that is gone.
  bool _shrinksEnd = false;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    if (_isMovingDown
        ? _selection.endLineNumber == model.lineCount
        : _selection.startLineNumber == 1) {
      _selectionId = builder.trackSelection(_selection);
      return;
    }

    var selection = _selection;
    if (selection.startLineNumber < selection.endLineNumber &&
        selection.endColumn == 1) {
      _movesEndPositionDown = true;
      final line = selection.endLineNumber - 1;
      selection = selection.setEndPosition(line, model.getLineMaxColumn(line));
    }

    final line = selection.startLineNumber;
    if (line == selection.endLineNumber && model.getLineMaxColumn(line) == 1) {
      selection = _moveEmptyLine(model, builder, line);
    } else {
      final move = _Move(
        model,
        builder,
        selection,
        _autoIndent,
        _languageConfigurationService,
      );
      _isMovingDown ? move.down() : move.up();
      _shrinksEnd = move.shrinksEnd;
    }
    _selectionId = builder.trackSelection(selection);
  }

  /// Puts the text of the other line into the empty one. Returns the cursor.
  Selection _moveEmptyLine(
    ITextModel model,
    IEditOperationBuilder builder,
    int line,
  ) {
    final otherLine = _isMovingDown ? line + 1 : line - 1;
    final otherMaxColumn = model.getLineMaxColumn(otherLine);
    if (otherMaxColumn == 1) {
      // Both are empty. An edit that does nothing, so that the model runs it
      builder.addEditOperation(const Range(1, 1, 1, 1), null);
    } else {
      builder
        ..addEditOperation(
          Range(line, 1, line, 1),
          model.getLineContent(otherLine),
        )
        ..addEditOperation(
          Range(otherLine, 1, otherLine, otherMaxColumn),
          null,
        );
    }
    return Selection(otherLine, 1, otherLine, 1);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    final result = helper.getTrackedSelection(_selectionId!);
    if (_movesEndPositionDown) {
      return result.setEndPosition(result.endLineNumber + 1, 1);
    }
    if (_shrinksEnd && result.startLineNumber < result.endLineNumber) {
      return result.setEndPosition(result.endLineNumber, 2);
    }
    return result;
  }
}

/// The edits of one [MoveLinesCommand] for the lines of [_selection].
class _Move(
  final ITextModel _model,
  final IEditOperationBuilder _builder,
  final Selection _selection,
  final EditorAutoIndentStrategy _autoIndent,
  final ILanguageConfigurationService _languageConfigurationService,
) {
  final _tabSize = _model.options.tabSize;
  final _insertSpaces = _model.options.insertSpaces;
  final _indentConverter = IndentConverter(
    tabSize: _model.options.tabSize,
    indentSize: _model.options.indentSize,
    insertSpaces: _model.options.insertSpaces,
  );
  late final _indents = AutoIndent(_autoIndent, _languageConfigurationService);

  /// See [MoveLinesCommand._shrinksEnd].
  bool shrinksEnd = false;

  /// Takes the line below away and inserts it above.
  void down() {
    final Selection(startLineNumber: start, endLineNumber: end) = _selection;
    final movingLine = end + 1;
    final movingText = _model.getLineContent(movingLine);
    _builder.addEditOperation(
      Range(
        end,
        _model.getLineMaxColumn(end),
        movingLine,
        movingText.length + 1,
      ),
      null,
    );

    final reindents = _shouldAutoIndent();
    final insertedText = reindents
        ? _reindentMovingLine(movingLine, movingText)
        : movingText;
    // Before the edits of the indentation, so that it comes before the one of the
    // first line.
    _builder.addEditOperation(Range(start, 1, start, 1), '$insertedText\n');
    if (!reindents) return;

    // Does the line that is now above say something about Enter? If it is blank,
    // the one above it does.
    final offset = strings.lastNonWhitespaceIndex(insertedText) >= 0
        ? _getOffsetAfterEnter(movingLine, start)
        : _getOffsetBelow(start - 1, start);
    _shiftBlock(
      offset ??
          _getOffsetByRules(
            _LinesAfterMove(
              _model,
              // The tokens are those of the line with its old indentation.
              (line) => line == start
                  ? movingLine
                  : line > start && line <= movingLine
                  ? line - 1
                  : line,
              firstLine: start,
              firstText: insertedText,
            ),
            languageLine: movingLine,
            newLine: start + 1,
            oldLine: start,
          ),
    );
  }

  /// The text of the line [movingLine], with its indentation above the block.
  String _reindentMovingLine(int movingLine, String text) {
    final start = _selection.startLineNumber;
    final offset =
        _getOffsetBelow(start - 1, movingLine) ??
        _getOffsetByRules(
          _LinesAfterMove(_model, (line) => line == start ? movingLine : line),
          languageLine: movingLine,
          newLine: start,
          oldLine: movingLine,
        );
    // A rule for Enter writes the indentation anew, also if it is as wide.
    if (offset == null) return text;
    return _getIndent(_getSpaceCount(movingLine) + offset) + _trimStart(text);
  }

  /// Takes the line above away and inserts it below.
  void up() {
    final Selection(startLineNumber: start, endLineNumber: end) = _selection;
    final movingLine = start - 1;
    _builder
      ..addEditOperation(Range(movingLine, 1, start, 1), null)
      ..addEditOperation(
        Range.fromPositions(Position(end, _model.getLineMaxColumn(end))),
        '\n${_model.getLineContent(movingLine)}',
      );
    if (!_shouldAutoIndent()) return;
    _shiftBlock(
      _getOffsetBelow(start - 2, start) ??
          _getOffsetByRules(
            _LinesAfterMove(
              _model,
              (line) => line == movingLine ? start : line,
            ),
            languageLine: start,
            newLine: movingLine,
            oldLine: start,
          ),
    );
  }

  bool _shouldAutoIndent() {
    final Selection(startLineNumber: start, endLineNumber: end) = _selection;
    // if it's not easy to tokenize, we stop auto indent.
    if (!(_autoIndent >= .full) ||
        !_model.tokenization.isCheapToTokenize(start)) {
      return false;
    }
    final languageId = _model.getLanguageIdAtPosition(start, 1);
    return languageId == _model.getLanguageIdAtPosition(end, 1) &&
        _languageConfigurationService
                .getLanguageConfiguration(languageId)
                .indentRulesSupport !=
            null;
  }

  /// How much the line [line] has to move by the rules for the indentation, if it
  /// becomes [newLine] of [lines]. Null if it stays.
  int? _getOffsetByRules(
    IVirtualModel lines, {
    required int languageLine,
    required int newLine,
    required int oldLine,
  }) {
    final indentation = _indents.getGoodIndentForLine(
      lines,
      _model.getLanguageIdAtPosition(languageLine, 1),
      newLine,
      _indentConverter,
    );
    if (indentation == null) return null;
    final offset =
        getSpaceCount(indentation, _tabSize) - _getSpaceCount(oldLine);
    return offset == 0 ? null : offset;
  }

  /// As [_getOffsetAfterEnter], for the nearest line up to [above] that is not
  /// blank: blank lines just inherit the indentation.
  int? _getOffsetBelow(int above, int line) {
    while (above >= 1 &&
        strings.lastNonWhitespaceIndex(_model.getLineContent(above)) < 0) {
      above--;
    }
    return above < 1 ? null : _getOffsetAfterEnter(above, line);
  }

  /// How much the line [line] has to move if it were typed after an Enter at the end
  /// of the line [above]. Null if there is no rule for it.
  int? _getOffsetAfterEnter(int above, int line) {
    final enter = getEnterAction(
      _autoIndent,
      _model,
      Range.fromPositions(Position(above, _model.getLineMaxColumn(above))),
      _languageConfigurationService,
    );
    if (enter == null) return null;
    final CompleteEnterAction(:indentation, :appendText) = enter;
    final prefix = switch (enter.indentAction) {
      .none || .indent => '$indentation$appendText',
      .indentOutdent => indentation,
      .outdent => '${_indentConverter.unshiftIndent(indentation)}$appendText',
    };
    // The rule also types something, such as the `*` of a comment. It only counts
    // for a line that has it.
    if (!_trimStart(_model.getLineContent(line)).contains(_trimStart(prefix))) {
      return null;
    }
    var newIndentation = strings.getLeadingWhitespace(prefix);
    if (_indents.getIndentMetadata(_model, line)?.contains(.decrease) ??
        false) {
      newIndentation = _indentConverter.unshiftIndent(newIndentation);
    }
    return getSpaceCount(newIndentation, _tabSize) - _getSpaceCount(line);
  }

  int _getSpaceCount(int line) => getSpaceCount(
    strings.getLeadingWhitespace(_model.getLineContent(line)),
    _tabSize,
  );

  String _getIndent(int spaceCount) =>
      generateIndent(spaceCount, _tabSize, insertSpaces: _insertSpaces);

  /// Moves all lines of the selection by [offset] spaces.
  void _shiftBlock(int? offset) {
    if (offset == null || offset == 0) return;
    final Selection(startLineNumber: start, endLineNumber: end) = _selection;
    for (var line = start; line <= end; line++) {
      final indentation = strings.getLeadingWhitespace(
        _model.getLineContent(line),
      );
      final newIndentation = _getIndent(
        getSpaceCount(indentation, _tabSize) + offset,
      );
      if (newIndentation == indentation) continue;
      _builder.addEditOperation(
        Range(line, 1, line, indentation.length + 1),
        newIndentation,
      );
      if (line == end &&
          _selection.endColumn <= indentation.length + 1 &&
          newIndentation.isEmpty) {
        // as users select part of the original indent white spaces
        // when we adjust the indentation of endLine, we should adjust the cursor
        // position as well.
        shrinksEnd = true;
      }
    }
  }

  static final _leadingWhitespace = RegExp(r'^\s+');

  static String _trimStart(String text) =>
      text.replaceFirst(_leadingWhitespace, '');
}

/// The lines of [_model] as they are after the move: at each line that which
/// [_lineOf] has, and at [_firstLine] the text [_firstText] if it is there.
class const _LinesAfterMove(
  final ITextModel _model,
  final int Function(int line) _lineOf, {
  final int? _firstLine,
  final String? _firstText,
}) implements IVirtualModel {
  @override
  String get languageId => _model.languageId;

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _model.getLanguageIdAtPosition(lineNumber, column);

  @override
  IViewLineTokens getLineTokens(int lineNumber) =>
      _model.tokenization.getLineTokens(_lineOf(lineNumber));

  @override
  String getLineContent(int lineNumber) => lineNumber == _firstLine
      ? _firstText!
      : _model.getLineContent(_lineOf(lineNumber));
}
