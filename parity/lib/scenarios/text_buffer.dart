import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';

import '../scenario.dart';

/// Covers `pieceTreeTextBuffer.ts`, the text buffer with several edits at once.
class TextBufferScenario extends Scenario {
  const TextBufferScenario();

  static const _parts = [
    ...['a', 'b c', ' ', '  ', '\t', '\n', '\n', '\r\n', '\r', '\n  ', '\n\t'],
    ...['é', '😀', '\ud83d', '\u05d0', '\u2028'],
  ];

  @override
  String get name => 'textBuffer';

  static String _text(Rng rng, int max) => [
    for (var i = rng.below(max + 1); i > 0; i--)
      // Most texts are basic ASCII, for the flags of the buffer.
      _parts[rng.below(rng.below(8) == 0 ? _parts.length : 11)],
  ].join();

  @override
  Object? generate(Rng rng) => {
    'bom': rng.below(8) == 0,
    'text': _text(rng, 10),
    'rounds': [
      for (var i = 1 + rng.below(4); i > 0; i--)
        {
          'eol': rng.below(12) == 0 ? rng.below(2) : null,
          'undo': rng.below(4) > 0,
          'trim': rng.below(3) > 0,
          // As many edits as become a single one
          'repeat': rng.below(400) == 0 ? 300 : 1,
          'overlap': rng.below(20) == 0,
          // Columns between the \r and the \n of a line ending
          'inside': rng.below(20) == 0,
          'edits': [
            for (var j = rng.below(6); j > 0; j--)
              {
                'place': [for (var k = 0; k < 4; k++) rng.below(1000000)],
                'empty': rng.below(2) == 0,
                'order': rng.below(1000000),
                'text': rng.below(5) == 0 ? null : _text(rng, 3),
                'move': rng.below(4) == 0,
                'auto': rng.below(2) == 0,
                'tracked': rng.below(20) == 0,
              },
          ],
        },
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    PieceTreeTextBuffer create() {
      final builder = PieceTreeTextBufferBuilder()
        ..acceptChunk(
          '${input['bom']! as bool ? '\ufeff' : ''}${input['text']! as String}',
        );
      return builder.finish().create(.lf);
    }

    final original = create();
    final buffer = create();
    return [
      _describe(buffer),
      for (final round in input['rounds']! as List<Object?>)
        ..._run(buffer, original, round! as Map<String, Object?>),
    ];
  }

  static List<Object?> _run(
    PieceTreeTextBuffer buffer,
    PieceTreeTextBuffer original,
    Map<String, Object?> round,
  ) {
    if (round['eol'] case final int eol) {
      buffer.setEol(eol == 0 ? '\n' : '\r\n');
    }
    final edits = _edits(buffer, round);
    return [
      _applied(() {
        final result = buffer.applyEdits(
          edits,
          recordTrimAutoWhitespace: round['trim']! as bool,
          computeUndoEdits: round['undo']! as bool,
        );
        return [
          result.reverseEdits
              ?.map(
                (edit) => [
                  edit.identifier?.major,
                  edit.identifier?.minor,
                  '${edit.range}',
                  edit.text,
                  edit.textChange.oldPosition,
                  edit.textChange.oldText,
                  edit.textChange.newPosition,
                  edit.textChange.newText,
                ],
              )
              .toList(),
          [
            for (final change in result.changes)
              [
                '${change.range}',
                change.rangeOffset,
                change.rangeLength,
                change.text,
                change.forceMoveMarkers,
              ],
          ],
          result.trimAutoWhitespaceLineNumbers,
        ];
      }),
      _describe(buffer),
      buffer.equals(original),
      for (final ValidAnnotatedEditOperation(:range) in edits.take(5))
        if (range.endLineNumber <= buffer.lineCount &&
            range.startColumn <=
                buffer.getLineMaxColumn(range.startLineNumber) &&
            range.endColumn <= buffer.getLineMaxColumn(range.endLineNumber))
          for (final eol in EndOfLinePreference.values)
            [
              buffer.getValueInRange(range, eol),
              buffer.getValueLengthInRange(range, eol),
              buffer.getCharacterCountInRange(range, eol),
            ],
    ];
  }

  /// Both sides throw if two ranges overlap.
  static Object _applied(Object Function() body) {
    try {
      return body();
    } on ArgumentError catch (error) {
      return '${error.message}';
    }
  }

  static List<ValidAnnotatedEditOperation> _edits(
    PieceTreeTextBuffer buffer,
    Map<String, Object?> round,
  ) {
    final inputs = [
      for (var i = round['repeat']! as int; i > 0; i--)
        ...(round['edits']! as List<Object?>).cast<Map<String, Object?>>(),
    ];
    final isInside = round['inside']! as bool && buffer.eol == '\r\n';
    final positions = <Position>[];
    for (final input in inputs) {
      final [a, b, c, d] = (input['place']! as List<Object?>).cast<int>();
      for (final (line, column) in [(a, b), (c, d)]) {
        final lineNumber = 1 + line % buffer.lineCount;
        final columns =
            buffer.getLineMaxColumn(lineNumber) +
            (isInside && lineNumber < buffer.lineCount ? 1 : 0);
        // After an edit inside a line ending a line can have no column.
        positions.add(Position(lineNumber, 1 + column % max(columns, 1)));
      }
    }
    if (!(round['overlap']! as bool)) {
      positions.sort((a, b) => a.compareTo(b));
    }
    final edits = [
      for (final (i, input) in inputs.indexed)
        (
          order: input['order']! as int,
          edit: ValidAnnotatedEditOperation(
            identifier: i.isEven ? SingleEditOperationIdentifier(i, 1) : null,
            range: Range.fromPositions(
              positions[2 * i],
              input['empty']! as bool ? null : positions[2 * i + 1],
            ),
            text: input['text'] as String?,
            forceMoveMarkers: input['move']! as bool,
            isAutoWhitespaceEdit: input['auto']! as bool,
            isTracked: input['tracked']! as bool,
          ),
        ),
    ];
    return [
      // Not a sort, which is not stable in Dart.
      for (var part = 0; part < 7; part++)
        for (final (:order, :edit) in edits)
          if (order % 7 == part) edit,
    ];
  }

  static List<Object?> _describe(PieceTreeTextBuffer buffer) => [
    buffer.bom,
    buffer.eol,
    buffer.length,
    buffer.lineCount,
    buffer.mightContainRtl,
    buffer.mightContainUnusualLineTerminators,
    buffer.mightContainNonBasicAscii,
    buffer.createSnapshot(preserveBom: true).read(),
    buffer.getLinesContent().join('|'),
    [
      for (var line = 1; line <= buffer.lineCount && line < 20; line++)
        [
          buffer.getLineMinColumn(line),
          buffer.getLineMaxColumn(line),
          buffer.getLineFirstNonWhitespaceColumn(line),
          buffer.getLineLastNonWhitespaceColumn(line),
        ].join(' '),
    ],
    '${buffer.getRangeAt(buffer.length ~/ 3, buffer.length ~/ 2)}',
  ];
}
