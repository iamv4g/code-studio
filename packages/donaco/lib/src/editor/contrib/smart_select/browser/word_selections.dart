import '../../../../base/common/char_code.dart';
import '../../../../base/common/strings.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';

/// The word at [position] and the whole text, which are always there to select.
/// Before the word comes the part of it, such as `foo` in `fooBar`, with
/// [selectSubwords], and instead of it a line that has only white space.
List<Range> wordSelections(
  ITextModel model,
  Position position, {
  required bool selectSubwords,
}) {
  final Position(:lineNumber, :column) = position;
  Range inLine(int start, int end) => Range(lineNumber, start, lineNumber, end);

  final word = model.getWordAtPosition(position);
  return [
    if (word != null) ...[
      if (selectSubwords)
        if (_partAt(word.word, column - word.startColumn)
            case (final start, final end) when start < end)
          inLine(word.startColumn + start, word.startColumn + end),
      inLine(word.startColumn, word.endColumn),
    ],
    if (model.getLineLength(lineNumber) > 0 &&
        model.getLineFirstNonWhitespaceColumn(lineNumber) == 0)
      inLine(1, model.getLineMaxColumn(lineNumber)),
    model.fullModelRange,
  ];
}

/// The part of [word] at [offset], which can be its end. Parts end at `_` and `-`,
/// and before a capital letter behind a small one.
(int, int) _partAt(String word, int offset) {
  bool isSign(int unit) => unit == CharCode.underline || unit == CharCode.dash;
  int? unitAt(int i) => i < word.length ? word.codeUnitAt(i) : null;
  bool startsAt(int? unit, int? before) =>
      unit != null &&
      isUpperAsciiLetter(unit) &&
      before != null &&
      isLowerAsciiLetter(before);

  var start = offset;
  while (start > 0) {
    final before = word.codeUnitAt(start - 1);
    if (isSign(before) || startsAt(unitAt(start), before)) break;
    start--;
  }

  // As upstream, the first unit of this part stands for the one before the offset.
  var before = unitAt(start);
  var end = offset;
  while (end < word.length) {
    final unit = word.codeUnitAt(end);
    if (isSign(unit) || startsAt(unit, before)) break;
    before = unit;
    end++;
  }
  return (start, end);
}
