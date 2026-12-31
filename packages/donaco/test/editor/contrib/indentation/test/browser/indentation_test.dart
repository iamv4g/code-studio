// Upstream: src/vs/editor/contrib/indentation/test/browser/indentation.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/indentation/browser/indentation.dart';
import 'package:test/test.dart';

import '../../../../test/browser/test_command.dart';

void testToSpaces(
  List<String> lines,
  Selection selection,
  int tabSize,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) =>
      ConvertIndentationCommand(selection, tabSize, toSpaces: true),
  expectedLines,
  expectedSelection,
);

void testToTabs(
  List<String> lines,
  Selection selection,
  int tabSize,
  List<String> expectedLines,
  Selection expectedSelection,
) => testCommand(
  lines,
  selection,
  (_, selection) =>
      ConvertIndentationCommand(selection, tabSize, toSpaces: false),
  expectedLines,
  expectedSelection,
);

void main() {
  group('Change Indentation to Spaces - TypeScript/Javascript', () {
    test('single tabs only at start of line', () {
      testToSpaces(
        ['first', 'second line', 'third line', '\tfourth line', '\tfifth'],
        const Selection(2, 3, 2, 3),
        4,
        ['first', 'second line', 'third line', '    fourth line', '    fifth'],
        const Selection(2, 3, 2, 3),
      );
    });

    test('multiple tabs at start of line', () {
      testToSpaces(
        [
          '\t\tfirst',
          '\tsecond line',
          '\t\t\t third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 5, 1, 5),
        3,
        [
          '      first',
          '   second line',
          '          third line',
          'fourth line',
          'fifth',
        ],
        const Selection(1, 9, 1, 9),
      );
    });

    test('multiple tabs', () {
      testToSpaces(
        [
          '\t\tfirst\t',
          '\tsecond  \t line \t',
          '\t\t\t third line',
          ' \tfourth line',
          'fifth',
        ],
        const Selection(1, 5, 1, 5),
        2,
        [
          '    first\t',
          '  second  \t line \t',
          '       third line',
          '   fourth line',
          'fifth',
        ],
        const Selection(1, 7, 1, 7),
      );
    });

    test('empty lines', () {
      testToSpaces(
        ['\t\t\t', '\t', '\t\t'],
        const Selection(1, 4, 1, 4),
        2,
        ['      ', '  ', '    '],
        const Selection(1, 4, 1, 4),
      );
    });
  });

  group('Change Indentation to Tabs -  TypeScript/Javascript', () {
    test('spaces only at start of line', () {
      testToTabs(
        ['    first', 'second line', '    third line', 'fourth line', 'fifth'],
        const Selection(2, 3, 2, 3),
        4,
        ['\tfirst', 'second line', '\tthird line', 'fourth line', 'fifth'],
        const Selection(2, 3, 2, 3),
      );
    });

    test('multiple spaces at start of line', () {
      testToTabs(
        [
          'first',
          '   second line',
          '          third line',
          'fourth line',
          '     fifth',
        ],
        const Selection(1, 5, 1, 5),
        3,
        [
          'first',
          '\tsecond line',
          '\t\t\t third line',
          'fourth line',
          '\t  fifth',
        ],
        const Selection(1, 5, 1, 5),
      );
    });

    test('multiple spaces', () {
      testToTabs(
        [
          '      first   ',
          '  second     line \t',
          '       third line',
          '   fourth line',
          'fifth',
        ],
        const Selection(1, 8, 1, 8),
        2,
        [
          '\t\t\tfirst   ',
          '\tsecond     line \t',
          '\t\t\t third line',
          '\t fourth line',
          'fifth',
        ],
        const Selection(1, 5, 1, 5),
      );
    });

    test('issue #45996', () {
      testToSpaces(
        ['\tabc'],
        const Selection(1, 3, 1, 3),
        4,
        ['    abc'],
        const Selection(1, 6, 1, 6),
      );
    });
  });
}
