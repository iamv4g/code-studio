// Upstream: src/vs/editor/test/browser/commands/sideEditing.test.ts
import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

import '../test_code_editor.dart';

/// Makes [edits] beside an editor with [selections] and expects what is there
/// afterwards.
void _testCommand(
  List<String> lines,
  List<Selection> selections,
  List<SingleEditOperation> edits,
  List<String> expectedLines,
  List<Selection> expectedSelections,
) => withTestCodeEditor(lines.join('\n'), (editor) {
  editor
    ..selections = selections
    ..model.applyEdits(edits);
  expect(editor.model.getLinesContent(), expectedLines);
  expect(editor.selections, expectedSelections);
});

/// Replaces the columns [edit] of the first line by [text], beside a selection
/// of the columns [selection] in both directions. The selection is then
/// [expected], or [forced] if the edit moves the markers at its place.
typedef _Case = (
  String name, {
  (int, int) selection,
  (int, int) edit,
  String text,
  (int, int) expected,
  (int, int) forced,
});

void _registerTests(List<_Case> cases) {
  for (final (name, :selection, :edit, :text, :expected, :forced) in cases) {
    test(name, () {
      for (final direction in SelectionDirection.values) {
        for (final (forceMoveMarkers, (start, end)) in [
          (false, expected),
          (true, forced),
        ]) {
          withTestCodeEditor('My First Line\nMy Second Line\nThird Line', (
            editor,
          ) {
            Selection select(int start, int end) =>
                .fromRange(Range(1, start, 1, end), direction);
            editor
              ..selections = [select(selection.$1, selection.$2)]
              ..model.applyEdits([
                SingleEditOperation(
                  range: Range(1, edit.$1, 1, edit.$2),
                  text: text,
                  forceMoveMarkers: forceMoveMarkers,
                ),
              ]);
            expect(editor.selections, [
              select(start, end),
            ], reason: '$direction, forced: $forceMoveMarkers');
          });
        }
      }
    });
  }
}

void main() {
  group('Editor Side Editing - collapsed selection', () {
    test(
      'replace at selection',
      () => _testCommand(
        const ['first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 1, 1, 1)],
        const [
          SingleEditOperation.replace(Selection(1, 1, 1, 1), 'something '),
        ],
        const ['something first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 11, 1, 11)],
      ),
    );

    test(
      'replace at selection 2',
      () => _testCommand(
        const ['first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 1, 1, 6)],
        const [SingleEditOperation.replace(Selection(1, 1, 1, 6), 'something')],
        const ['something', 'second line', 'third line', 'fourth'],
        const [Selection(1, 1, 1, 10)],
      ),
    );

    test(
      'insert at selection',
      () => _testCommand(
        const ['first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 1, 1, 1)],
        [SingleEditOperation.insert(const Position(1, 1), 'something ')],
        const ['something first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 11, 1, 11)],
      ),
    );

    test(
      'insert at selection sitting on max column',
      () => _testCommand(
        const ['first', 'second line', 'third line', 'fourth'],
        const [Selection(1, 6, 1, 6)],
        [SingleEditOperation.insert(const Position(1, 6), ' something\nnew ')],
        const [
          'first something',
          'new ',
          'second line',
          'third line',
          'fourth',
        ],
        const [Selection(2, 5, 2, 5)],
      ),
    );

    test(
      'issue #3994: replace on top of selection',
      () => _testCommand(
        const ['\$obj = New-Object "system.col"'],
        const [Selection(1, 30, 1, 30)],
        const [
          SingleEditOperation.replaceMove(
            Range(1, 19, 1, 31),
            '"System.Collections"',
          ),
        ],
        const ['\$obj = New-Object "System.Collections"'],
        const [Selection(1, 39, 1, 39)],
      ),
    );

    test(
      'issue #15267: Suggestion that adds a line - cursor goes to the wrong line ',
      () => _testCommand(
        const [
          'package main',
          '',
          'import (',
          '	"fmt"',
          ')',
          '',
          'func main(',
          '	fmt.Println(strings.Con)',
          '}',
        ],
        const [Selection(8, 25, 8, 25)],
        const [
          SingleEditOperation.replaceMove(Range(5, 1, 5, 1), '\t"strings"\n'),
        ],
        const [
          'package main',
          '',
          'import (',
          '	"fmt"',
          '	"strings"',
          ')',
          '',
          'func main(',
          '	fmt.Println(strings.Con)',
          '}',
        ],
        const [Selection(9, 25, 9, 25)],
      ),
    );

    test(
      'issue #15236: Selections broke after deleting text using vscode.TextEditor.edit ',
      () => _testCommand(
        const ['foofoofoo, foofoofoo, bar'],
        const [Selection(1, 1, 1, 10), Selection(1, 12, 1, 21)],
        const [
          SingleEditOperation.replace(Range(1, 1, 1, 10), ''),
          SingleEditOperation.replace(Range(1, 12, 1, 21), ''),
        ],
        const [', , bar'],
        const [Selection(1, 1, 1, 1), Selection(1, 3, 1, 3)],
      ),
    );
  });

  group('SideEditing', () {
    group('insert', () {
      group('collapsed sel', () {
        _registerTests(const [
          (
            'before',
            selection: (4, 4),
            edit: (3, 3),
            text: 'xx',
            expected: (6, 6),
            forced: (6, 6),
          ),
          (
            'equal',
            selection: (4, 4),
            edit: (4, 4),
            text: 'xx',
            expected: (6, 6),
            forced: (6, 6),
          ),
          (
            'after',
            selection: (4, 4),
            edit: (5, 5),
            text: 'xx',
            expected: (4, 4),
            forced: (4, 4),
          ),
        ]);
      });
      group('non-collapsed dec', () {
        _registerTests(const [
          (
            'before',
            selection: (4, 9),
            edit: (3, 3),
            text: 'xx',
            expected: (6, 11),
            forced: (6, 11),
          ),
          (
            'start',
            selection: (4, 9),
            edit: (4, 4),
            text: 'xx',
            expected: (4, 11),
            forced: (6, 11),
          ),
          (
            'inside',
            selection: (4, 9),
            edit: (5, 5),
            text: 'xx',
            expected: (4, 11),
            forced: (4, 11),
          ),
          (
            'end',
            selection: (4, 9),
            edit: (9, 9),
            text: 'xx',
            expected: (4, 11),
            forced: (4, 11),
          ),
          (
            'after',
            selection: (4, 9),
            edit: (10, 10),
            text: 'xx',
            expected: (4, 9),
            forced: (4, 9),
          ),
        ]);
      });
    });
    group('delete', () {
      group('collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 4),
            edit: (1, 3),
            text: '',
            expected: (2, 2),
            forced: (2, 2),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 4),
            edit: (2, 4),
            text: '',
            expected: (2, 2),
            forced: (2, 2),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 4),
            edit: (3, 5),
            text: '',
            expected: (3, 3),
            forced: (3, 3),
          ),
          (
            'edit.start >= range.end',
            selection: (4, 4),
            edit: (4, 6),
            text: '',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start > range.end',
            selection: (4, 4),
            edit: (5, 7),
            text: '',
            expected: (4, 4),
            forced: (4, 4),
          ),
        ]);
      });
      group('non-collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 9),
            edit: (1, 3),
            text: '',
            expected: (2, 7),
            forced: (2, 7),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 9),
            edit: (2, 4),
            text: '',
            expected: (2, 7),
            forced: (2, 7),
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (3, 5),
            text: '',
            expected: (3, 7),
            forced: (3, 7),
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (3, 9),
            text: '',
            expected: (3, 3),
            forced: (3, 3),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (3, 10),
            text: '',
            expected: (3, 3),
            forced: (3, 3),
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (4, 6),
            text: '',
            expected: (4, 7),
            forced: (4, 7),
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (4, 9),
            text: '',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (4, 10),
            text: '',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            selection: (4, 9),
            edit: (5, 7),
            text: '',
            expected: (4, 7),
            forced: (4, 7),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            selection: (4, 9),
            edit: (5, 9),
            text: '',
            expected: (4, 5),
            forced: (4, 5),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            selection: (4, 9),
            edit: (5, 10),
            text: '',
            expected: (4, 5),
            forced: (4, 5),
          ),
          (
            'edit.start == range.end',
            selection: (4, 9),
            edit: (9, 11),
            text: '',
            expected: (4, 9),
            forced: (4, 9),
          ),
          (
            'edit.start > range.end',
            selection: (4, 9),
            edit: (10, 11),
            text: '',
            expected: (4, 9),
            forced: (4, 9),
          ),
        ]);
      });
    });
    group('replace short', () {
      group('collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 4),
            edit: (1, 3),
            text: 'c',
            expected: (3, 3),
            forced: (3, 3),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 4),
            edit: (2, 4),
            text: 'c',
            expected: (3, 3),
            forced: (3, 3),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 4),
            edit: (3, 5),
            text: 'c',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start >= range.end',
            selection: (4, 4),
            edit: (4, 6),
            text: 'c',
            expected: (4, 4),
            forced: (5, 5),
          ),
          (
            'edit.start > range.end',
            selection: (4, 4),
            edit: (5, 7),
            text: 'c',
            expected: (4, 4),
            forced: (4, 4),
          ),
        ]);
      });
      group('non-collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 9),
            edit: (1, 3),
            text: 'c',
            expected: (3, 8),
            forced: (3, 8),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 9),
            edit: (2, 4),
            text: 'c',
            expected: (3, 8),
            forced: (3, 8),
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (3, 5),
            text: 'c',
            expected: (4, 8),
            forced: (4, 8),
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (3, 9),
            text: 'c',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (3, 10),
            text: 'c',
            expected: (4, 4),
            forced: (4, 4),
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (4, 6),
            text: 'c',
            expected: (4, 8),
            forced: (5, 8),
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (4, 9),
            text: 'c',
            expected: (4, 5),
            forced: (5, 5),
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (4, 10),
            text: 'c',
            expected: (4, 5),
            forced: (5, 5),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            selection: (4, 9),
            edit: (5, 7),
            text: 'c',
            expected: (4, 8),
            forced: (4, 8),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            selection: (4, 9),
            edit: (5, 9),
            text: 'c',
            expected: (4, 6),
            forced: (4, 6),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            selection: (4, 9),
            edit: (5, 10),
            text: 'c',
            expected: (4, 6),
            forced: (4, 6),
          ),
          (
            'edit.start == range.end',
            selection: (4, 9),
            edit: (9, 11),
            text: 'c',
            expected: (4, 9),
            forced: (4, 10),
          ),
          (
            'edit.start > range.end',
            selection: (4, 9),
            edit: (10, 11),
            text: 'c',
            expected: (4, 9),
            forced: (4, 9),
          ),
        ]);
      });
    });
    group('replace long', () {
      group('collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 4),
            edit: (1, 3),
            text: 'cccc',
            expected: (6, 6),
            forced: (6, 6),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 4),
            edit: (2, 4),
            text: 'cccc',
            expected: (6, 6),
            forced: (6, 6),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 4),
            edit: (3, 5),
            text: 'cccc',
            expected: (4, 4),
            forced: (7, 7),
          ),
          (
            'edit.start >= range.end',
            selection: (4, 4),
            edit: (4, 6),
            text: 'cccc',
            expected: (4, 4),
            forced: (8, 8),
          ),
          (
            'edit.start > range.end',
            selection: (4, 4),
            edit: (5, 7),
            text: 'cccc',
            expected: (4, 4),
            forced: (4, 4),
          ),
        ]);
      });
      group('non-collapsed dec', () {
        _registerTests(const [
          (
            'edit.end < range.start',
            selection: (4, 9),
            edit: (1, 3),
            text: 'cccc',
            expected: (6, 11),
            forced: (6, 11),
          ),
          (
            'edit.end <= range.start',
            selection: (4, 9),
            edit: (2, 4),
            text: 'cccc',
            expected: (4, 11),
            forced: (6, 11),
          ),
          (
            'edit.start < range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (3, 5),
            text: 'cccc',
            expected: (4, 11),
            forced: (7, 11),
          ),
          (
            'edit.start < range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (3, 9),
            text: 'cccc',
            expected: (4, 7),
            forced: (7, 7),
          ),
          (
            'edit.start < range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (3, 10),
            text: 'cccc',
            expected: (4, 7),
            forced: (7, 7),
          ),
          (
            'edit.start == range.start && edit.end < range.end',
            selection: (4, 9),
            edit: (4, 6),
            text: 'cccc',
            expected: (4, 11),
            forced: (8, 11),
          ),
          (
            'edit.start == range.start && edit.end == range.end',
            selection: (4, 9),
            edit: (4, 9),
            text: 'cccc',
            expected: (4, 8),
            forced: (8, 8),
          ),
          (
            'edit.start == range.start && edit.end > range.end',
            selection: (4, 9),
            edit: (4, 10),
            text: 'cccc',
            expected: (4, 8),
            forced: (8, 8),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end < range.end',
            selection: (4, 9),
            edit: (5, 7),
            text: 'cccc',
            expected: (4, 11),
            forced: (4, 11),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end == range.end',
            selection: (4, 9),
            edit: (5, 9),
            text: 'cccc',
            expected: (4, 9),
            forced: (4, 9),
          ),
          (
            'edit.start > range.start && edit.start < range.end && edit.end > range.end',
            selection: (4, 9),
            edit: (5, 10),
            text: 'cccc',
            expected: (4, 9),
            forced: (4, 9),
          ),
          (
            'edit.start == range.end',
            selection: (4, 9),
            edit: (9, 11),
            text: 'cccc',
            expected: (4, 9),
            forced: (4, 13),
          ),
          (
            'edit.start > range.end',
            selection: (4, 9),
            edit: (10, 11),
            text: 'cccc',
            expected: (4, 9),
            forced: (4, 9),
          ),
        ]);
      });
    });
  });
}
