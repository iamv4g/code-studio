// Upstream: src/vs/editor/contrib/linesOperations/test/browser/sortLinesCommand.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/collation.dart';
import 'package:donaco/src/editor/contrib/lines_operations/browser/sort_lines_command.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_command.dart';

void testSortLinesAscendingCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) => SortLinesCommand(
    selection,
    isDescending: false,
    compare: Collation().compare,
  ),
  expectedLines,
  expectedSelection,
);

void testSortLinesDescendingCommand(
  List<String> lines,
  Selection selection,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) => SortLinesCommand(
    selection,
    isDescending: true,
    compare: Collation().compare,
  ),
  expectedLines,
  expectedSelection,
);

void main() {
  group('Editor Contrib - Sort Lines Command', () {
    test('no op unless at least two lines selected 1', () {
      testSortLinesAscendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 1, 1),
      );
    });

    test('no op unless at least two lines selected 2', () {
      testSortLinesAscendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 2, 1),
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 3, 2, 1),
      );
    });

    test('sorting two lines ascending', () {
      testSortLinesAscendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(3, 3, 4, 2),
        ['first', 'second line', 'fourth line', 'third line', 'fifth'],
        const Selection(3, 3, 4, 1),
      );
    });

    test('sorting first 4 lines ascending', () {
      testSortLinesAscendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 5, 1),
        ['first', 'fourth line', 'second line', 'third line', 'fifth'],
        const Selection(1, 1, 5, 1),
      );
    });

    test('sorting all lines ascending', () {
      testSortLinesAscendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 5, 6),
        ['fifth', 'first', 'fourth line', 'second line', 'third line'],
        const Selection(1, 1, 5, 11),
      );
    });

    test('sorting first 4 lines descending', () {
      testSortLinesDescendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 5, 1),
        ['third line', 'second line', 'fourth line', 'first', 'fifth'],
        const Selection(1, 1, 5, 1),
      );
    });

    test('sorting all lines descending', () {
      testSortLinesDescendingCommand(
        ['first', 'second line', 'third line', 'fourth line', 'fifth'],
        const Selection(1, 1, 5, 6),
        ['third line', 'second line', 'fourth line', 'first', 'fifth'],
        const Selection(1, 1, 5, 6),
      );
    });
  });
}
