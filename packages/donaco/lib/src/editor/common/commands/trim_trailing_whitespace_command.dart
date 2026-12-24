import 'dart:math' as math;

import '../../../base/common/strings.dart' as strings;
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../editor_common.dart';
import '../model.dart';

/// Deletes white space at the end of lines, see [trimTrailingWhitespace].
class TrimTrailingWhitespaceCommand(
  final Selection _selection,
  final List<Position> _cursors, {
  required final bool _trimInRegexesAndStrings,
}) implements ICommand {
  String? _selectionId;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    trimTrailingWhitespace(
      model,
      _cursors,
      trimInRegexesAndStrings: _trimInRegexesAndStrings,
    ).forEach((range) => builder.addEditOperation(range, null));
    _selectionId = builder.trackSelection(_selection);
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => helper.getTrackedSelection(_selectionId!);
}

/// Returns the white space at the end of all lines of [model]. In a line with
/// [cursors] it keeps what is before the last of them.
///
/// Without [trimInRegexesAndStrings] it leaves out lines that end in a string
/// or a regular expression.
List<Range> trimTrailingWhitespace(
  ITextModel model,
  Iterable<Position> cursors, {
  required bool trimInRegexesAndStrings,
}) {
  final cursorColumns = <int, int>{};
  for (final Position(:lineNumber, :column) in cursors) {
    cursorColumns[lineNumber] = math.max(
      column,
      cursorColumns[lineNumber] ?? 0,
    );
  }

  final result = <Range>[];
  for (
    var lineNumber = 1, lineCount = model.lineCount;
    lineNumber <= lineCount;
    lineNumber++
  ) {
    final line = model.getLineContent(lineNumber);
    final start = strings.lastNonWhitespaceIndex(line) + 1;
    // There is no trailing whitespace
    if (start == line.length) continue;

    final cursorColumn = cursorColumns[lineNumber] ?? 1;
    // The cursor is at the end of the line
    if (cursorColumn > line.length) continue;

    if (!trimInRegexesAndStrings &&
        !_isOutsideOfRegexesAndStrings(model, lineNumber, start + 1)) {
      continue;
    }
    result.add(
      Range(
        lineNumber,
        math.max(cursorColumn, start + 1),
        lineNumber,
        line.length + 1,
      ),
    );
  }
  return result;
}

bool _isOutsideOfRegexesAndStrings(
  ITextModel model,
  int lineNumber,
  int column,
) {
  // We don't want to force line tokenization, as that can be expensive, but we
  // also don't want to trim trailing whitespace in lines that are not tokenized
  // yet, as that can be wrong and trim whitespace from lines that the user
  // requested we don't. So we bail out if the tokens are not accurate for this
  // line.
  if (!model.tokenization.hasAccurateTokensForLine(lineNumber)) return false;
  final tokens = model.tokenization.getLineTokens(lineNumber);
  return switch (tokens.getStandardTokenType(
    tokens.findTokenIndexAtOffset(column),
  )) {
    .string || .regEx => false,
    .other || .comment => true,
  };
}
