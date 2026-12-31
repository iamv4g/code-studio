import 'dart:math' as math;

import '../../../../base/common/char_code.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/editor_common.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/model.dart';

/// What a block comment begins and ends with.
typedef BlockCommentTokens = ({String start, String end});

/// The tokens of the language at [position]. Null if it has no block comments.
///
/// Reads no more of the text than it can cheaply. Until the tokens of a line are
/// there it has the language of the whole text.
BlockCommentTokens? blockCommentTokensAt(
  ITextModel model,
  Position position,
  ILanguageConfigurationService configurations,
) {
  model.tokenization.tokenizeIfCheap(position.lineNumber);
  final languageId = model.getLanguageIdAtPosition(
    position.lineNumber,
    position.column,
  );
  return switch (configurations.getLanguageConfiguration(languageId).comments) {
    CommentsConfiguration(
      blockCommentStartToken: final start?,
      blockCommentEndToken: final end?,
    )
        when start.isNotEmpty && end.isNotEmpty =>
      (start: start, end: end),
    _ => null,
  };
}

/// Makes a comment of [range]. An empty one becomes a comment with two spaces.
List<SingleEditOperation> addBlockComment(
  Range range,
  BlockCommentTokens tokens, {
  required bool insertSpace,
}) {
  final (:start, :end) = tokens;
  if (range.isEmpty) return [.replace(range, '$start  $end')];
  final space = insertSpace ? ' ' : '';
  return [
    .replace(.fromPositions(range.startPosition), '$start$space'),
    .replace(.fromPositions(range.endPosition), '$space$end'),
  ];
}

/// Takes away the tokens that begin at [start] and at [end], with a space inside of
/// each if [withSpaces] says so. Two that touch then are one edit.
List<SingleEditOperation> removeBlockComment(
  ITextModel model,
  BlockCommentTokens tokens, {
  required Position start,
  required Position end,
  required bool withSpaces,
}) {
  var inner = start.delta(0, tokens.start.length);
  var innerEnd = end;
  if (withSpaces) {
    final line = model.getLineContent(start.lineNumber);
    // One that the end token begins with is not taken twice.
    if (inner.isBefore(end) &&
        inner.column <= line.length &&
        line.codeUnitAt(inner.column - 1) == CharCode.space) {
      inner = inner.delta(0, 1);
    }
    // A single space between the two is already gone.
    if (end.column > 1 &&
        inner.isBefore(end) &&
        model.getLineContent(end.lineNumber).codeUnitAt(end.column - 2) ==
            CharCode.space) {
      innerEnd = end.delta(0, -1);
    }
  }
  final outerEnd = end.delta(0, tokens.end.length);
  return inner == innerEnd
      ? [.delete(.fromPositions(start, outerEnd))]
      : [
          .delete(.fromPositions(start, inner)),
          .delete(.fromPositions(innerEnd, outerEnd)),
        ];
}

/// The place of the last [token] in [line] that begins at [offset] or before it, or -1.
int lastIndexOfToken(String line, String token, int offset) =>
    offset < 0 ? -1 : line.lastIndexOf(token, math.min(offset, line.length));

/// The place of the first [token] in [line] that begins at [offset] or after it, or -1.
/// The [offset] is not behind the end of the line.
int indexOfToken(String line, String token, int offset) =>
    line.indexOf(token, math.max(offset, 0));

/// Makes a comment of a selection, or takes the comment away that it is in.
class BlockCommentCommand(
  final Selection _selection,
  final ILanguageConfigurationService _configurations, {
  required final bool _insertSpace,
}) implements ICommand {
  /// How far the cursor is from the end of an empty comment that was added.
  int _distanceToEnd = 0;

  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    final tokens = blockCommentTokensAt(
      model,
      _selection.startPosition,
      _configurations,
    );
    if (tokens == null) return;
    final List<SingleEditOperation> edits;
    if (_findComment(model, tokens) case (:final start, :final end)) {
      edits = removeBlockComment(
        model,
        tokens,
        start: start,
        end: end,
        withSpaces: _insertSpace,
      );
    } else {
      edits = addBlockComment(_selection, tokens, insertSpace: _insertSpace);
      if (_selection.isEmpty) _distanceToEnd = tokens.end.length + 1;
    }
    for (final SingleEditOperation(:range, :text) in edits) {
      builder.addTrackedEditOperation(range, text);
    }
  }

  /// Where the tokens of the comment begin that the selection is in, or null.
  ({Position start, Position end})? _findComment(
    ITextModel model,
    BlockCommentTokens tokens,
  ) {
    final (start: startToken, end: endToken) = tokens;
    final Selection(
      :startLineNumber,
      :startColumn,
      :endLineNumber,
      :endColumn,
    ) = _selection;
    final startLine = model.getLineContent(startLineNumber);
    final endLine = model.getLineContent(endLineNumber);
    final start = lastIndexOfToken(
      startLine,
      startToken,
      startColumn - 1 + startToken.length,
    );
    final end = indexOfToken(
      endLine,
      endToken,
      endColumn - 1 - endToken.length,
    );
    if (start == -1 || end == -1) return null;

    // Another comment ends between the two, so that they are not of the same one.
    final innerStart = start + startToken.length;
    final isClosedBefore = startLineNumber == endLineNumber
        ? end < innerStart ||
              startLine.substring(innerStart, end).contains(endToken)
        : startLine.substring(innerStart).contains(endToken) ||
              endLine.substring(0, end).contains(endToken);
    return isClosedBefore
        ? null
        : (
            start: Position(startLineNumber, start + 1),
            end: Position(endLineNumber, end + 1),
          );
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => switch (helper.inverseEditOperations) {
    [final start, final end] => .fromPositions(
      start.range.endPosition,
      end.range.startPosition,
    ),
    final edits => .fromPositions(
      edits.first.range.endPosition.delta(0, -_distanceToEnd),
    ),
  };
}
