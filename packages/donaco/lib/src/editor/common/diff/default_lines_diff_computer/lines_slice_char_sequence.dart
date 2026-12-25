import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../base/common/arrays_find.dart';
import '../../../../base/common/char_code.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../core/ranges/offset_range.dart';
import 'algorithms/diff_algorithm.dart';
import 'utils.dart';

/// The characters of a part of some lines, with a line feed between two lines.
class LinesSliceCharSequence._(
  final Range _range,
  @override final Int32List elements,

  /// The offset of the first element of each line.
  final Int32List _lineOffsets,

  /// The column before the first character of [_range], for each line.
  final Int32List _startColumns,

  /// The column before the first element, for each line. The characters between
  /// the two are whitespace that is left out.
  final Int32List _elementColumns,
) implements ISequence {
  OffsetRange? _lastWord;
  OffsetRange? _lastSubWord;

  /// Leaves out the whitespace at the ends of each line unless
  /// [considerWhitespaceChanges].
  factory(
    List<String> lines,
    Range range, {
    required bool considerWhitespaceChanges,
  }) {
    final lineCount = range.endLineNumber - range.startLineNumber + 1;
    final lineOffsets = Int32List(lineCount);
    final startColumns = Int32List(lineCount);
    final elementColumns = Int32List(lineCount);
    final ends = Int32List(lineCount);
    // A range that ends before its start column has the column 0 as its start.
    startColumns[0] = math.max(0, range.startColumn - 1);

    var length = 0;
    for (var i = 0; i < lineCount; i++) {
      final line = lines[range.startLineNumber + i - 1];
      var start = startColumns[i];
      var end = line.length;
      if (!considerWhitespaceChanges) {
        while (start < end && isTrimmed(line.codeUnitAt(start))) {
          start++;
        }
        while (end > start && isTrimmed(line.codeUnitAt(end - 1))) {
          end--;
        }
      }
      if (i == lineCount - 1) {
        end = math.max(start, math.min(end, range.endColumn - 1));
      }
      elementColumns[i] = start;
      ends[i] = end;
      lineOffsets[i] = length;
      length += end - start + 1;
    }

    // There is no line feed after the last line.
    final elements = Int32List(length - 1);
    var offset = 0;
    for (var i = 0; i < lineCount; i++) {
      final line = lines[range.startLineNumber + i - 1];
      for (var column = elementColumns[i]; column < ends[i]; column++) {
        elements[offset++] = line.codeUnitAt(column);
      }
      if (i < lineCount - 1) {
        elements[offset++] = CharCode.lineFeed;
      }
    }
    return LinesSliceCharSequence._(
      range,
      elements,
      lineOffsets,
      startColumns,
      elementColumns,
    );
  }

  String getText(OffsetRange range) =>
      String.fromCharCodes(elements, range.start, range.endExclusive);

  @override
  int getBoundaryScore(int offset) {
    //   a   b   c   ,           d   e   f
    // 11  0   0   12  15  6   13  0   0   11
    final previous = _CharBoundaryCategory.at(elements, offset - 1);
    final next = _CharBoundaryCategory.at(elements, offset);

    if (previous == .lineBreakCR && next == .lineBreakLF) {
      // don't break between \r and \n
      return 0;
    }
    if (previous == .lineBreakLF) {
      // prefer the linebreak before the change
      return 150;
    }

    var score = previous.score + next.score;
    if (previous != next) {
      score += 10;
      if (previous == .wordLower && next == .wordUpper) {
        score += 1;
      }
    }
    return score;
  }

  /// The position of the element at [offset]. At the start of a line that is
  /// before the whitespace that was left out if [beforeWhitespace].
  Position translateOffset(int offset, {bool beforeWhitespace = false}) {
    final i = _lineIndexAt(offset);
    final lineOffset = offset - _lineOffsets[i];
    final column = lineOffset == 0 && beforeWhitespace
        ? _startColumns[i]
        : _elementColumns[i] + lineOffset;
    return Position(_range.startLineNumber + i, column + 1);
  }

  Range translateRange(OffsetRange range) {
    final start = translateOffset(range.start);
    final end = translateOffset(range.endExclusive, beforeWhitespace: true);
    return Range.fromPositions(end.isBefore(start) ? end : start, end);
  }

  /// Finds the word that contains the character at the given offset
  OffsetRange? findWordContaining(int offset) =>
      _lastWord = _find(_lastWord, offset, _isWordChar);

  /// fooBar has the two sub-words foo and bar
  ///
  /// Upstream gives an empty range for the `B`, so that a diff can lose it; see
  /// port/notes/diff.md.
  OffsetRange? findSubWordContaining(int offset) => _lastSubWord = _find(
    _lastSubWord,
    offset,
    (charCode) => _isWordChar(charCode) && !_isUpperCase(charCode),
  );

  /// The number of line feeds in [range].
  int countLinesIn(OffsetRange range) =>
      _lineIndexAt(range.endExclusive) - _lineIndexAt(range.start);

  @override
  bool isStronglyEqual(int offset1, int offset2) =>
      elements[offset1] == elements[offset2];

  /// Extends [range] to the start of its first line, and to the start of the
  /// line after it or the end of the sequence.
  OffsetRange extendToFullLines(OffsetRange range) => OffsetRange(
    _lineOffsets[_lineIndexAt(range.start)],
    findFirstMonotonous(
          _lineOffsets,
          (offset) => range.endExclusive <= offset,
        ) ??
        elements.length,
  );

  int _lineIndexAt(int offset) =>
      findLastIdxMonotonous(_lineOffsets, (start) => start <= offset);

  /// The character at [offset] of a word, those after it for which [isInside],
  /// and those before it up to the first that is not.
  ///
  /// [last] is the result before, which is the same for all offsets inside of
  /// it. Without it the cost would grow with the square of a long word.
  OffsetRange? _find(
    OffsetRange? last,
    int offset,
    bool Function(int charCode) isInside,
  ) {
    if (last != null && last.start < offset && offset < last.endExclusive) {
      return last;
    }
    if (offset < 0 ||
        offset >= elements.length ||
        !_isWordChar(elements[offset])) {
      return null;
    }
    var start = offset;
    while (start > 0 &&
        _isWordChar(elements[start - 1]) &&
        isInside(elements[start])) {
      start--;
    }
    var end = offset + 1;
    while (end < elements.length && isInside(elements[end])) {
      end++;
    }
    return OffsetRange(start, end);
  }
}

bool _isWordChar(int charCode) =>
    charCode >= CharCode.lowerA && charCode <= CharCode.lowerZ ||
    _isUpperCase(charCode) ||
    charCode >= CharCode.digit0 && charCode <= CharCode.digit9;

bool _isUpperCase(int charCode) =>
    charCode >= CharCode.upperA && charCode <= CharCode.upperZ;

/// The kinds of characters, with a score for the places before and after them.
enum _CharBoundaryCategory(final int score) {
  wordLower(0),
  wordUpper(0),
  wordNumber(0),
  end(10),
  other(2),
  separator(30),
  space(3),
  lineBreakCR(10),
  lineBreakLF(10);

  static _CharBoundaryCategory at(Int32List elements, int offset) =>
      offset < 0 || offset >= elements.length
      ? end
      : switch (elements[offset]) {
          CharCode.lineFeed => lineBreakLF,
          CharCode.carriageReturn => lineBreakCR,
          CharCode.space || CharCode.tab => space,
          >= CharCode.lowerA && <= CharCode.lowerZ => wordLower,
          >= CharCode.upperA && <= CharCode.upperZ => wordUpper,
          >= CharCode.digit0 && <= CharCode.digit9 => wordNumber,
          CharCode.comma || CharCode.semicolon => separator,
          _ => other,
        };
}
