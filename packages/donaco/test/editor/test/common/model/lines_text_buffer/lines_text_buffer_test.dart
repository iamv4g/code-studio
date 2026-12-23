// Upstream: src/vs/editor/test/common/model/linesTextBuffer/linesTextBuffer.test.ts

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

ValidatedEditOperation _editOp(
  Range range,
  int rangeOffset,
  int rangeLength,
  List<String>? text,
) => ValidatedEditOperation(
  sortIndex: 0,
  identifier: null,
  range: range,
  rangeOffset: rangeOffset,
  rangeLength: rangeLength,
  text: text?.join('\n') ?? '',
  forceMoveMarkers: false,
  isAutoWhitespaceEdit: false,
);

void _expectInverseEdits(
  List<ValidatedEditOperation> operations,
  List<Range> expected,
) => expect(PieceTreeTextBuffer.getInverseEditRanges(operations), expected);

void _expectSingleEditOperation(
  List<String> original,
  List<ValidatedEditOperation> edits,
  ValidatedEditOperation expected,
) {
  final builder = PieceTreeTextBufferBuilder()
    ..acceptChunk(original.join('\n'));
  final actual = builder.finish().create(.lf).toSingleEditOperation(edits);
  List<Object?> fields(ValidatedEditOperation operation) => [
    operation.sortIndex,
    operation.identifier,
    operation.range,
    operation.rangeOffset,
    operation.rangeLength,
    operation.text,
    operation.eolCount,
    operation.firstLineLength,
    operation.lastLineLength,
    operation.forceMoveMarkers,
    operation.isAutoWhitespaceEdit,
  ];
  expect(fields(actual), fields(expected));
}

void main() {
  group('PieceTreeTextBuffer._getInverseEdits', () {
    test('single insert', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello']),
        ],
        [const Range(1, 1, 1, 6)],
      );
    });

    test('Bug 19872: Undo is funky', () {
      _expectInverseEdits(
        [
          _editOp(const Range(2, 1, 2, 2), 0, 0, ['']),
          _editOp(const Range(3, 1, 4, 2), 0, 0, ['']),
        ],
        [const Range(2, 1, 2, 1), const Range(3, 1, 3, 1)],
      );
    });

    test('two single unrelated inserts', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello']),
          _editOp(const Range(2, 1, 2, 1), 0, 0, ['world']),
        ],
        [const Range(1, 1, 1, 6), const Range(2, 1, 2, 6)],
      );
    });

    test('two single inserts 1', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello']),
          _editOp(const Range(1, 2, 1, 2), 0, 0, ['world']),
        ],
        [const Range(1, 1, 1, 6), const Range(1, 7, 1, 12)],
      );
    });

    test('two single inserts 2', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello']),
          _editOp(const Range(1, 4, 1, 4), 0, 0, ['world']),
        ],
        [const Range(1, 1, 1, 6), const Range(1, 9, 1, 14)],
      );
    });

    test('multiline insert', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello', 'world']),
        ],
        [const Range(1, 1, 2, 6)],
      );
    });

    test('two unrelated multiline inserts', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello', 'world']),
          _editOp(const Range(2, 1, 2, 1), 0, 0, ['how', 'are', 'you?']),
        ],
        [const Range(1, 1, 2, 6), const Range(3, 1, 5, 5)],
      );
    });

    test('two multiline inserts 1', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['hello', 'world']),
          _editOp(const Range(1, 2, 1, 2), 0, 0, ['how', 'are', 'you?']),
        ],
        [const Range(1, 1, 2, 6), const Range(2, 7, 4, 5)],
      );
    });

    test('single delete', () {
      _expectInverseEdits(
        [_editOp(const Range(1, 1, 1, 6), 0, 0, null)],
        [const Range(1, 1, 1, 1)],
      );
    });

    test('two single unrelated deletes', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 6), 0, 0, null),
          _editOp(const Range(2, 1, 2, 6), 0, 0, null),
        ],
        [const Range(1, 1, 1, 1), const Range(2, 1, 2, 1)],
      );
    });

    test('two single deletes 1', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 6), 0, 0, null),
          _editOp(const Range(1, 7, 1, 12), 0, 0, null),
        ],
        [const Range(1, 1, 1, 1), const Range(1, 2, 1, 2)],
      );
    });

    test('two single deletes 2', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 6), 0, 0, null),
          _editOp(const Range(1, 9, 1, 14), 0, 0, null),
        ],
        [const Range(1, 1, 1, 1), const Range(1, 4, 1, 4)],
      );
    });

    test('multiline delete', () {
      _expectInverseEdits(
        [_editOp(const Range(1, 1, 2, 6), 0, 0, null)],
        [const Range(1, 1, 1, 1)],
      );
    });

    test('two unrelated multiline deletes', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 2, 6), 0, 0, null),
          _editOp(const Range(3, 1, 5, 5), 0, 0, null),
        ],
        [const Range(1, 1, 1, 1), const Range(2, 1, 2, 1)],
      );
    });

    test('two multiline deletes 1', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 2, 6), 0, 0, null),
          _editOp(const Range(2, 7, 4, 5), 0, 0, null),
        ],
        [const Range(1, 1, 1, 1), const Range(1, 2, 1, 2)],
      );
    });

    test('single replace', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 6), 0, 0, ['Hello world']),
        ],
        [const Range(1, 1, 1, 12)],
      );
    });

    test('two replaces', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 1, 1, 6), 0, 0, ['Hello world']),
          _editOp(const Range(1, 7, 1, 8), 0, 0, ['How are you?']),
        ],
        [const Range(1, 1, 1, 12), const Range(1, 13, 1, 25)],
      );
    });

    test('many edits', () {
      _expectInverseEdits(
        [
          _editOp(const Range(1, 2, 1, 2), 0, 0, ['', '  ']),
          _editOp(const Range(1, 5, 1, 6), 0, 0, ['']),
          _editOp(const Range(1, 9, 1, 9), 0, 0, ['', '']),
        ],
        [
          const Range(1, 2, 2, 3),
          const Range(2, 6, 2, 6),
          const Range(2, 9, 3, 1),
        ],
      );
    });
  });

  group('PieceTreeTextBuffer._toSingleEditOperation', () {
    test('one edit op is unchanged', () {
      _expectSingleEditOperation(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '1'],
        [
          _editOp(const Range(1, 3, 1, 3), 2, 0, [' new line', 'No longer']),
        ],
        _editOp(const Range(1, 3, 1, 3), 2, 0, [' new line', 'No longer']),
      );
    });

    test('two edits on one line', () {
      _expectSingleEditOperation(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '1'],
        [
          _editOp(const Range(1, 1, 1, 3), 0, 2, ['Your']),
          _editOp(const Range(1, 4, 1, 4), 3, 0, ['Interesting ']),
          _editOp(const Range(2, 3, 2, 6), 16, 3, null),
        ],
        _editOp(const Range(1, 1, 2, 6), 0, 19, [
          'Your Interesting First Line',
          '\t\t',
        ]),
      );
    });

    test('insert multiple newlines', () {
      _expectSingleEditOperation(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '1'],
        [
          _editOp(const Range(1, 3, 1, 3), 2, 0, ['', '', '', '', '']),
          _editOp(const Range(3, 15, 3, 15), 45, 0, ['a', 'b']),
        ],
        _editOp(const Range(1, 3, 3, 15), 2, 43, [
          '',
          '',
          '',
          '',
          ' First Line',
          '\t\tMy Second Line',
          '    Third Linea',
          'b',
        ]),
      );
    });

    test('delete empty text', () {
      _expectSingleEditOperation(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '1'],
        [
          _editOp(const Range(1, 1, 1, 1), 0, 0, ['']),
        ],
        _editOp(const Range(1, 1, 1, 1), 0, 0, ['']),
      );
    });

    test('two unrelated edits', () {
      _expectSingleEditOperation(
        ['My First Line', '\t\tMy Second Line', '    Third Line', '', '123'],
        [
          _editOp(const Range(2, 1, 2, 3), 14, 2, ['\t']),
          _editOp(const Range(3, 1, 3, 5), 31, 4, ['']),
        ],
        _editOp(const Range(2, 1, 3, 5), 14, 21, ['\tMy Second Line', '']),
      );
    });

    test('many edits', () {
      _expectSingleEditOperation(
        ['{"x" : 1}'],
        [
          _editOp(const Range(1, 2, 1, 2), 1, 0, ['\n  ']),
          _editOp(const Range(1, 5, 1, 6), 4, 1, ['']),
          _editOp(const Range(1, 9, 1, 9), 8, 0, ['\n']),
        ],
        _editOp(const Range(1, 2, 1, 9), 1, 7, ['', '  "x": 1', '']),
      );
    });

    test('many edits reversed', () {
      _expectSingleEditOperation(
        ['{', '  "x": 1', '}'],
        [
          _editOp(const Range(1, 2, 2, 3), 1, 3, ['']),
          _editOp(const Range(2, 6, 2, 6), 7, 0, [' ']),
          _editOp(const Range(2, 9, 3, 1), 10, 1, ['']),
        ],
        _editOp(const Range(1, 2, 3, 1), 1, 10, ['"x" : 1']),
      );
    });

    test('replacing newlines 1', () {
      _expectSingleEditOperation(
        ['{', '"a": true,', '', '"b": true', '}'],
        [
          _editOp(const Range(1, 2, 2, 1), 1, 1, ['', '\t']),
          _editOp(const Range(2, 11, 4, 1), 12, 2, ['', '\t']),
        ],
        _editOp(const Range(1, 2, 4, 1), 1, 13, ['', '\t"a": true,', '\t']),
      );
    });

    test('replacing newlines 2', () {
      _expectSingleEditOperation(
        [
          'some text',
          'some more text',
          'now comes an empty line',
          '',
          'after empty line',
          'and the last line',
        ],
        [
          _editOp(const Range(1, 5, 3, 1), 4, 21, [
            ' text',
            'some more text',
            'some more text',
          ]),
          _editOp(const Range(3, 2, 4, 1), 26, 23, [
            'o more lines',
            'asd',
            'asd',
            'asd',
          ]),
          _editOp(const Range(5, 1, 5, 6), 50, 5, ['zzzzzzzz']),
          _editOp(const Range(5, 11, 6, 16), 60, 22, ['1', '2', '3', '4']),
        ],
        _editOp(const Range(1, 5, 6, 16), 4, 78, [
          ' text',
          'some more text',
          'some more textno more lines',
          'asd',
          'asd',
          'asd',
          'zzzzzzzz empt1',
          '2',
          '3',
          '4',
        ]),
      );
    });

    test('advanced', () {
      _expectSingleEditOperation(
        [
          ' {       "d": [',
          '             null',
          '        ] /*comment*/',
          '        ,"e": /*comment*/ [null] }',
        ],
        [
          _editOp(const Range(1, 1, 1, 2), 0, 1, ['']),
          _editOp(const Range(1, 3, 1, 10), 2, 7, ['', '  ']),
          _editOp(const Range(1, 16, 2, 14), 15, 14, ['', '    ']),
          _editOp(const Range(2, 18, 3, 9), 33, 9, ['', '  ']),
          _editOp(const Range(3, 22, 4, 9), 55, 9, ['']),
          _editOp(const Range(4, 10, 4, 10), 65, 0, ['', '  ']),
          _editOp(const Range(4, 28, 4, 28), 83, 0, ['', '    ']),
          _editOp(const Range(4, 32, 4, 32), 87, 0, ['', '  ']),
          _editOp(const Range(4, 33, 4, 34), 88, 1, ['', '']),
        ],
        _editOp(const Range(1, 1, 4, 34), 0, 89, [
          '{',
          '  "d": [',
          '    null',
          '  ] /*comment*/,',
          '  "e": /*comment*/ [',
          '    null',
          '  ]',
          '',
        ]),
      );
    });

    test('advanced simplified', () {
      _expectSingleEditOperation(
        ['   abc', ' ,def'],
        [
          _editOp(const Range(1, 1, 1, 4), 0, 3, ['']),
          _editOp(const Range(1, 7, 2, 2), 6, 2, ['']),
          _editOp(const Range(2, 3, 2, 3), 9, 0, ['', '']),
        ],
        _editOp(const Range(1, 1, 2, 3), 0, 9, ['abc,', '']),
      );
    });
  });
}
