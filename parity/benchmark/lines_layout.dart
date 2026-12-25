import 'package:donaco/src/editor/common/view_layout/line_heights.dart';
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';

import 'measure.dart';

const _lineCount = 100000;

/// The same work as in `lines_layout.ts`: where the lines of a view are when a
/// file is scrolled, and when a line comes or goes in the middle of it.
void main() {
  _measureFile('plain lines');
  _measureFile('a height on every 100th line', heights: 1000);
  _measureFile('a space after every 100th line', spaces: 1000);
  _measureFile('both', heights: 1000, spaces: 1000);
  _measureFile('a height on every 10th line', heights: 10000);
  _measureOpening('open with 1000 heights', [
    for (var i = 0; i < 1000; i++) _heightOf(i, 100 * i + 50, 100 * i + 50),
  ]);
  _measureOpening('open with a height on all lines', [
    _heightOf(0, 1, _lineCount),
  ]);
}

CustomLineHeightData _heightOf(int id, int from, int to) =>
    CustomLineHeightData(
      'd$id',
      startLineNumber: from,
      endLineNumber: to,
      lineHeight: 30,
    );

LinesLayout _create(List<CustomLineHeightData> heights) => LinesLayout(
  _lineCount,
  defaultLineHeight: 20,
  paddingTop: 0,
  paddingBottom: 0,
  customLineHeights: heights,
);

/// Where a view of 50 lines begins, and where each of its lines is.
int _scrollTo(LinesLayout layout, int top) {
  final data = layout.getLinesViewportData(top, top + 1000);
  return data.startLineNumber + data.relativeVerticalOffset.length;
}

void _measureFile(String name, {int heights = 0, int spaces = 0}) {
  final layout = _create([
    for (var i = 0; i < heights; i++)
      if (_lineCount ~/ heights * i + _lineCount ~/ heights ~/ 2
          case final line)
        _heightOf(i, line, line),
  ]);
  layout.changeWhitespace((accessor) {
    for (var i = 0; i < spaces; i++) {
      accessor.insertWhitespace(
        _lineCount ~/ spaces * i + 10,
        ordinal: 0,
        height: 50,
        minWidth: 0,
      );
    }
  });
  final height = layout.linesTotalHeight;
  check(name, '$height ${_scrollTo(layout, height ~/ 2)}');

  var sum = 0;
  measure('$name: scroll', 1, (i) {
    sum += _scrollTo(layout, i * 7919 % height);
  });
  measure('$name: a line comes and goes', 2, (_) {
    layout.onLinesInserted(50001, 50001);
    sum += _scrollTo(layout, height ~/ 2) + layout.linesTotalHeight;
    layout.onLinesDeleted(50001, 50001);
    sum += _scrollTo(layout, height ~/ 2) + layout.linesTotalHeight;
  });
  keep(sum);
}

void _measureOpening(String name, List<CustomLineHeightData> heights) {
  check(name, _create(heights).linesTotalHeight);
  var sum = 0;
  measure(name, 1, (_) => sum += _create(heights).linesTotalHeight);
  keep(sum);
}
