import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/assert.dart';
import '../../../../base/common/strings.dart';
import '../position.dart';
import '../range.dart';
import '../ranges/line_range.dart';
import '../text/abstract_text.dart';
import 'string_edit.dart';
import 'text_edit.dart';

/// A set of replacements of whole lines. All of them are applied at once.
class LineEdit(
  /// Have to be sorted by start line number and non-intersecting.
  final List<LineReplacement> replacements,
) {
  this {
    assertThat(
      checkAdjacentItems(
        replacements,
        (i1, i2) =>
            i1.lineRange.endLineNumberExclusive <= i2.lineRange.startLineNumber,
      ),
    );
  }

  static final LineEdit empty = LineEdit(const []);

  new deserialize(List<Object?> data)
    : this([
        for (final e in data) LineReplacement.deserialize(e! as List<Object?>),
      ]);

  /// Takes an edit with any kind of string replacements.
  new fromStringEdit(
    BaseStringEdit<BaseStringReplacement<dynamic>, dynamic> edit,
    AbstractText initialValue,
  ) : this.fromTextEdit(
        TextEdit.fromStringEdit(edit, initialValue),
        initialValue,
      );

  /// Joins the replacements that share a line.
  new fromTextEdit(TextEdit edit, AbstractText initialValue)
    : this([
        for (final edits in edit.replacements.splitBetween(
          (e1, e2) => e1.range.endLineNumber != e2.range.startLineNumber,
        ))
          LineReplacement.fromSingleTextEdit(
            TextReplacement.joinReplacements(edits, initialValue),
            initialValue,
          ),
      ]);

  factory createFromUnsorted(List<LineReplacement> edits) {
    // Upstream's sort keeps the order of equal items, `List.sort` does not.
    final result = [...edits];
    mergeSort(
      result,
      compare: (a, b) =>
          a.lineRange.startLineNumber - b.lineRange.startLineNumber,
    );
    return LineEdit(result);
  }

  bool get isEmpty => replacements.isEmpty;

  StringEdit toEdit(AbstractText initialValue) => StringEdit([
    for (final edit in replacements) edit.toSingleEdit(initialValue),
  ]);

  @override
  String toString() => replacements.join(',');

  List<Object?> serialize() => [for (final e in replacements) e.serialize()];

  /// The range of the new lines of each replacement after the edit.
  List<LineRange> get newLineRanges {
    final ranges = <LineRange>[];
    var offset = 0;
    for (final e in replacements) {
      ranges.add(
        LineRange.ofLength(
          e.lineRange.startLineNumber + offset,
          e.newLines.length,
        ),
      );
      offset += e._lengthDelta;
    }
    return ranges;
  }

  int mapLineNumber(int lineNumber) {
    var lineDelta = 0;
    for (final e in replacements) {
      if (e.lineRange.endLineNumberExclusive > lineNumber) {
        break;
      }

      lineDelta += e._lengthDelta;
    }
    return lineNumber + lineDelta;
  }

  LineRange mapLineRange(LineRange lineRange) => LineRange(
    mapLineNumber(lineRange.startLineNumber),
    mapLineNumber(lineRange.endLineNumberExclusive),
  );

  // TODO improve, dont require originalLines
  LineRange mapBackLineRange(LineRange lineRange, List<String> originalLines) =>
      inverse(originalLines).mapLineRange(lineRange);

  bool touches(LineEdit other) => replacements.any(
    (e1) => other.replacements.any(
      (e2) => e1.lineRange.intersect(e2.lineRange) != null,
    ),
  );

  LineEdit rebase(LineEdit base) => LineEdit([
    for (final e in replacements)
      LineReplacement(base.mapLineRange(e.lineRange), e.newLines),
  ]);

  /// Shows the edit of [originalLines] with two lines around each change.
  String humanReadablePatch(List<String> originalLines) {
    final result = <String>[];

    void pushLine(
      String specialChar,
      int? originalLineNumber,
      int? modifiedLineNumber,
      String? content,
    ) {
      final origLn = (originalLineNumber?.toString() ?? '').padLeft(3);
      final modLn = (modifiedLineNumber?.toString() ?? '').padLeft(3);
      content ??= '[[[[[ WARNING: LINE DOES NOT EXIST ]]]]]';
      result.add('$specialChar $origLn $modLn $content');
    }

    void pushUnmodified(int lineNumber, int lineDelta) => pushLine(
      ' ',
      lineNumber,
      lineNumber + lineDelta,
      originalLines.elementAtOrNull(lineNumber - 1),
    );

    var lineDelta = 0;

    final groups = replacements.splitBetween(
      (e1, e2) => e1.lineRange.distanceToRange(e2.lineRange) > 5,
    );
    for (final (index, edits) in groups.indexed) {
      if (index > 0) {
        result.add('---');
      }

      var lastLineNumber = edits.first.lineRange.startLineNumber - 2;

      for (final edit in edits) {
        final range = edit.lineRange;
        for (
          var i = math.max(1, lastLineNumber);
          i < range.startLineNumber;
          i++
        ) {
          pushUnmodified(i, lineDelta);
        }

        for (
          var i = range.startLineNumber;
          i < range.endLineNumberExclusive;
          i++
        ) {
          pushLine('-', i, null, originalLines.elementAtOrNull(i - 1));
        }
        for (final (i, line) in edit.newLines.indexed) {
          pushLine('+', null, range.startLineNumber + lineDelta + i, line);
        }

        lastLineNumber = range.endLineNumberExclusive;

        lineDelta += edit._lengthDelta;
      }

      final end = math.min(lastLineNumber + 2, originalLines.length);
      for (var i = lastLineNumber; i <= end; i++) {
        pushUnmodified(i, lineDelta);
      }
    }

    return result.join('\n');
  }

  List<String> apply(List<String> lines) {
    final result = <String>[];

    var currentLineIndex = 0;

    for (final edit in replacements) {
      final start = edit.lineRange.startLineNumber - 1;
      result
        ..addAll(lines.skip(currentLineIndex).take(start - currentLineIndex))
        ..addAll(edit.newLines);
      currentLineIndex = edit.lineRange.endLineNumberExclusive - 1;
    }

    result.addAll(lines.skip(currentLineIndex));

    return result;
  }

  /// Creates an edit that reverts this edit of [originalLines].
  LineEdit inverse(List<String> originalLines) {
    final newRanges = newLineRanges;
    return LineEdit([
      for (final (idx, e) in replacements.indexed)
        LineReplacement(
          newRanges[idx],
          e.lineRange.toOffsetRange().slice(originalLines),
        ),
    ]);
  }
}

/// The replacement of a range of lines by new lines.
class const LineReplacement(
  final LineRange lineRange,
  final List<String> newLines,
) {
  new deserialize(List<Object?> e)
    : this(
        LineRange(e[0]! as int, e[1]! as int),
        (e[2]! as List<Object?>).cast(),
      );

  factory fromSingleTextEdit(TextReplacement edit, AbstractText initialValue) {
    // 1: ab[cde
    // 2: fghijk
    // 3: lmn]opq

    // replaced with

    // 1n: 123
    // 2n: 456
    // 3n: 789

    // simple solution: replace [1..4) with [1n..4n)

    final range = edit.range;
    final transformer = initialValue.transformer;
    var newLines = splitLines(edit.text);
    var startLineNumber = range.startLineNumber;
    final survivingFirstLineText = initialValue.getValueOfRange(
      Range.fromPositions(
        Position(range.startLineNumber, 1),
        range.startPosition,
      ),
    );
    newLines.first = survivingFirstLineText + newLines.first;

    var endLineNumberEx = range.endLineNumber + 1;
    final editEndLineNumberMaxColumn =
        transformer.getLineLength(range.endLineNumber) + 1;
    final survivingEndLineText = initialValue.getValueOfRange(
      Range.fromPositions(
        range.endPosition,
        Position(range.endLineNumber, editEndLineNumberMaxColumn),
      ),
    );
    newLines.last += survivingEndLineText;

    // Replacing [startLineNumber, endLineNumberEx) with newLines would be
    // correct, however it might not be minimal.

    final startBeforeNewLine =
        range.startColumn ==
        transformer.getLineLength(range.startLineNumber) + 1;
    final endAfterNewLine = range.endColumn == 1;

    if (startBeforeNewLine &&
        newLines.first.length == survivingFirstLineText.length) {
      // the replacement would not delete any text on the first line
      startLineNumber++;
      newLines = newLines.sublist(1);
    }

    if (newLines.isNotEmpty &&
        startLineNumber < endLineNumberEx &&
        endAfterNewLine &&
        newLines.last.length == survivingEndLineText.length) {
      // the replacement would not delete any text on the last line
      endLineNumberEx--;
      newLines.removeLast();
    }

    return LineReplacement(
      LineRange(startLineNumber, endLineNumberEx),
      newLines,
    );
  }

  int get _lengthDelta => newLines.length - lineRange.length;

  TextReplacement toSingleTextEdit(AbstractText initialValue) {
    final transformer = initialValue.transformer;
    final LineRange(:startLineNumber, :endLineNumberExclusive) = lineRange;
    if (newLines.isEmpty) {
      // Deletion
      final textLen = transformer.textLength;
      if (endLineNumberExclusive == textLen.lineCount + 2) {
        final startPos = startLineNumber > 1
            ? Position(
                startLineNumber - 1,
                transformer.getLineLength(startLineNumber - 1) + 1,
              )
            // Delete everything.
            // In terms of lines, this would end up with 0 lines.
            // However, a string has always 1 line (which can be empty).
            : const Position(1, 1);

        final lastPosition = textLen.addToPosition(const Position(1, 1));
        return TextReplacement(Range.fromPositions(startPos, lastPosition), '');
      } else {
        return TextReplacement(
          Range(startLineNumber, 1, endLineNumberExclusive, 1),
          '',
        );
      }
    } else if (lineRange.isEmpty) {
      // Insertion
      if (startLineNumber == transformer.textLength.lineCount + 2) {
        final endLineNumber = startLineNumber - 1;
        final column = transformer.getLineLength(endLineNumber) + 1;
        return TextReplacement(
          Range.fromPositions(Position(endLineNumber, column)),
          newLines.map((l) => '\n$l').join(),
        );
      } else {
        return TextReplacement(
          Range.fromPositions(Position(startLineNumber, 1)),
          newLines.map((l) => '$l\n').join(),
        );
      }
    } else {
      final endLineNumber = endLineNumberExclusive - 1;
      final endLineNumberMaxColumn =
          transformer.getLineLength(endLineNumber) + 1;
      // Don't add \n to the last line. This is because we subtract one from
      // lineRange.endLineNumberExclusive for endLineNumber.
      return TextReplacement(
        Range(startLineNumber, 1, endLineNumber, endLineNumberMaxColumn),
        newLines.join('\n'),
      );
    }
  }

  StringReplacement toSingleEdit(AbstractText initialValue) => initialValue
      .transformer
      .getStringReplacement(toSingleTextEdit(initialValue));

  @override
  String toString() => '$lineRange->${jsonEncode(newLines)}';

  List<Object?> serialize() => [
    lineRange.startLineNumber,
    lineRange.endLineNumberExclusive,
    newLines,
  ];

  /// Takes away the lines that the old and the new text have in common at the
  /// start, and then at the end.
  LineReplacement removeCommonSuffixPrefixLines(AbstractText initialValue) {
    var LineRange(:startLineNumber, endLineNumberExclusive: endLineNumberEx) =
        lineRange;

    var trimStartCount = 0;
    while (startLineNumber < endLineNumberEx &&
        trimStartCount < newLines.length &&
        newLines[trimStartCount] == initialValue.getLineAt(startLineNumber)) {
      startLineNumber++;
      trimStartCount++;
    }

    var trimEndCount = 0;
    while (startLineNumber < endLineNumberEx &&
        trimEndCount + trimStartCount < newLines.length &&
        newLines[newLines.length - 1 - trimEndCount] ==
            initialValue.getLineAt(endLineNumberEx - 1)) {
      endLineNumberEx--;
      trimEndCount++;
    }

    if (trimStartCount == 0 && trimEndCount == 0) {
      return this;
    }
    return LineReplacement(
      LineRange(startLineNumber, endLineNumberEx),
      newLines.sublist(trimStartCount, newLines.length - trimEndCount),
    );
  }

  LineEdit toLineEdit() => LineEdit([this]);
}
