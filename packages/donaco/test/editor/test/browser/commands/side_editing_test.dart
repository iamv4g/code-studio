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

  group('SideEditing', () {});
}
