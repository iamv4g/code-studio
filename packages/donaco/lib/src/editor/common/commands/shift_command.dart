import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;
import '../config/editor_options.dart';
import '../core/cursor_columns.dart' as cursor_columns;
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../languages/auto_indent.dart';
import '../languages/enter_action.dart';
import '../languages/language_configuration_registry.dart';
import '../model.dart';

/// Indents the lines of a selection by one step, or takes one away.
class ShiftCommand(
  final Selection _selection,
  final ILanguageConfigurationService _languageConfigurationService, {

  /// Whether to take a step away.
  required final bool _isUnshift,
  required final IndentConverter _indentConverter,

  /// Whether the text goes to the next tab stop, and not just one step.
  required final bool _useTabStops,
  required final EditorAutoIndentStrategy _autoIndent,
}) implements ICommand {
  String? _selectionId;
  bool _useLastEditRangeForCursorEndPosition = false;
  bool _selectionStartColumnStaysPut = false;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final startLine = _selection.startLineNumber;
    // The last line does not count if nothing of it is selected.
    final endLine =
        _selection.endColumn == 1 && startLine != _selection.endLineNumber
        ? _selection.endLineNumber - 1
        : _selection.endLineNumber;

    // If indenting or outdenting on a whitespace only line
    _useLastEditRangeForCursorEndPosition =
        _selection.isEmpty &&
        switch (model.getLineContent(startLine)) {
          final line when _useTabStops => _whitespace.hasMatch(line),
          final line => !_isUnshift && line.isEmpty,
        };

    // keep track of previous line's "miss-alignment"
    var extraSpaces = 0;
    for (var lineNumber = startLine; lineNumber <= endLine; lineNumber++) {
      final previousLineExtraSpaces = extraSpaces;
      extraSpaces = 0;

      final line = model.getLineContent(lineNumber);
      // The line without its indentation starts here, also if it is empty.
      var indentationEnd = strings.getLeadingWhitespace(line).length;
      if (_isUnshift
          ? indentationEnd == 0
          : line.isEmpty && startLine != endLine) {
        // Nothing to take away, or an empty line, which stays empty between
        // others.
        continue;
      }

      if (_useTabStops) {
        extraSpaces = _getExtraSpaces(
          model,
          lineNumber,
          cursor_columns.visibleColumnFromColumn(
            line,
            indentationEnd + 1,
            _indentConverter.tabSize,
          ),
          previousLineExtraSpaces,
        );
        // Act as if these are not part of the indentation
        final minimum = indentationEnd - extraSpaces;
        while (indentationEnd > 0 &&
            indentationEnd > minimum &&
            line.codeUnitAt(indentationEnd - 1) == CharCode.space) {
          indentationEnd--;
        }
        if (_isUnshift && indentationEnd == 0) continue;
      }

      _shiftLine(builder, lineNumber, line, indentationEnd);
    }

    _selectionId = builder.trackSelection(_selection);
  }

  void _shiftLine(
    IEditOperationBuilder builder,
    int lineNumber,
    String line,
    int indentationEnd,
  ) {
    final column = indentationEnd + 1;
    // How much of the line to replace, and with what.
    final (length, text) = switch ((
      useTabStops: _useTabStops,
      isUnshift: _isUnshift,
    )) {
      (useTabStops: true, isUnshift: true) => (
        indentationEnd,
        _indentConverter.unshiftIndentBefore(line, column),
      ),
      (useTabStops: true, isUnshift: false) => (
        indentationEnd,
        _indentConverter.shiftIndentBefore(line, column),
      ),
      (useTabStops: false, isUnshift: true) => (
        _getStepLength(line, indentationEnd),
        '',
      ),
      (useTabStops: false, isUnshift: false) => (
        0,
        _indentConverter.insertSpaces
            ? ' ' * _indentConverter.indentSize
            : '\t',
      ),
    };

    final range = Range(lineNumber, 1, lineNumber, length + 1);
    if (_useLastEditRangeForCursorEndPosition) {
      builder.addTrackedEditOperation(range, text);
    } else {
      builder.addEditOperation(range, text);
    }
    if (lineNumber == _selection.startLineNumber &&
        !_selection.isEmpty &&
        (_useTabStops || !_isUnshift)) {
      // Force the startColumn to stay put because we're inserting after it
      _selectionStartColumnStaysPut = _selection.startColumn <= length + 1;
    }
  }

  /// The length of the first step of the indentation of [line], which is a tab
  /// or as many spaces as a step has.
  int _getStepLength(String line, int indentationEnd) {
    final maximum = math.min(indentationEnd, _indentConverter.indentSize);
    final tab = line.indexOf('\t');
    return tab >= 0 && tab < maximum ? tab + 1 : maximum;
  }

  /// How many spaces of the indentation of the line [lineNumber] are there
  /// because of a rule for Enter, such as that before the `*` of a comment.
  int _getExtraSpaces(
    ITextModel model,
    int lineNumber,
    int contentStartVisibleColumn,
    int previousLineExtraSpaces,
  ) {
    final indentSize = _indentConverter.indentSize;
    if (lineNumber == 1 ||
        contentStartVisibleColumn % indentSize == 0 ||
        !model.tokenization.isCheapToTokenize(lineNumber - 1)) {
      return 0;
    }

    // The current line is "miss-aligned", so let's see if this is expected...
    // This can only happen when it has trailing commas in the indent
    final column = model.getLineMaxColumn(lineNumber - 1);
    final enterAction = getEnterAction(
      _autoIndent,
      model,
      Range(lineNumber - 1, column, lineNumber - 1, column),
      _languageConfigurationService,
    );
    if (enterAction == null) return 0;

    final appendText = enterAction.appendText;
    var result = previousLineExtraSpaces;
    for (
      var i = 0;
      i < appendText.length &&
          result < indentSize &&
          appendText.codeUnitAt(i) == CharCode.space;
      i++
    ) {
      result++;
    }
    return math.max(0, result - enterAction.removeText);
  }

  static final _whitespace = RegExp(r'^\s*$');

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) {
    if (_useLastEditRangeForCursorEndPosition) {
      return .fromPositions(
        helper.inverseEditOperations.first.range.endPosition,
      );
    }
    final result = helper.getTrackedSelection(_selectionId!);
    // The selection start should not move
    return _selectionStartColumnStaysPut &&
            result.startColumn > _selection.startColumn
        ? Selection.fromRange(
            Range(
              result.startLineNumber,
              _selection.startColumn,
              result.endLineNumber,
              result.endColumn,
            ),
            result.direction,
          )
        : result;
  }
}
