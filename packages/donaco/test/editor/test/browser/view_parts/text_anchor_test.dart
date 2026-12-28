import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/text_anchor.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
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

    test('is not concerned by changes above and further below', () {
      expect(
        follow('a\nb\nc\nd\ne', TextAnchor(3, 2), [
          edit(1, 1, 1, '\n'),
          edit(5, 1, 1, '\n'),
        ]),
        (4, 2, isConcerned: false),
      );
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

    test('is at one place however an edit is cut into changes', () {
      SingleEditOperation change(
        int line,
        int column,
        int to,
        int end,
        String text,
      ) => SingleEditOperation(range: Range(line, column, to, end), text: text);
      for (final (text, line, cuts) in [
        // The second line is empty then.
        (
          'a\nb\nc',
          2,
          [
            [change(2, 1, 2, 2, '')],
            [change(1, 2, 3, 1, '\n\n')],
            [change(1, 2, 1, 2, '\n'), change(2, 1, 3, 1, '')],
            [change(1, 2, 1, 2, '\n'), change(1, 2, 2, 2, '')],
          ],
        ),
        // The second line is replaced, before an empty one.
        for (final rest in ['', '\nd'])
          (
            'a\nb\n$rest',
            2,
            [
              [change(2, 1, 2, 2, 'x')],
              [change(2, 1, 3, 1, 'x\n')],
              [change(2, 1, 2, 1, 'x\n'), change(2, 1, 3, 1, '')],
              [change(1, 2, 1, 2, '\nx'), change(2, 1, 3, 1, '')],
              [
                change(2, 1, 2, 1, 'x\n'),
                change(2, 1, 2, 2, ''),
                change(2, 2, 3, 1, ''),
              ],
            ],
          ),
        // The end of the second line is deleted, and a new break comes there.
        (
          'a\nbc\nd',
          2,
          [
            [change(2, 2, 3, 1, '\n')],
            [change(2, 2, 2, 2, '\n'), change(2, 2, 3, 1, '')],
          ],
        ),
        (
          'a\n',
          1,
          [
            [change(1, 1, 2, 1, '\n')],
            [change(1, 1, 1, 1, '\n'), change(1, 1, 2, 1, '')],
          ],
        ),
      ]) {
        for (final cut in cuts) {
          expect(follow(text, TextAnchor(line, null), cut), (
            line,
            null,
            isConcerned: true,
          ), reason: '$text: $cut');
        }
      }
    });

    test('keeps its line when each line is replaced by a change', () {
      int followed(String text, List<(Range, String)> edits) =>
          follow(text, TextAnchor(2, null), [
            for (final (range, text) in edits)
              SingleEditOperation(range: range, text: text),
          ]).$1;
      expect(
        followed('a\nb\nc', const [
          (Range(1, 1, 2, 1), 'x\nx2\n'),
          (Range(2, 1, 3, 1), 'y\n'),
        ]),
        3,
      );
      expect(
        followed('a\nb\nc\nd', const [
          (Range(1, 1, 2, 1), ''),
          (Range(2, 1, 3, 1), 'B\n'),
          (Range(3, 1, 4, 1), 'C\n'),
        ]),
        1,
      );
    });

    test('is at the same place with other line endings', () {
      const line = SingleEditOperation(range: Range(2, 1, 3, 1), text: '');
      for (final (lineNumber, isConcerned) in const [(2, true), (4, false)]) {
        expect(
          follow('a\r\nb\r\n\r\nd', TextAnchor(lineNumber, null), [
            edit(1, 2, 2, '\r\nx'),
            line,
          ]),
          (lineNumber, null, isConcerned: isConcerned),
        );
      }
    });

    test('goes behind a new text when what is behind that is deleted', () {
      expect(
        follow('a\nb\nc', TextAnchor(1, null), [
          edit(1, 1, 2, 'x\ny'),
          const SingleEditOperation(range: Range(1, 2, 2, 2), text: ''),
        ]),
        (2, null, isConcerned: true),
      );
    });

    test('joins only new lines with a deleted line behind them', () {
      // Letters behind the first line are its own.
      expect(
        follow('a\nb\n\nd', TextAnchor(2, null), [
          edit(1, 2, 2, 'x'),
          const SingleEditOperation(range: Range(2, 1, 3, 1), text: ''),
        ]),
        (2, null, isConcerned: true),
      );
      // A line that stays is not a part of the change in front of it.
      expect(
        follow('a\nbc', TextAnchor(2, null), [
          edit(1, 2, 2, '\n'),
          edit(2, 1, 2, ''),
        ]),
        (3, null, isConcerned: true),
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
            final (:before, :after, :undone) = _follow(model, text, edits);
            final isInsertion = edits.every((edit) => edit.$1 == edit.$2);
            final one = _asOne(text, edits);
            final asOne = one == null
                ? after
                : _follow(model, text, [one]).after;
            for (final (i, (:isBehindLine, :offset)) in before.indexed) {
              count++;
              if (!_isBetweenTheSame(
                    text,
                    one == null ? edits : [one],
                    offset,
                    after[i].offset,
                    isBehindLine: isBehindLine,
                  ) ||
                  asOne[i] != after[i] ||
                  isInsertion && undone[i] != before[i]) {
                failures.add(
                  '${(text, edits)}, ${before[i]}: ${after[i]}, '
                  'as one change: ${asOne[i]}, undone: ${undone[i]}',
                );
              }
            }
          }
        });
      }
      expect(count, greaterThan(10000));
      expect(failures, isEmpty);
    });
  });
}

typedef _Edit = (int from, int to, String text);
typedef _Place = ({bool isBehindLine, int offset});

/// Where an anchor behind each line of [text] and one at each column are, after
/// [edits] and after their undo.
({List<_Place> before, List<_Place> after, List<_Place> undone}) _follow(
  TextModel model,
  String text,
  List<_Edit> edits,
) {
  model.setValue(text);
  final anchors = [
    for (var line = 1; line <= model.lineCount; line++) ...[
      TextAnchor(line, null),
      for (var column = 1; column <= model.getLineMaxColumn(line); column++)
        TextAnchor(line, column),
    ],
  ];
  List<_Place> places() => [
    for (final anchor in anchors)
      (
        isBehindLine: anchor.column == null,
        offset: model.getOffsetAt(anchor.validateIn(model)),
      ),
  ];
  final before = places();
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
  final after = places();
  model.undo();
  final undone = places();
  listener.dispose();
  return (before: before, after: after, undone: undone);
}

/// All that have up to three characters, each a letter of its own or a line break.
final _smallTexts = [
  for (var length = 0; length <= 3; length++)
    for (var breaks = 0; breaks < 1 << length; breaks++)
      [for (var i = 0; i < length; i++) breaks >> i & 1 == 1 ? '\n' : 'abc'[i]]
          .join(),
];

/// All edits with one or two changes in a text of [length] characters.
Iterable<List<_Edit>> _smallEdits(int length) sync* {
  Iterable<_Edit> changes(int first) sync* {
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
      yield [change, next];
    }
  }
}

/// The one change that is the same as [edits], if the second one deletes what is
/// right behind the first, or the line behind the end of which that puts new lines.
_Edit? _asOne(String text, List<_Edit> edits) => switch (edits) {
  [(final from, final middle, final first), (final start, final to, '')]
      when middle == start && (from == middle || first.isEmpty) =>
    (from, to, first),
  [(final from, final to, final first), (final start, final end, '')]
      when from == to &&
          start == to + 1 &&
          first.startsWith('\n') &&
          text[to] == '\n' &&
          text.substring(start, end).contains('\n') =>
    (start, end, '${first.substring(1)}\n'),
  _ => null,
};

/// Whether an anchor that was at [before] in [text] has passed nothing that is left
/// of it when it is at [after] behind [edits].
///
/// Each character carries its old offset here, and those that are new have none.
bool _isBetweenTheSame(
  String text,
  List<_Edit> edits,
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
  final end = behind < 0 ? result.length : behind;
  // An anchor right behind a text that is replaced goes behind the new one, and with
  // that into another line. A deletion can lie between the two, so each replacement
  // in front of it counts, also one that is further away.
  final isReplaced = edits.any(
    (edit) => edit.$1 < edit.$2 && edit.$2 <= before && edit.$3.isNotEmpty,
  );
  if (!isReplaced &&
      after == end &&
      after > 0 &&
      result[after - 1] == ('\n', -1) &&
      (behind < 0 ? text.length : result[behind].$2) > before) {
    // There is a new line in front of an empty one that is not its own.
    return false;
  }
  if (behind < 0 || after <= behind) {
    return true;
  }
  // The end of a line has what is put behind that line in front of it, and the end of
  // the first one all that is left there.
  return isBehindLine &&
      !result.sublist(behind, after).any((it) => it.$1 == '\n') &&
      (isReplaced || behind == 0 || result[behind - 1].$1 != '\n');
}
