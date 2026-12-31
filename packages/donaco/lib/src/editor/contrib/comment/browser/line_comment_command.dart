import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/char_code.dart';
import '../../../../base/common/strings.dart' as strings;
import '../../../common/config/editor_options.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/languages/language_configuration_registry.dart';
import '../../../common/model.dart';
import '../../lines_operations/browser/line_edits.dart' show EditsWithCursors;
import 'block_comment_command.dart';

/// What a command does with the line comments of its lines.
enum LineCommentAction {
  /// Removes them if each line with text has one, and otherwise adds one to each.
  toggle,
  add,
  remove,
}

/// Makes line comments of the lines of [selections], or takes them away. In a
/// language that has none it is a block comment around the lines.
///
/// The first line of a selection, without those that another one has, says the
/// language for all of its lines. The cursors
/// are in the order of the text afterwards.
EditsWithCursors changeLineComments(
  ITextModel model,
  List<Selection> selections,
  ILanguageConfigurationService configurations, {
  required LineCommentAction action,
  required int indentSize,
  required EditorCommentsOptions options,
}) {
  final changes = _LineChanges(
    model,
    configurations,
    action: action,
    indentSize: indentSize,
    options: options,
  );
  final sorted = [
    for (final (i, selection) in selections.indexed)
      (rank: i, selection: selection, lines: _linesOf(model, selection)),
  ];
  mergeSort(
    sorted,
    compare: (a, b) => Range.compareRangesUsingStarts(a.selection, b.selection),
  );
  _apart(model, sorted).forEach(changes.add);
  return (
    edits: changes.edits,
    selections: [
      for (final (rank: _, :selection, :lines) in sorted)
        changes.move(selection, isEmpty: lines.isEmpty),
    ],
  );
}

/// A selection with its place among the cursors, and without a last line of which it
/// has nothing.
typedef _Ranked = ({int rank, Selection selection, Range lines});

Range _linesOf(ITextModel model, Selection selection) {
  if (selection.startLineNumber == selection.endLineNumber ||
      selection.endColumn > 1) {
    return selection;
  }
  final end = selection.endLineNumber - 1;
  return .fromPositions(
    selection.startPosition,
    Position(end, model.getLineMaxColumn(end)),
  );
}

/// The lines to change, in the order of the text and without a line that comes twice:
/// of several selections in a line the one that was made first has it.
List<Range> _apart(ITextModel model, List<_Ranked> sorted) {
  final result = <Range>[];
  for (var i = 0; i < sorted.length;) {
    final start = sorted[i].lines.startLineNumber;
    var end = sorted[i].lines.endLineNumber;
    var next = i + 1;
    for (
      ;
      next < sorted.length && sorted[next].lines.startLineNumber <= end;
      next++
    ) {
      end = math.max(end, sorted[next].lines.endLineNumber);
    }
    if (next == i + 1) {
      result.add(sorted[i].lines);
    } else {
      final shared = sorted.sublist(i, next)
        ..sort((a, b) => b.rank.compareTo(a.rank));
      // The one that each line belongs to.
      final owners = List.filled(end - start + 1, shared.first.lines);
      for (final (rank: _, selection: _, :lines) in shared) {
        owners.fillRange(
          lines.startLineNumber - start,
          lines.endLineNumber - start + 1,
          lines,
        );
      }
      for (var first = 0; first < owners.length;) {
        final lines = owners[first];
        var next = first + 1;
        while (next < owners.length && identical(owners[next], lines)) {
          next++;
        }
        final firstLine = start + first;
        final lastLine = start + next - 1;
        result.add(
          .fromPositions(
            firstLine == lines.startLineNumber
                ? lines.startPosition
                : Position(firstLine, 1),
            lastLine == lines.endLineNumber
                ? lines.endPosition
                : Position(lastLine, model.getLineMaxColumn(lastLine)),
          ),
        );
        first = next;
      }
    }
    i = next;
  }
  return result;
}

/// Where the two tokens of a block comment begin.
typedef _BlockComment = ({Position start, Position end});

/// Of the offsets in two lines. Null if one of them is -1.
_BlockComment? _blockComment(int startLine, int start, int endLine, int end) =>
    start == -1 || end == -1
    ? null
    : (start: Position(startLine, start + 1), end: Position(endLine, end + 1));

/// Collects the edits of one command. Each is within a line.
class _LineChanges(
  final ITextModel _model,
  final ILanguageConfigurationService _configurations, {
  required final LineCommentAction _action,
  required final int _indentSize,
  required final EditorCommentsOptions _options,
}) {
  /// In the order of the text.
  final List<SingleEditOperation> edits = [];

  /// The lines with the tokens of a block comment that is added. For an
  /// empty comment, in a line without text, the column inside of it.
  final Map<int, int?> _blockComments = {};

  /// Changes the lines of [range], which come after those before.
  void add(Range range) {
    final start = range.startLineNumber;
    _model.tokenization.tokenizeIfCheap(start);
    final comments = _configurations
        .getLanguageConfiguration(_model.getLanguageIdAtPosition(start, 1))
        .comments;
    if (comments?.lineCommentToken case final token? when token.isNotEmpty) {
      _changeLines(
        start,
        range.endLineNumber,
        token,
        noIndent: comments!.lineCommentNoIndent,
      );
    } else if (blockCommentTokensAt(_model, Position(start, 1), _configurations)
        case final tokens?) {
      _changeBlock(range, tokens);
    }
  }

  void _changeLines(
    int start,
    int end,
    String token, {
    required bool noIndent,
  }) {
    final insertSpace = _options.insertSpace && !token.endsWith(' ');
    void remove(int lineNumber, String line, int offset) => edits.add(
      .delete(
        Range(
          lineNumber,
          offset + 1,
          lineNumber,
          offset +
              commentLengthAt(line, token, offset, withSpace: insertSpace) +
              1,
        ),
      ),
    );

    if (_action == .remove) {
      // What happens to a line does not depend on the others.
      for (var lineNumber = start; lineNumber <= end; lineNumber++) {
        final line = _model.getLineContent(lineNumber);
        final first = strings.firstNonWhitespaceIndex(line);
        final offset = noIndent ? 0 : first;
        if (first != -1 && _hasTokenAt(line, token, offset)) {
          remove(lineNumber, line, offset);
        }
      }
      return;
    }

    final lines = [
      for (var line = start; line <= end; line++) _model.getLineContent(line),
    ];
    final (:removes, :offsets) = analyzeLines(
      lines,
      token,
      toggles: _action == .toggle,
      noIndent: noIndent,
      ignoreEmptyLines: _options.ignoreEmptyLines,
    );
    if (!removes) alignOffsets(lines, offsets, _indentSize);
    final text = insertSpace ? '$token ' : token;
    for (final (i, offset) in offsets.indexed) {
      if (offset == null) continue;
      if (removes) {
        remove(start + i, lines[i], offset);
      } else {
        edits.add(
          .replace(.fromPositions(Position(start + i, offset + 1)), text),
        );
      }
    }
  }

  void _changeBlock(Range range, BlockCommentTokens tokens) {
    switch (_action) {
      case .toggle:
        if (_findBlockComment(range, tokens) case final comment?) {
          _removeBlock(comment, tokens);
        } else {
          _addBlock(range, tokens);
        }
      case .add:
        if (_canBecomeComment(range, tokens)) _addBlock(range, tokens);
      case .remove:
        for (final comment in _ownLineComments(range, tokens)) {
          _removeBlock(comment, tokens);
        }
    }
  }

  void _removeBlock(_BlockComment comment, BlockCommentTokens tokens) =>
      edits.addAll(
        removeBlockComment(
          _model,
          tokens,
          start: comment.start,
          end: comment.end,
          withSpaces: true,
        ),
      );

  void _addBlock(Range range, BlockCommentTokens tokens) {
    final Range(:startLineNumber, :endLineNumber) = range;
    final first = _model.getLineFirstNonWhitespaceColumn(startLineNumber);
    final endColumn = _model.getLineMaxColumn(endLineNumber);
    final isEmpty = first == 0 && range.isEmpty;
    final startColumn = isEmpty ? endColumn : math.max(first, 1);
    _blockComments[startLineNumber] = isEmpty
        ? startColumn + tokens.start.length + 1
        : null;
    if (!isEmpty) _blockComments[endLineNumber] = null;
    edits.addAll(
      addBlockComment(
        Range(startLineNumber, startColumn, endLineNumber, endColumn),
        tokens,
        insertSpace: _options.insertSpace,
      ),
    );
  }

  /// Where the tokens begin of the block comment that [range] is in or that it has.
  /// For a cursor it is also one beside it in its line.
  _BlockComment? _findBlockComment(Range range, BlockCommentTokens tokens) {
    final Range(:startLineNumber, :endLineNumber) = range;
    final startLine = _model.getLineContent(startLineNumber);
    final endLine = _model.getLineContent(endLineNumber);
    final (start: startToken, end: endToken) = tokens;

    /// The comment in the first line that begins at [start].
    _BlockComment? from(int start) => _blockComment(
      startLineNumber,
      start,
      startLineNumber,
      indexOfToken(startLine, endToken, start + startToken.length),
    );

    final start = lastIndexOfToken(
      startLine,
      startToken,
      math.max(
            _model.getLineFirstNonWhitespaceColumn(startLineNumber),
            range.startColumn,
          ) -
          1 +
          endToken.length,
    );
    final end = indexOfToken(
      endLine,
      endToken,
      range.endColumn - 1 - startToken.length,
    );
    final comment = switch ((start, end)) {
      (-1, _) => _blockComment(
        endLineNumber,
        lastIndexOfToken(endLine, startToken, end - startToken.length),
        endLineNumber,
        end,
      ),
      (_, -1) => from(start),
      _ =>
        _ifOne(
              _blockComment(startLineNumber, start, endLineNumber, end),
              tokens,
            ) ??
            // Those that this command added, around other comments.
            _commentAround(startLineNumber, endLineNumber, tokens),
    };
    if (comment != null || !range.isEmpty) return comment;
    final firstToken = startLine.indexOf(startToken);
    return firstToken == -1 ? null : from(firstToken);
  }

  /// The comments in the lines of [range] with nothing but white space and other
  /// comments beside them, in the order of the text.
  List<_BlockComment> _ownLineComments(Range range, BlockCommentTokens tokens) {
    final comments = _outerComments(range, tokens);
    final linesWithText = <int>{};
    // The place behind the comment before.
    var line = range.startLineNumber;
    var offset = 0;
    void addText(int end) {
      final text = _model.getLineContent(line).substring(offset, end);
      if (text.trim().isNotEmpty) linesWithText.add(line);
    }

    for (final (:start, :end) in comments) {
      if (start.lineNumber != line) {
        addText(_model.getLineContent(line).length);
        line = start.lineNumber;
        offset = 0;
      }
      addText(start.column - 1);
      line = end.lineNumber;
      offset = end.column - 1 + tokens.end.length;
    }
    addText(_model.getLineContent(line).length);
    return [
      for (final comment in comments)
        if (!linesWithText.contains(comment.start.lineNumber) &&
            !linesWithText.contains(comment.end.lineNumber))
          comment,
    ];
  }

  /// The comments in the lines of [range] that are in no other one.
  ///
  /// One can have whole others inside, as this command makes them. A language such as
  /// CSS does not know that: for it a comment goes to the first end token. So the lines
  /// are read from the first one on that would have no end, as in `/* img/*.png */`.
  List<_BlockComment> _outerComments(Range range, BlockCommentTokens tokens) {
    final (start: startToken, end: endToken) = tokens;
    final either = _eitherToken(tokens);
    final result = <_BlockComment>[];
    final open = <Position>[];
    for (
      var line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      final text = _model.getLineContent(line);
      var offset = 0;
      while (true) {
        // Outside of a comment an end token is text: `*/*` begins one behind the `*`.
        if (open.isEmpty) {
          final index = text.indexOf(startToken, offset);
          if (index == -1) break;
          open.add(Position(line, index + 1));
          offset = index + startToken.length;
          continue;
        }
        final match = either.allMatches(text, offset).firstOrNull;
        if (match == null) break;
        offset = match.end;
        final place = Position(line, match.start + 1);
        // A token that is both ends the comment that it is in.
        if (match[0] == startToken && startToken != endToken) {
          open.add(place);
        } else {
          final start = open.removeLast();
          if (open.isEmpty) result.add((start: start, end: place));
        }
      }
    }
    if (open.isEmpty) return result;

    var Position(lineNumber: line, :column) = open.first;
    Position? start;
    for (; line <= range.endLineNumber; line++, column = 1) {
      final text = _model.getLineContent(line);
      while (true) {
        final token = start == null ? startToken : endToken;
        final index = text.indexOf(token, column - 1);
        if (index == -1) break;
        final place = Position(line, index + 1);
        if (start == null) {
          start = place;
        } else {
          result.add((start: start, end: place));
          start = null;
        }
        column = index + 1 + token.length;
      }
    }
    return result;
  }

  /// Whether there is text in the lines of [range] that is in no comment. Lines
  /// without any text do not count, unless the option says so.
  bool _canBecomeComment(Range range, BlockCommentTokens tokens) {
    final comments = _ownLineComments(range, tokens);
    var next = 0;
    var hasText = false;
    for (
      var line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      if (_model.getLineFirstNonWhitespaceColumn(line) == 0) continue;
      hasText = true;
      while (next < comments.length && comments[next].end.lineNumber < line) {
        next++;
      }
      final isInComment =
          next < comments.length && comments[next].start.lineNumber <= line;
      if (!isInComment && !_hasOnlyCommentTokens(line)) return true;
    }
    return !hasText && !_options.ignoreEmptyLines;
  }

  /// Whether the colors of [line] are there and say that all of its text is a comment,
  /// which can begin and end in other lines.
  bool _hasOnlyCommentTokens(int line) {
    if (!_model.tokenization.hasAccurateTokensForLine(line)) return false;
    final text = _model.getLineContent(line);
    final tokens = _model.tokenization.getLineTokens(line);
    for (var i = 0; i < tokens.count; i++) {
      if (tokens.getStandardTokenType(i) != .comment &&
          text
              .substring(tokens.getStartOffset(i), tokens.getEndOffset(i))
              .trim()
              .isNotEmpty) {
        return false;
      }
    }
    return true;
  }

  /// The comment that all text from the line [first] to the line [last] is in, with
  /// its tokens at the two ends.
  _BlockComment? _commentAround(
    int first,
    int last,
    BlockCommentTokens tokens,
  ) {
    final start = _model.getLineFirstNonWhitespaceColumn(first) - 1;
    final end =
        _model.getLineLastNonWhitespaceColumn(last) - 1 - tokens.end.length;
    return start >= 0 &&
            end >= 0 &&
            _model.getLineContent(first).startsWith(tokens.start, start) &&
            _model.getLineContent(last).startsWith(tokens.end, end)
        ? _ifOne(_blockComment(first, start, last, end), tokens)
        : null;
  }

  /// [comment] if no other one ends behind its first token, or begins before its
  /// last, in the lines of the two. Whole comments between the two are none of these:
  /// the command puts its tokens around them.
  _BlockComment? _ifOne(_BlockComment? comment, BlockCommentTokens tokens) {
    if (comment == null) return null;
    final (:start, :end) = comment;
    final startLine = _model.getLineContent(start.lineNumber);
    final innerStart = start.column - 1 + tokens.start.length;
    final innerEnd = end.column - 1;
    if (start.lineNumber == end.lineNumber) {
      return innerStart <= innerEnd &&
              !_looseTokens(
                startLine.substring(innerStart, innerEnd),
                tokens,
              ).hasEnd
          ? comment
          : null;
    }
    final endLine = _model.getLineContent(end.lineNumber);
    return _looseTokens(startLine.substring(innerStart), tokens).hasEnd ||
            _looseTokens(endLine.substring(0, innerEnd), tokens).hasStart
        ? null
        : comment;
  }

  /// Where [selection] is after the edits. It keeps its text, without what is added
  /// at its two ends.
  ///
  /// [isEmpty] says that it has nothing but perhaps a line break. A cursor goes
  /// behind what is added at its place, but not out of a block comment.
  Selection move(Selection selection, {required bool isEmpty}) {
    if (isEmpty) {
      final Position(:lineNumber, :column) = selection.startPosition;
      final isAtEnd =
          _blockComments.containsKey(lineNumber) &&
          column == _model.getLineMaxColumn(lineNumber);
      final start = switch (_blockComments[lineNumber]) {
        final inside? => Position(lineNumber, inside),
        null => _movePosition(selection.startPosition, goesBehind: !isAtEnd),
      };
      return selection.isEmpty
          ? .fromPositions(start)
          : .fromRange(
              .fromPositions(start, selection.endPosition),
              selection.direction,
            );
    }
    final Position(:lineNumber, :column) = selection.endPosition;
    // In a line without text it goes on to the end of the line.
    final isEndAtEnd =
        selection.direction == .ltr &&
        // That of another line if it has nothing of its last one.
        column > 1 &&
        !_blockComments.containsKey(lineNumber) &&
        column == _model.getLineMaxColumn(lineNumber);
    return .fromRange(
      .fromPositions(
        _movePosition(selection.startPosition, goesBehind: true),
        _movePosition(selection.endPosition, goesBehind: isEndAtEnd),
      ),
      selection.direction,
    );
  }

  Position _movePosition(Position position, {required bool goesBehind}) {
    final Position(:lineNumber, :column) = position;
    var low = 0;
    var high = edits.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (edits[middle].range.startLineNumber < lineNumber) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    var result = column;
    for (var i = low; i < edits.length; i++) {
      final SingleEditOperation(:range, :text) = edits[i];
      final Range(:startLineNumber, :startColumn, :endColumn) = range;
      if (startLineNumber != lineNumber ||
          column < startColumn ||
          column == startColumn && !goesBehind) {
        break;
      }
      result +=
          (text?.length ?? 0) - (math.min(column, endColumn) - startColumn);
    }
    return Position(lineNumber, result);
  }
}

RegExp _eitherToken(BlockCommentTokens tokens) =>
    RegExp('${RegExp.escape(tokens.end)}|${RegExp.escape(tokens.start)}');

/// The tokens in [text] without a partner there. No character is part of two.
({bool hasStart, bool hasEnd}) _looseTokens(
  String text,
  BlockCommentTokens tokens,
) {
  final (:start, :end) = tokens;
  var depth = 0;
  var hasEnd = false;
  for (final match in _eitherToken(tokens).allMatches(text)) {
    // A token that is both, as in Python, counts as an end.
    if (match[0] == start && start != end) {
      depth++;
    } else if (depth > 0) {
      depth--;
    } else {
      hasEnd = true;
    }
  }
  return (hasStart: depth > 0, hasEnd: hasEnd);
}

/// Whether the comments of [lines] go away, as they do if it [toggles] and each line
/// with text has one, and where in each line one begins or has to be added. Null for
/// a line that stays as it is.
({bool removes, List<int?> offsets}) analyzeLines(
  List<String> lines,
  String token, {
  required bool toggles,
  required bool noIndent,
  required bool ignoreEmptyLines,
}) {
  var removes = toggles;
  var isWithoutText = true;
  final offsets = List<int?>.filled(lines.length, null);
  for (final (i, line) in lines.indexed) {
    final first = strings.firstNonWhitespaceIndex(line);
    if (first == -1) continue;
    isWithoutText = false;
    final offset = noIndent ? 0 : first;
    removes = removes && _hasTokenAt(line, token, offset);
    offsets[i] = offset;
  }
  if (toggles && isWithoutText) {
    removes = false;
    // Else nothing would happen.
    ignoreEmptyLines = false;
  }
  if (!removes && !ignoreEmptyLines) {
    for (final (i, line) in lines.indexed) {
      offsets[i] ??= noIndent ? 0 : line.length;
    }
  }
  return (removes: removes, offsets: offsets);
}

/// How long the comment at [offset] in [line] is, with a space behind [token] if
/// there is one and [withSpace] says so.
int commentLengthAt(
  String line,
  String token,
  int offset, {
  required bool withSpace,
}) {
  final end = offset + token.length;
  return withSpace &&
          end < line.length &&
          line.codeUnitAt(end) == CharCode.space
      ? token.length + 1
      : token.length;
}

/// Letters of ASCII are the same in upper and lower case.
bool _hasTokenAt(String line, String token, int offset) {
  if (offset + token.length > line.length) return false;
  for (var i = 0; i < token.length; i++) {
    final a = line.codeUnitAt(offset + i);
    final b = token.codeUnitAt(i);
    if (a != b && (a ^ b != 0x20 || !strings.isLowerAsciiLetter(a | 0x20))) {
      return false;
    }
  }
  return true;
}

/// Moves the [offsets], which are in the white space before the text of [lines], to
/// the left until all are in the same column, at a step of the indentation.
void alignOffsets(List<String> lines, List<int?> offsets, int indentSize) {
  int? smallest;
  for (final (i, offset) in offsets.indexed) {
    if (offset == null) continue;
    var column = 0;
    for (var j = 0; j < offset; j++) {
      column = _columnAfter(lines[i].codeUnitAt(j), column, indentSize);
    }
    smallest = math.min(smallest ?? column, column);
  }
  if (smallest == null) return;
  final target = smallest - smallest % indentSize;
  for (final (i, offset) in offsets.indexed) {
    if (offset == null) continue;
    var j = 0;
    // A tab goes to a step too, so that no line jumps over it.
    for (var column = 0; column < target; j++) {
      column = _columnAfter(lines[i].codeUnitAt(j), column, indentSize);
    }
    offsets[i] = j;
  }
}

/// The column behind a [space] or a tab that is in [column].
int _columnAfter(int space, int column, int indentSize) => space == CharCode.tab
    ? column + indentSize - column % indentSize
    : column + 1;
