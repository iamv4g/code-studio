import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/text_anchor.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_code_editor.dart';

void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  /// Where [anchor] is after [edits], and whether one of them was at its line.
  (int, int?, {bool isConcerned}) follow(
    String text,
    TextAnchor anchor,
    List<SingleEditOperation> edits,
  ) {
    late bool isConcerned;
    withTestCodeEditor(text, (editor) {
      anchor.validateIn(editor.model);
      final listener = editor.model.onDidChangeContent.listen((event) {
        isConcerned = TextAnchorChanges(event.changes).move(anchor);
      });
      editor.model.applyEdits(edits);
      listener.dispose();
    });
    return (anchor.lineNumber, anchor.column, isConcerned: isConcerned);
  }

  SingleEditOperation edit(int line, int from, int to, String text) =>
      SingleEditOperation(range: Range(line, from, line, to), text: text);

  group('TextAnchor', () {
    test('knows its line and its column', () {
      final anchor = TextAnchor(2, 3);
      expect((anchor.lineNumber, anchor.column), (2, 3));
      anchor.moveTo(4, null);
      expect((anchor.lineNumber, anchor.column), (4, null));
      anchor.moveTo(1, 5);
      expect((anchor.lineNumber, anchor.column), (1, 5));
    });

    test('goes to the nearest place that is in the text', () {
      withTestCodeEditor('one\nfour', (editor) {
        for (final (lineNumber, column, expected) in const [
          (1, 2, Position(1, 2)),
          (1, 9, Position(1, 4)),
          (1, 0, Position(1, 1)),
          (0, 3, Position(1, 1)),
          (7, 1, Position(2, 5)),
          (2, null, Position(2, 5)),
        ]) {
          final anchor = TextAnchor(lineNumber, column);
          expect(anchor.validateIn(editor.model), expected);
          expect(anchor.lineNumber, expected.lineNumber);
          expect(anchor.column, column == null ? null : expected.column);
        }
      });
    });

    test('stays with what stands in front of it', () {
      TextAnchor at(int? column) => TextAnchor(2, column);
      // In front of it
      expect(follow('a\nbcd', at(3), [edit(2, 1, 1, 'xy')]), (
        2,
        5,
        isConcerned: true,
      ));
      // At its place, which is behind it
      expect(follow('a\nbcd', at(3), [edit(2, 3, 3, 'xy')]), (
        2,
        3,
        isConcerned: true,
      ));
      // A line that is broken in front of it takes it along.
      expect(follow('a\nbcd', at(3), [edit(2, 2, 2, '\nx')]), (
        3,
        3,
        isConcerned: true,
      ));
    });

    test('stays behind a line that gets longer', () {
      expect(follow('a\nbcd', TextAnchor(2, null), [edit(2, 4, 4, 'xy\nz')]), (
        2,
        null,
        isConcerned: true,
      ));
    });

    test('is not concerned by lines above it that come or go', () {
      expect(
        follow('a\nb\nc\nd', TextAnchor(4, 2), [
          edit(1, 1, 1, '\n\n\n'),
          const SingleEditOperation(range: Range(2, 1, 3, 1), text: ''),
        ]),
        (6, 2, isConcerned: false),
      );
    });

    test('is concerned by what begins in the next line, but stays', () {
      expect(follow('a\nb\nc', TextAnchor(1, 2), [edit(2, 1, 2, '')]), (
        1,
        2,
        isConcerned: true,
      ));
    });

    test('is not concerned by what is further below than the next line', () {
      expect(follow('a\nb\nc', TextAnchor(1, 2), [edit(3, 1, 1, '\n')]), (
        1,
        2,
        isConcerned: false,
      ));
    });

    test('stays in its line when the start of that is deleted around it', () {
      expect(follow('a\nbcde', TextAnchor(2, 2), [edit(2, 1, 4, '')]), (
        2,
        1,
        isConcerned: true,
      ));
    });

    test(
      'stays where a part begins that is deleted, unless it is behind a line',
      () {
        const line = SingleEditOperation(range: Range(2, 1, 3, 1), text: '');
        expect(follow('a\nb\nc', TextAnchor(2, 1), [line]), (
          2,
          1,
          isConcerned: true,
        ));
        expect(follow('a\nb\nc', TextAnchor(2, null), [line]), (
          1,
          null,
          isConcerned: true,
        ));
      },
    );

    test('is where it was after an empty line has come in front and gone', () {
      withTestCodeEditor('a\nb\nc', (editor) {
        final anchor = TextAnchor(2, 1)..validateIn(editor.model);
        final listener = editor.model.onDidChangeContent.listen(
          (event) => TextAnchorChanges(event.changes).move(anchor),
        );
        editor.model
          ..applyEdits([edit(2, 1, 1, '\n')])
          ..applyEdits([
            const SingleEditOperation(range: Range(2, 1, 3, 1), text: ''),
          ]);
        expect((anchor.lineNumber, anchor.column), (2, 1));
        listener.dispose();
      });
    });

    test('for a line stays with what is left behind a deleted part', () {
      int delete(TextAnchor anchor, Range range) {
        final (line, _, isConcerned: _) = follow('a\nb\nc\nd', anchor, [
          SingleEditOperation(range: range, text: ''),
        ]);
        return line;
      }

      expect(delete(.forLine(3), const Range(2, 1, 4, 1)), 2);
      expect(delete(TextAnchor(3, 1), const Range(2, 1, 4, 1)), 1);
      expect(delete(.forLine(3), const Range(2, 1, 3, 1)), 2);
      expect(delete(.forLine(3), const Range(1, 2, 3, 2)), 1);
    });

    test('for a line goes with its text through Backspace and undo', () {
      (int, int?) insert(TextAnchor anchor, String text) {
        final (line, column, isConcerned: _) = follow('ab', anchor, [
          edit(1, 2, 2, text),
        ]);
        return (line, column);
      }

      final joined = TextAnchor.forLine(2);
      follow('a\nb', joined, [
        const SingleEditOperation(range: Range(1, 2, 2, 1), text: ''),
      ]);
      expect((joined.lineNumber, joined.column), (1, 2));
      expect(insert(joined, '\n'), (2, 1));
      expect(insert(TextAnchor(1, 2), '\n'), (1, 2));
      // At its start it stays, as any other.
      final (line, column, isConcerned: _) = follow('ab', .forLine(1), [
        edit(1, 1, 1, '\n'),
      ]);
      expect((line, column), (1, 1));
    });

    test('does not leave what is put in place of its text', () {
      const all = Range(1, 1, 4, 2);
      expect(
        follow('a\nb\nc\nd', TextAnchor(3, 1), const [
          SingleEditOperation(range: all, text: 'x\nyz'),
        ]),
        (2, 3, isConcerned: true),
      );
      expect(
        follow('a\nb\nc\nd', TextAnchor(3, 1), const [
          SingleEditOperation(range: all, text: 'x\ny\nz\nz'),
        ]),
        (3, 1, isConcerned: true),
      );
    });
  });
}
