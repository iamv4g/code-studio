import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/mirror_text_model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

import '../../test_text_model.dart';

final _anyEol = RegExp(r'\r\n|\r|\n');

PieceTreeTextBuffer _buffer(String text) =>
    (PieceTreeTextBufferBuilder()..acceptChunk(text)).finish().create(.lf);

ValidAnnotatedEditOperation _edit(
  Range range,
  String? text, {
  int? id,
  bool move = false,
  bool auto = false,
  bool tracked = false,
}) => ValidAnnotatedEditOperation(
  identifier: id == null ? null : SingleEditOperationIdentifier(id, 0),
  range: range,
  text: text,
  forceMoveMarkers: move,
  isAutoWhitespaceEdit: auto,
  isTracked: tracked,
);

ApplyEditsResult _apply(
  PieceTreeTextBuffer buffer,
  List<ValidAnnotatedEditOperation> edits, {
  bool trim = false,
  bool undo = true,
}) => buffer.applyEdits(
  edits,
  recordTrimAutoWhitespace: trim,
  computeUndoEdits: undo,
);

String _text(PieceTreeTextBuffer buffer) =>
    buffer.getLinesContent().join(buffer.eol);

void main() {
  group('PieceTreeTextBuffer.applyEdits, not in upstream:', () {
    test('makes edits in any order at once', () {
      final buffer = _buffer('abc\ndef');
      final result = _apply(buffer, [
        _edit(const Range(2, 1, 2, 2), 'X\nY', id: 0),
        _edit(const Range(1, 2, 1, 3), null, id: 1),
      ]);
      expect(_text(buffer), 'ac\nX\nYef');
      expect(
        [
          for (final change in result.changes)
            (change.rangeOffset, change.text),
        ],
        [(4, 'X\nY'), (1, '')],
        reason: 'from bottom to top',
      );
      expect(
        [for (final edit in result.reverseEdits!) edit.identifier?.major],
        [0, 1],
        reason: 'in the given order',
      );
      _apply(buffer, [
        for (final edit in result.reverseEdits!) _edit(edit.range, edit.text),
      ]);
      expect(_text(buffer), 'abc\ndef');
    });

    test('keeps the reverse edits in the order of the text if they touch', () {
      final result = _apply(_buffer('abcd'), [
        _edit(const Range(1, 3, 1, 4), 'y', id: 0),
        _edit(const Range(1, 2, 1, 3), 'x', id: 1),
      ]);
      expect(
        [for (final edit in result.reverseEdits!) edit.identifier?.major],
        [1, 0],
      );
    });

    test('gives the text as it is after an edit inside a line ending', () {
      final buffer = _buffer('a\r\nb\r\nc');
      _apply(buffer, [_edit(const Range(1, 3, 2, 1), 'x')]);
      // The buffer takes the line endings for normalized, as upstream.
      expect(buffer.getValueInRange(const Range(1, 1, 3, 1)), 'a\rxb\r\n');
    });

    test('makes insertions at one place in the given order', () {
      final buffer = _buffer('ab');
      const range = Range(1, 2, 1, 2);
      _apply(buffer, [_edit(range, '1'), _edit(range, '2'), _edit(range, '3')]);
      expect(_text(buffer), 'a123b');
    });

    test('takes no overlapping ranges, and then changes nothing', () {
      final buffer = _buffer('abc');
      expect(
        () => _apply(buffer, [
          _edit(const Range(1, 1, 1, 3), 'é'),
          _edit(const Range(1, 2, 1, 4), ''),
        ]),
        throwsArgumentError,
      );
      expect(_text(buffer), 'abc');
      expect(buffer.mightContainNonBasicAscii, isFalse);
    });

    test('gives inserted text the line ending of the buffer', () {
      final buffer = _buffer('a\r\nb');
      final result = _apply(buffer, [
        _edit(const Range(1, 2, 1, 2), '1\n2\r3\r\n4'),
      ]);
      expect(result.changes.single.text, '1\r\n2\r\n3\r\n4');
      expect(buffer.getLinesContent(), ['a1', '2', '3', '4', 'b']);
    });

    test('counts the line endings of the text that it stores', () {
      for (final eol in ['\n', '\r\n']) {
        for (final text in [
          '',
          'a',
          '\n',
          'a\rbc',
          'a\nbc\r',
          '\r\nab\r\nc',
          'a\r\n\rb\nc',
          '\r\r\nTiếng Việt',
        ]) {
          // At the border of a line ending, and in place of one
          for (final range in const [Range(1, 3, 1, 3), Range(1, 3, 2, 1)]) {
            final buffer = _buffer('ab${eol}cd')..setEol(eol);
            final result = _apply(buffer, [_edit(range, text)]);
            for (final change in result.changes) {
              expect(change.text, text.split(_anyEol).join(eol));
              expect(change.lines, countEol(change.text));
            }
            final undo = _apply(buffer, [
              for (final edit in result.reverseEdits!)
                _edit(edit.range, edit.text),
            ]);
            for (final change in undo.changes) {
              expect(change.lines, countEol(change.text));
            }
            expect(_text(buffer), 'ab${eol}cd');
          }
        }
      }
    });

    test('counts a text only if nobody has done it yet', () {
      const known = (
        eolCount: 7,
        firstLineLength: 8,
        lastLineLength: 9,
        eol: StringEol.lf,
      );
      for (final lines in [null, known]) {
        expect(
          ModelContentChange(
            range: const Range(1, 1, 1, 1),
            rangeOffset: 0,
            rangeLength: 0,
            text: 'a\nbc',
            lines: lines,
          ).lines,
          lines ?? countEol('a\nbc'),
        );
        expect(
          ValidatedEditOperation(
            sortIndex: 0,
            identifier: null,
            range: const Range(1, 1, 1, 1),
            rangeOffset: 0,
            rangeLength: 0,
            text: 'a\nbc',
            forceMoveMarkers: false,
            isAutoWhitespaceEdit: false,
            lines: lines,
          ).lines,
          lines ?? countEol('a\nbc'),
        );
      }
    });

    test('counts the line endings also after an edit inside one', () {
      final buffer = _buffer('a\r\nb\r\nc');
      final result = _apply(buffer, [_edit(const Range(1, 3, 2, 1), 'x\r')]);
      final undo = _apply(buffer, [
        for (final edit in result.reverseEdits!) _edit(edit.range, edit.text),
      ]);
      for (final change in [...result.changes, ...undo.changes]) {
        expect(change.text, contains('\r\n'));
        expect(change.lines, countEol(change.text));
      }
    });

    test('counts the line endings of the text of many edits', () {
      final buffer = _buffer('${'ab\n' * 1000}c');
      final change = _apply(buffer, [
        for (var line = 1; line <= 1000; line++)
          _edit(Range(line, 1, line, 2), 'x\ry'),
      ]).changes.single;
      expect(change.lines, countEol(change.text));
      expect(change.lines.eolCount, 1999);
    });

    test('gives only what was asked for', () {
      final result = _apply(_buffer('a'), [
        _edit(const Range(1, 1, 1, 1), 'b', move: true),
      ], undo: false);
      expect(result.reverseEdits, isNull);
      expect(result.trimAutoWhitespaceLineNumbers, isNull);
      expect(result.changes.single.forceMoveMarkers, isTrue);
    });

    test('gives a Range as the range of a change, not a Selection', () {
      final result = _apply(_buffer('ab'), [
        _edit(const Selection(1, 2, 1, 1), 'c'),
      ]);
      expect(result.changes.single.range, const Range(1, 1, 1, 2));
    });

    test('leaves out edits that change nothing', () {
      final result = _apply(_buffer('a'), [
        _edit(const Range(1, 1, 1, 1), ''),
        _edit(const Range(1, 2, 1, 2), null),
      ]);
      expect(result.changes, isEmpty);
      expect(result.reverseEdits, hasLength(2));
    });

    test('takes edits in any order', () {
      const edits = [
        SingleEditOperation(range: Range(1, 1, 1, 2), text: 'x'),
        SingleEditOperation(range: Range(1, 3, 1, 3), text: 'y'),
        SingleEditOperation(range: Range(2, 1, 2, 2), text: null),
      ];
      for (final order in const [
        [0, 1, 2],
        [0, 2, 1],
        [1, 0, 2],
        [1, 2, 0],
        [2, 0, 1],
        [2, 1, 0],
      ]) {
        final model = createTextModel('abc\ndef');
        addTearDown(model.dispose);
        model.applyEdits([for (final i in order) edits[i]]);
        expect(model.getValue(), 'xbyc\nef', reason: '$order');
      }

      // Of two at the same place, the first comes first in the text.
      SingleEditOperation insert(int line, String text) =>
          SingleEditOperation(range: Range(line, 1, line, 1), text: text);
      for (final edits in [
        [insert(1, 'a'), insert(1, 'b'), insert(2, 'x')],
        [insert(2, 'x'), insert(1, 'a'), insert(1, 'b')],
        [insert(1, 'a'), insert(2, 'x'), insert(1, 'b')],
      ]) {
        final model = createTextModel('one\ntwo');
        addTearDown(model.dispose);
        model.applyEdits(edits);
        expect(model.getValue(), 'abone\nxtwo');
      }
    });

    test('makes one edit of 1000 edits unless one is tracked', () {
      ApplyEditsResult result(int count, {bool tracked = false}) =>
          _apply(_buffer('a' * 1000), [
            for (var i = 0; i < count; i++)
              _edit(
                Range(1, i + 1, 1, i + 1),
                'b',
                move: i == 500,
                tracked: tracked && i == 0,
              ),
          ]);
      expect(result(999).changes, hasLength(999));
      expect(result(1000, tracked: true).changes, hasLength(1000));
      final single = result(1000);
      expect(single.changes.single.text, '${'ba' * 999}b');
      expect(single.changes.single.rangeLength, 999);
      expect(single.changes.single.forceMoveMarkers, isTrue);
      expect(single.reverseEdits!.single.text, 'a' * 999);
    });

    test('finds the lines with automatic whitespace, the last one first', () {
      final result = _apply(_buffer('a\nb'), [
        _edit(const Range(1, 2, 1, 2), '\n  \n\t', auto: true),
        _edit(const Range(2, 2, 2, 2), '\n ', auto: true),
      ], trim: true);
      expect(result.trimAutoWhitespaceLineNumbers, [5, 3, 2]);
    });

    test('leaves out lines with other text or without a change', () {
      List<int>? lines(String text, List<ValidAnnotatedEditOperation> edits) =>
          _apply(
            _buffer(text),
            edits,
            trim: true,
          ).trimAutoWhitespaceLineNumbers;
      const start = Range(1, 1, 1, 1);
      expect(lines('', [_edit(start, '  ', auto: true)]), [1]);
      expect(lines('', [_edit(start, '  ')]), isNull);
      expect(lines('a', [_edit(start, '  ', auto: true)]), isNull);
      expect(lines('', [_edit(start, 'x', auto: true)]), isEmpty);
      expect(lines(' ', [_edit(start, '', auto: true)]), isEmpty);
      expect(lines('', [_edit(start, '\n', auto: true)]), isEmpty);
      expect(
        lines(' ', [_edit(const Range(1, 1, 1, 2), '  ', auto: true)]),
        isNull,
      );
    });

    test('compares a line with what it had at the first of its edits', () {
      // Line 2 is a candidate of both edits: new, and with the old line 1.
      final result = _apply(_buffer('  '), [
        _edit(const Range(1, 2, 1, 2), '\n', auto: true),
        _edit(const Range(1, 3, 1, 3), ' ', auto: true),
      ], trim: true);
      expect(result.trimAutoWhitespaceLineNumbers, [2, 1]);
    });

    test('also does so for many lines', () {
      // List.sort keeps the order of equal elements only in a short list.
      const count = 50;
      final result = _apply(_buffer(List.filled(count, '  ').join('\n')), [
        for (var line = 1; line <= count; line++) ...[
          _edit(Range(line, 2, line, 2), '\n', auto: true),
          _edit(Range(line, 3, line, 3), ' ', auto: true),
        ],
      ], trim: true);
      expect(result.trimAutoWhitespaceLineNumbers, [
        for (var line = 2 * count; line > 0; line--) line,
      ]);
    });

    test('gives the offsets of a change in the old and the new text', () {
      final result = _apply(_buffer('abcdef'), [
        _edit(const Range(1, 2, 1, 3), 'xyz'),
        _edit(const Range(1, 5, 1, 6), ''),
      ]);
      expect(
        [for (final edit in result.reverseEdits!) edit.textChange],
        const [TextChange(1, 'b', 1, 'xyz'), TextChange(4, 'e', 6, '')],
      );
    });

    test('sees what the inserted text contains', () {
      final buffer = _buffer('a');
      void insert(String text) =>
          _apply(buffer, [_edit(const Range(1, 1, 1, 1), text)]);
      (bool, bool, bool) flags() => (
        buffer.mightContainNonBasicAscii,
        buffer.mightContainRtl,
        buffer.mightContainUnusualLineTerminators,
      );
      insert('b');
      expect(flags(), (false, false, false));
      insert('é');
      expect(flags(), (true, false, false));
      insert('\u05d0');
      expect(flags(), (true, true, false));
      insert('\u2028');
      expect(flags(), (true, true, true));
      insert('b');
      expect(flags(), (true, true, true));
      buffer.resetMightContainUnusualLineTerminators();
      expect(flags(), (true, true, false));
    });
  });

  group('PieceTreeTextBuffer, not in upstream:', () {
    test('equals a buffer with the same text, line ending and mark', () {
      final buffer = _buffer('a\nb');
      expect(buffer.equals(_buffer('a\nb')), isTrue);
      expect(buffer.equals(_buffer('a\nc')), isFalse);
      expect(buffer.equals(_buffer('a\r\nb')), isFalse);
      expect(buffer.equals(_buffer('\ufeffa\nb')), isFalse);
      expect(_buffer('a').equals(_buffer('a')..setEol('\r\n')), isFalse);
    });

    test('gives the length and the characters of a range', () {
      final buffer = _buffer('a😀\nb');
      const range = Range(1, 2, 2, 2);
      expect(
        [
          for (final eol in EndOfLinePreference.values)
            (
              buffer.getValueInRange(range, eol),
              buffer.getValueLengthInRange(range, eol),
              buffer.getCharacterCountInRange(range, eol),
            ),
        ],
        [('😀\nb', 4, 3), ('😀\nb', 4, 3), ('😀\r\nb', 5, 4)],
      );
      expect(buffer.getValueLengthInRange(const Range(1, 1, 1, 4)), 3);
      expect(buffer.getCharacterCountInRange(const Range(1, 1, 1, 4)), 2);
      expect(_buffer('ab\nc').getCharacterCountInRange(range), 3);
    });

    test('gives the byte order mark only if asked', () {
      final buffer = _buffer('\ufeffa');
      expect(buffer.createSnapshot(preserveBom: true).read(), '\ufeffa');
      expect(buffer.createSnapshot(preserveBom: false).read(), 'a');
    });

    test('gives the columns of a line', () {
      final buffer = _buffer(' ab \n  \n');
      expect(
        [
          for (var line = 1; line <= 3; line++)
            (
              buffer.getLineMinColumn(line),
              buffer.getLineMaxColumn(line),
              buffer.getLineFirstNonWhitespaceColumn(line),
              buffer.getLineLastNonWhitespaceColumn(line),
            ),
        ],
        [(1, 5, 2, 4), (1, 3, 0, 0), (1, 1, 0, 0)],
      );
    });

    test('passes other questions on to the tree', () {
      final buffer = _buffer('ab\ncd');
      expect(buffer.getNearestChunk(1), 'b\ncd');
      expect(buffer.getLineCharCode(2, 1), 'd'.codeUnitAt(0));
      expect(buffer.getCharCode(3), 'c'.codeUnitAt(0));
      expect(buffer.getRangeAt(1, 3), const Range(1, 2, 2, 2));
      expect(
        buffer
            .findMatchesLineByLine(
              const Range(1, 1, 2, 3),
              SearchData(RegExp('c'), null, 'c'),
              captureMatches: true,
              limitResultCount: 10,
            )
            .single
            .matches,
        ['c'],
      );
    });
  });
}
