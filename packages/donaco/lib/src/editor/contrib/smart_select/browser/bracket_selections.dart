import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/model.dart';

/// How long to look for brackets in a text that is too long for a tree of them, for all
/// positions together.
const _kMaxDuration = Duration(milliseconds: 30);

/// For each of [positions] the text between the brackets around it and that text with
/// them, from the innermost pair to the outermost one. A pair of several lines also has
/// the text before it in its line, or in the line above if both begin in the same
/// column.
///
/// [stopwatch] is for a test, in place of one that begins now.
List<List<Range>> bracketSelections(
  ITextModel model,
  List<Position> positions, {
  Stopwatch? stopwatch,
}) {
  final clock = stopwatch ?? (Stopwatch()..start());
  return [
    for (final position in positions)
      [
        for (final (open, close) in model.bracketPairs.getPairsAround(
          position,
          _kMaxDuration - clock.elapsed,
        )) ...[
          .fromPositions(open.endPosition, close.startPosition),
          .fromPositions(open.startPosition, close.endPosition),
          if (open.startLineNumber != close.endLineNumber)
            ..._withTextBefore(
              model,
              .fromPositions(open.startPosition, close.endPosition),
            ),
        ],
      ],
  ];
}

Iterable<Range> _withTextBefore(ITextModel model, Range brackets) sync* {
  final Range(startLineNumber: line, :startColumn, :endPosition) = brackets;
  // xxxxxxxx {
  //
  // }
  var column = model.getLineFirstNonWhitespaceColumn(line);
  if (column != 0 && column != startColumn) {
    yield .fromPositions(Position(line, column), endPosition);
    yield .fromPositions(Position(line, 1), endPosition);
  }

  // xxxxxxxx
  // {
  //
  // }
  if (line == 1) return;
  final above = line - 1;
  column = model.getLineFirstNonWhitespaceColumn(above);
  if (column == startColumn &&
      column != model.getLineLastNonWhitespaceColumn(above)) {
    yield .fromPositions(Position(above, column), endPosition);
    yield .fromPositions(Position(above, 1), endPosition);
  }
}
