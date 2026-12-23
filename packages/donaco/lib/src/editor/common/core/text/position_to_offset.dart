import '../../../../base/common/arrays_find.dart';
import '../../../../base/common/char_code.dart';
import '../edits/string_edit.dart';
import '../edits/text_edit.dart';
import '../position.dart';
import '../range.dart';
import '../ranges/offset_range.dart';
import 'text_length.dart';

/// Converts between positions and offsets of one text.
abstract class PositionOffsetTransformerBase {
  int getOffset(Position position);

  OffsetRange getOffsetRange(Range range) =>
      OffsetRange(getOffset(range.startPosition), getOffset(range.endPosition));

  Position getPosition(int offset);

  Range getRange(OffsetRange offsetRange) => Range.fromPositions(
    getPosition(offsetRange.start),
    getPosition(offsetRange.endExclusive),
  );

  StringEdit getStringEdit(TextEdit edit) =>
      StringEdit([for (final e in edit.replacements) getStringReplacement(e)]);

  StringReplacement getStringReplacement(TextReplacement edit) =>
      StringReplacement(getOffsetRange(edit.range), edit.text);

  TextReplacement getTextReplacement(StringReplacement edit) =>
      TextReplacement(getRange(edit.replaceRange), edit.newText);

  TextEdit getTextEdit(StringEdit edit) =>
      TextEdit([for (final e in edit.replacements) getTextReplacement(e)]);
}

class PositionOffsetTransformer(final String text)
    extends PositionOffsetTransformerBase {
  late final ({List<int> starts, List<int> ends}) _lineOffsetsByLineIdx =
      _computeLineOffsets();

  ({List<int> starts, List<int> ends}) _computeLineOffsets() {
    final starts = [0];
    final ends = <int>[];

    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == CharCode.lineFeed) {
        starts.add(i + 1);
        if (i > 0 && text.codeUnitAt(i - 1) == CharCode.carriageReturn) {
          ends.add(i - 1);
        } else {
          ends.add(i);
        }
      }
    }
    ends.add(text.length);
    return (starts: starts, ends: ends);
  }

  @override
  int getOffset(Position position) {
    final valPos = _validatePosition(position);
    return _lineOffsetsByLineIdx.starts[valPos.lineNumber - 1] +
        valPos.column -
        1;
  }

  Position _validatePosition(Position position) {
    if (position.lineNumber < 1) {
      return const Position(1, 1);
    }
    final lineCount = textLength.lineCount + 1;
    if (position.lineNumber > lineCount) {
      final lineLength = getLineLength(lineCount);
      return Position(lineCount, lineLength + 1);
    }
    if (position.column < 1) {
      return Position(position.lineNumber, 1);
    }
    final lineLength = getLineLength(position.lineNumber);
    if (position.column - 1 > lineLength) {
      return Position(position.lineNumber, lineLength + 1);
    }
    return position;
  }

  @override
  Position getPosition(int offset) {
    final starts = _lineOffsetsByLineIdx.starts;
    final idx = findLastIdxMonotonous(starts, (i) => i <= offset);
    return Position(idx + 1, offset - starts[idx] + 1);
  }

  TextLength getTextLength(OffsetRange offsetRange) =>
      TextLength.ofRange(getRange(offsetRange));

  TextLength get textLength {
    final starts = _lineOffsetsByLineIdx.starts;
    return TextLength(starts.length - 1, text.length - starts.last);
  }

  int getLineLength(int lineNumber) =>
      _lineOffsetsByLineIdx.ends[lineNumber - 1] -
      _lineOffsetsByLineIdx.starts[lineNumber - 1];
}
