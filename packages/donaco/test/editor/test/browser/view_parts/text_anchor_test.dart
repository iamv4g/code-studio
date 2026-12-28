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
        isConcerned = TextAnchorChanges(
          event.changes,
          editor.model,
        ).move(anchor);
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
          (event) =>
              TextAnchorChanges(event.changes, editor.model).move(anchor),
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

    test('stays behind an empty line after Enter and undo', () {
      withTestCodeEditor('a\n\nb', (editor) {
        final anchor = TextAnchor(2, null)..validateIn(editor.model);
        final listener = editor.model.onDidChangeContent.listen((event) {
          TextAnchorChanges(event.changes, editor.model).move(anchor);
          anchor.validateIn(editor.model);
        });
        editor.model
          ..pushStackElement()
          ..pushEditOperations(null, [edit(2, 1, 1, '\n')], null);
        expect(editor.model.getValue(), 'a\n\n\nb');
        expect(anchor.lineNumber, 2);
        editor.model.undo();
        expect(editor.model.getValue(), 'a\n\nb');
        expect((anchor.lineNumber, anchor.column), (2, null));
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

    test('stays behind its line when that is not all of the edit', () {
      const enter = SingleEditOperation(range: Range(1, 2, 1, 2), text: '\n');
      const line = SingleEditOperation(range: Range(2, 1, 3, 1), text: '');
      int followed(String text, List<SingleEditOperation> edits) =>
          follow(text, TextAnchor(2, null), edits).$1;

      // Its line is empty now, however the edit is written.
      expect(followed('a\nb\nc', [enter, line]), 2);
      expect(followed('a\nb\nc', [edit(2, 1, 2, '')]), 2);
      expect(
        followed('a\nb\nc', const [
          SingleEditOperation(range: Range(1, 2, 3, 1), text: '\n\n'),
        ]),
        2,
      );
      // The end of its line is deleted, and what was behind is parted from it again.
      expect(
        followed('a\nbc\nd', [
          edit(2, 2, 2, '\n'),
          const SingleEditOperation(range: Range(2, 2, 3, 1), text: ''),
        ]),
        2,
      );
    });

    test('goes behind the next line when the first one is deleted', () {
      withTestCodeEditor('a\nbc\nd', (editor) {
        final anchor = TextAnchor(1, null)..validateIn(editor.model);
        final listener = editor.model.onDidChangeContent.listen(
          (event) =>
              TextAnchorChanges(event.changes, editor.model).move(anchor),
        );
        editor.model.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 2, 1), text: ''),
        ]);
        expect(anchor.validateIn(editor.model), const Position(1, 3));
        listener.dispose();
      });
    });

    test('is between the same text after each small edit and its undo', () {
      final failures = <String>[];
      var count = 0;
      for (final text in _smallTexts) {
        withTestCodeEditor(text, (editor) {
          final model = editor.model;
          for (final edits in _smallEdits(text.length)) {
            model.setValue(text);
            final anchors = [
              for (var line = 1; line <= model.lineCount; line++) ...[
                TextAnchor(line, null),
                for (var i = 1; i <= model.getLineMaxColumn(line); i++)
                  TextAnchor(line, i),
              ],
            ];
            final before = [
              for (final anchor in anchors) anchor.validateIn(model),
            ];
            final listener = model.onDidChangeContent.listen((event) {
              final changes = TextAnchorChanges(event.changes, model);
              for (final anchor in anchors) {
                changes.move(anchor);
                anchor.validateIn(model);
              }
            });
            model
              ..pushStackElement()
              ..pushEditOperations(null, [
                for (final (from, to, text) in edits)
                  SingleEditOperation(
                    range: Range.fromPositions(
                      model.getPositionAt(from),
                      model.getPositionAt(to),
                    ),
                    text: text,
                  ),
              ], null)
              ..pushStackElement();
            final result = model.getValue();
            final after = [
              for (final anchor in anchors) anchor.validateIn(model),
            ];
            final isInsertion = edits.every((edit) => edit.$1 == edit.$2);
            final offsets = [
              for (final place in after) model.getOffsetAt(place),
            ];
            model.undo();
            for (final (i, anchor) in anchors.indexed) {
              count++;
              final isBehindLine = anchor.column == null;
              final isRight = _isBetweenTheSame(
                text,
                edits,
                _offsetIn(text, before[i]),
                offsets[i],
                isBehindLine: isBehindLine,
              );
              final undone = anchor.validateIn(model);
              if (!isRight || isInsertion && undone != before[i]) {
                failures.add(
                  '${[text, edits, result]}, ${isBehindLine ? 'behind the line' : 'at'} '
                  '${before[i]}: ${after[i]}, undone: $undone',
                );
              }
            }
            listener.dispose();
          }
        });
      }
      expect(count, greaterThan(10000));
      expect(failures, isEmpty);
    });
  });
}

/// All that have up to three characters, each a letter of its own or a line break.
final _smallTexts = [
  for (var length = 0; length <= 3; length++)
    for (var breaks = 0; breaks < 1 << length; breaks++)
      [for (var i = 0; i < length; i++) breaks >> i & 1 == 1 ? '\n' : 'abc'[i]]
          .join(),
];

/// All edits with one or two changes in a text of [length] characters.
Iterable<List<(int from, int to, String text)>> _smallEdits(int length) sync* {
  Iterable<(int, int, String)> changes(int first) sync* {
    for (var from = first; from <= length; from++) {
      for (var to = from; to <= length; to++) {
        for (final text in ['', 'x', '\n', 'x\n', '\nx', 'x\ny', '\n\n']) {
          if (from != to || text.isNotEmpty) {
            yield (from, to, text);
          }
        }
      }
    }
  }

  for (final change in changes(0)) {
    yield [change];
    for (final next in changes(change.$2)) {
      // Two at the same place are one.
      if (next.$2 != change.$1) {
        yield [change, next];
      }
    }
  }
}

int _offsetIn(String text, Position position) {
  var offset = 0;
  for (var line = 1; line < position.lineNumber; line++) {
    offset = text.indexOf('\n', offset) + 1;
  }
  return offset + position.column - 1;
}

/// Whether an anchor that was at [before] in [text] has passed nothing that is left
/// of it when it is at [after] behind [edits].
///
/// Each character carries its old offset here, and those that are new have none.
bool _isBetweenTheSame(
  String text,
  List<(int, int, String)> edits,
  int before,
  int after, {
  required bool isBehindLine,
}) {
  final result = [for (var i = 0; i < text.length; i++) (text[i], i)];
  for (final (from, to, text) in edits.reversed) {
    result.replaceRange(from, to, [
      for (final character in text.split('')) (character, -1),
    ]);
  }
  final front = result.lastIndexWhere((it) => it.$2 >= 0 && it.$2 < before);
  final behind = result.indexWhere((it) => it.$2 >= before);
  // It can go to the end of the line above.
  final isAbove = front >= 0 && result[front].$1 == '\n';
  if (after < (isAbove ? front : front + 1)) {
    return false;
  }
  if (behind < 0 || after <= behind) {
    return true;
  }
  // The end of a line has what is put behind that line in front of it, and the end of
  // the first one all that is left there.
  return isBehindLine &&
      !result.sublist(behind, after).any((it) => it.$1 == '\n') &&
      (behind == 0 || result[behind - 1].$1 != '\n');
}
