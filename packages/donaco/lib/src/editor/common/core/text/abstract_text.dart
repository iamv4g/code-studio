import 'dart:math' as math;

import '../../../../base/common/assert.dart';
import '../../../../base/common/js_number.dart';
import '../../../../base/common/strings.dart' as strings;
import '../position.dart';
import '../range.dart';
import '../ranges/line_range.dart';
import '../ranges/offset_range.dart';
import 'position_to_offset.dart';
import 'text_length.dart';

/// A text that can be read by ranges.
abstract class AbstractText {
  String getValueOfRange(Range range);

  TextLength get length;

  Position get endPositionExclusive =>
      length.addToPosition(const Position(1, 1));

  LineRange get lineRange => length.toLineRange();

  String get value => getValueOfRange(length.toRange());

  String getValueOfOffsetRange(OffsetRange range) =>
      getValueOfRange(transformer.getRange(range));

  int getLineLength(int lineNumber) => getLineAt(lineNumber).length;

  /// Made of the [value] at the first use.
  late final PositionOffsetTransformer transformer = PositionOffsetTransformer(
    value,
  );

  String getLineAt(int lineNumber) =>
      getValueOfRange(Range(lineNumber, 1, lineNumber, kMaxSafeInteger));

  List<String> get lines => strings.splitLines(value);

  List<String> getLinesOfRange(LineRange range) =>
      range.mapToLineArray(getLineAt);

  /// Whether both have the same [value].
  ///
  /// This is not `==`, because a text may read from something that changes.
  bool equals(AbstractText other) =>
      identical(this, other) || value == other.value;
}

/// A text whose lines come from a function.
class LineBasedText(
  final String Function(int lineNumber) _getLineContent,
  final int _lineCount,
) extends AbstractText {
  this {
    assertThat(_lineCount >= 1);
  }

  @override
  String getValueOfRange(Range range) {
    String from(String line, int column) =>
        line.substring((column - 1).clamp(0, line.length));

    if (range.isSingleLine) {
      return OffsetRange(
        range.startColumn - 1,
        range.endColumn - 1,
      ).substring(_getLineContent(range.startLineNumber));
    }
    final result = StringBuffer(
      from(_getLineContent(range.startLineNumber), range.startColumn),
    );
    for (var i = range.startLineNumber + 1; i < range.endLineNumber; i++) {
      result
        ..write('\n')
        ..write(_getLineContent(i));
    }
    result
      ..write('\n')
      ..write(
        OffsetRange(
          0,
          math.max(0, range.endColumn - 1),
        ).substring(_getLineContent(range.endLineNumber)),
      );
    return result.toString();
  }

  @override
  int getLineLength(int lineNumber) => _getLineContent(lineNumber).length;

  @override
  TextLength get length =>
      TextLength(_lineCount - 1, _getLineContent(_lineCount).length);
}

class ArrayText extends LineBasedText {
  new(List<String> lines)
    : super((lineNumber) => lines[lineNumber - 1], lines.length);
}

class StringText(@override final String value) extends AbstractText {
  @override
  String getValueOfRange(Range range) =>
      transformer.getOffsetRange(range).substring(value);

  @override
  TextLength get length => transformer.textLength;
}
