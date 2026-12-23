import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_editing.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';

/// Tokens with the offset where each starts and its color.
typedef _Tokens = List<(int, int)>;

/// A line with its tokens.
typedef _Line = (String, _Tokens);

typedef _Edit = (Range, String);

Uint32List _toTokens(_Tokens tokens, int lineLength) {
  final result = Uint32List.fromList([
    for (final (start, color) in tokens) ...[start, color << kForegroundOffset],
  ]);
  LineTokens.convertToEndOffset(result, lineLength);
  return result;
}

/// The end offset and the color of each token. As in a text model, a line
/// without tokens has one with the default color.
List<(int, int)> _render(Uint32List? tokens, String line) {
  return _renderLine(
    tokens == null || tokens.isEmpty
        ? LineTokens.empty(line, TestLanguageIdCodec())
        : LineTokens(tokens, line, TestLanguageIdCodec()),
  );
}

List<(int, int)> _renderLine(LineTokens tokens) => [
  for (var i = 0; i < tokens.count; i++)
    (tokens.getEndOffset(i), tokens.getForeground(i).value),
];

ContiguousMultilineTokens _create(List<_Line> lines, {int start = 1}) =>
    ContiguousMultilineTokens(start, [
      for (final (text, tokens) in lines) _toTokens(tokens, text.length),
    ]);

void _testApplyEdits(
  List<_Line> initial,
  List<_Edit> edits,
  List<_Line> expected,
) {
  final tokens = _create(initial);
  final store = ContiguousTokensStore(TestLanguageIdCodec());
  for (final (i, (text, tokens)) in initial.indexed) {
    store.setTokens('null', i, text.length, _toTokens(tokens, text.length));
  }

  // The last edit first, as the text model does
  for (final (range, text) in edits.reversed) {
    tokens.applyEdit(range, text);
    final (:eolCount, :firstLineLength, lastLineLength: _, eol: _) = countEol(
      text,
    );
    store.acceptEdit(
      range,
      eolCount: eolCount,
      firstLineLength: firstLineLength,
    );
  }

  final edit = TextEdit([
    for (final (range, text) in edits) TextReplacement(range, text),
  ]);
  final lines = edit
      .applyToString(initial.map((line) => line.$1).join('\n'))
      .split('\n');
  expect(lines, [for (final (text, _) in expected) text]);
  expect(tokens.startLineNumber, 1);
  expect(tokens.endLineNumber, expected.length);
  final rendered = [
    for (final (text, tokens) in expected)
      _render(_toTokens(tokens, text.length), text),
  ];
  expect([
    for (final (i, line) in lines.indexed)
      _render(tokens.getLineTokens(i + 1), line),
  ], rendered);
  expect([
    for (final (i, line) in lines.indexed)
      _renderLine(store.getTokens('null', i, line)),
  ], rendered);
}

void main() {
  // The cases of upstream's src/vs/editor/test/common/model/model.line.test.ts.
  // Upstream makes the edits in a text model, whose ContiguousTokensStore has
  // the same code for them.
  group('ModelLinesTokens', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    const applyEditsCases = <(String, List<_Line>, List<_Edit>, List<_Line>)>[
      (
        'single delete 1',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 1, 1, 2), '')],
        [
          ('ello world', [(0, 1), (4, 2), (5, 3)]),
        ],
      ),
      (
        'single delete 2',
        [
          ('helloworld', [(0, 1), (5, 2)]),
        ],
        [(Range(1, 3, 1, 8), '')],
        [
          ('herld', [(0, 1), (2, 2)]),
        ],
      ),
      (
        'single delete 3',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 1, 1, 6), '')],
        [
          (' world', [(0, 2), (1, 3)]),
        ],
      ),
      (
        'single delete 4',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 2, 1, 7), '')],
        [
          ('hworld', [(0, 1), (1, 3)]),
        ],
      ),
      (
        'single delete 5',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 1, 1, 12), '')],
        [
          ('', [(0, 1)]),
        ],
      ),
      (
        'multi delete 6',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
          ('hello world', [(0, 7), (5, 8), (6, 9)]),
        ],
        [(Range(1, 6, 3, 6), '')],
        [
          ('hello world', [(0, 1), (5, 8), (6, 9)]),
        ],
      ),
      (
        'multi delete 7',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
          ('hello world', [(0, 7), (5, 8), (6, 9)]),
        ],
        [(Range(1, 12, 3, 12), '')],
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
      ),
      (
        'multi delete 8',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
          ('hello world', [(0, 7), (5, 8), (6, 9)]),
        ],
        [(Range(1, 1, 3, 1), '')],
        [
          ('hello world', [(0, 7), (5, 8), (6, 9)]),
        ],
      ),
      (
        'multi delete 9',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
          ('hello world', [(0, 7), (5, 8), (6, 9)]),
        ],
        [(Range(1, 12, 3, 1), '')],
        [
          (
            'hello worldhello world',
            [(0, 1), (5, 2), (6, 3), (11, 7), (16, 8), (17, 9)],
          ),
        ],
      ),
      (
        'single insert 1',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 1, 1, 1), 'xx')],
        [
          ('xxhello world', [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 2',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 2, 1, 2), 'xx')],
        [
          ('hxxello world', [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 3',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 6, 1, 6), 'xx')],
        [
          ('helloxx world', [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 4',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 7, 1, 7), 'xx')],
        [
          ('hello xxworld', [(0, 1), (5, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 5',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 12, 1, 12), 'xx')],
        [
          ('hello worldxx', [(0, 1), (5, 2), (6, 3)]),
        ],
      ),
      (
        'multi insert 6',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 1, 1, 1), '\n')],
        [
          ('', [(0, 1)]),
          ('hello world', [(0, 1)]),
        ],
      ),
      (
        'multi insert 7',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 12, 1, 12), '\n')],
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('', [(0, 1)]),
        ],
      ),
      (
        'multi insert 8',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
        ],
        [(Range(1, 7, 1, 7), '\n')],
        [
          ('hello ', [(0, 1), (5, 2)]),
          ('world', [(0, 1)]),
        ],
      ),
      (
        'multi insert 9',
        [
          ('hello world', [(0, 1), (5, 2), (6, 3)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
        ],
        [(Range(1, 7, 1, 7), 'xx\nyy')],
        [
          ('hello xx', [(0, 1), (5, 2)]),
          ('yyworld', [(0, 1)]),
          ('hello world', [(0, 4), (5, 5), (6, 6)]),
        ],
      ),
    ];
    for (final (name, initial, edits, expected) in applyEditsCases) {
      test(name, () => _testApplyEdits(initial, edits, expected));
    }

    test('insertion on empty line', () {
      final tokens = _create([
        ('some text', [(0, 1)]),
      ])..applyEdit(const Range(1, 1, 1, 10), '');
      expect(tokens.getLineTokens(1), isEmpty);

      tokens.applyEdit(const Range(1, 1, 1, 1), 'a');
      expect(_render(tokens.getLineTokens(1), 'a'), [(1, 1)]);

      // Upstream sets an empty list between the two edits.
      final empty = ContiguousMultilineTokens(1, [Uint32List(0)])
        ..applyEdit(const Range(1, 1, 1, 1), 'a');
      expect(_render(empty.getLineTokens(1), 'a'), [(1, 1)]);
    });

    const lineEditCases =
        <(String, String, _Tokens, List<_Edit>, String, _Tokens)>[
          (
            'updates tokens on insertion 1',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 1), 'a')],
            'aabcd efgh',
            [(0, 1), (5, 2), (6, 3)],
          ),
          (
            'updates tokens on insertion 2',
            'aabcd efgh',
            [(0, 1), (5, 2), (6, 3)],
            [(Range(1, 2, 1, 2), 'x')],
            'axabcd efgh',
            [(0, 1), (6, 2), (7, 3)],
          ),
          (
            'updates tokens on insertion 3',
            'axabcd efgh',
            [(0, 1), (6, 2), (7, 3)],
            [(Range(1, 3, 1, 3), 'stu')],
            'axstuabcd efgh',
            [(0, 1), (9, 2), (10, 3)],
          ),
          (
            'updates tokens on insertion 4',
            'axstuabcd efgh',
            [(0, 1), (9, 2), (10, 3)],
            [(Range(1, 10, 1, 10), '\t')],
            'axstuabcd\t efgh',
            [(0, 1), (10, 2), (11, 3)],
          ),
          (
            'updates tokens on insertion 5',
            'axstuabcd\t efgh',
            [(0, 1), (10, 2), (11, 3)],
            [(Range(1, 12, 1, 12), 'dd')],
            'axstuabcd\t ddefgh',
            [(0, 1), (10, 2), (13, 3)],
          ),
          (
            'updates tokens on insertion 6',
            'axstuabcd\t ddefgh',
            [(0, 1), (10, 2), (13, 3)],
            [(Range(1, 18, 1, 18), 'xyz')],
            'axstuabcd\t ddefghxyz',
            [(0, 1), (10, 2), (13, 3)],
          ),
          (
            'updates tokens on insertion 7',
            'axstuabcd\t ddefghxyz',
            [(0, 1), (10, 2), (13, 3)],
            [(Range(1, 1, 1, 1), 'x')],
            'xaxstuabcd\t ddefghxyz',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 8',
            'xaxstuabcd\t ddefghxyz',
            [(0, 1), (11, 2), (14, 3)],
            [(Range(1, 22, 1, 22), 'x')],
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 9',
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
            [(Range(1, 2, 1, 2), '')],
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 10',
            '',
            [],
            [(Range(1, 1, 1, 1), 'a')],
            'a',
            [(0, 1)],
          ),
          (
            'delete second token 2',
            'abcdefghij',
            [(0, 1), (3, 2), (6, 3)],
            [(Range(1, 4, 1, 7), '')],
            'abcghij',
            [(0, 1), (3, 3)],
          ),
          (
            'insert right before second token',
            'abcdefghij',
            [(0, 1), (3, 2), (6, 3)],
            [(Range(1, 4, 1, 4), 'hello')],
            'abchellodefghij',
            [(0, 1), (8, 2), (11, 3)],
          ),
          (
            'delete first char',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 2), '')],
            'bcd efgh',
            [(0, 1), (3, 2), (4, 3)],
          ),
          (
            'delete 2nd and 3rd chars',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 2, 1, 4), '')],
            'ad efgh',
            [(0, 1), (2, 2), (3, 3)],
          ),
          (
            'delete first token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 5), '')],
            ' efgh',
            [(0, 2), (1, 3)],
          ),
          (
            'delete second token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 5, 1, 6), '')],
            'abcdefgh',
            [(0, 1), (4, 3)],
          ),
          (
            'delete second token + a bit of the third one',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 5, 1, 7), '')],
            'abcdfgh',
            [(0, 1), (4, 3)],
          ),
          (
            'delete second and third token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 5, 1, 10), '')],
            'abcd',
            [(0, 1)],
          ),
          (
            'delete everything',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 10), '')],
            '',
            [(0, 1)],
          ),
          (
            'noop',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 1), '')],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
          (
            'equivalent to deleting first two chars',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 1, 1, 3), '')],
            'cd efgh',
            [(0, 1), (2, 2), (3, 3)],
          ),
          (
            'equivalent to deleting from 5 to the end',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(Range(1, 5, 1, 10), '')],
            'abcd',
            [(0, 1)],
          ),
          (
            'updates tokens on replace 1',
            'Hello world, ciao',
            [(0, 1), (5, 0), (6, 2), (11, 0), (13, 0)],
            [(Range(1, 1, 1, 6), 'Hi')],
            'Hi world, ciao',
            [(0, 0), (3, 2), (8, 0), (10, 0)],
          ),
          (
            'updates tokens on replace 2',
            'Hello world, ciao',
            [(0, 1), (5, 0), (6, 2), (11, 0), (13, 0)],
            [(Range(1, 1, 1, 6), 'Hi'), (Range(1, 8, 1, 12), 'my friends')],
            'Hi wmy friends, ciao',
            [(0, 0), (3, 2), (14, 0), (16, 0)],
          ),
        ];
    for (final (name, text, tokens, edits, expectedText, expectedTokens)
        in lineEditCases) {
      test(
        name,
        () => _testApplyEdits(
          [(text, tokens)],
          edits,
          [(expectedText, expectedTokens)],
        ),
      );
    }

    const lineSplitCases = <(String, int, String, String, _Tokens)>[
      ('split at the beginning', 1, '', 'abcd efgh', [(0, 1)]),
      ('split at the end', 10, 'abcd efgh', '', [(0, 1), (4, 2), (5, 3)]),
      ('split inthe middle 1', 5, 'abcd', ' efgh', [(0, 1)]),
      ('split inthe middle 2', 6, 'abcd ', 'efgh', [(0, 1), (4, 2)]),
    ];
    for (final (name, column, text1, text2, tokens) in lineSplitCases) {
      test(
        name,
        () => _testApplyEdits(
          [
            ('abcd efgh', [(0, 1), (4, 2), (5, 3)]),
          ],
          [(Range(1, column, 1, column), '\n')],
          [
            (text1, tokens),
            (text2, [(0, 1)]),
          ],
        ),
      );
    }

    const lineAppendCases =
        <(String, String, _Tokens, String, _Tokens, String, _Tokens)>[
          (
            'append empty 1',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            '',
            [],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
          (
            'append empty 2',
            '',
            [],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
          (
            'append 1',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            'abcd efgh',
            [(0, 4), (4, 5), (5, 6)],
            'abcd efghabcd efgh',
            [(0, 1), (4, 2), (5, 3), (9, 4), (13, 5), (14, 6)],
          ),
          (
            'append 2',
            'abcd ',
            [(0, 1), (4, 2)],
            'efgh',
            [(0, 3)],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
          (
            'append 3',
            'abcd',
            [(0, 1)],
            ' efgh',
            [(0, 2), (1, 3)],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
        ];
    for (final (name, aText, aTokens, bText, bTokens, text, tokens)
        in lineAppendCases) {
      test(
        name,
        () => _testApplyEdits(
          [(aText, aTokens), (bText, bTokens)],
          [(Range(1, aText.length + 1, 2, 1), '')],
          [(text, tokens)],
        ),
      );
    }
  });

  group('ContiguousMultilineTokens', () {
    ContiguousMultilineTokens create() => _create([
      ('one', [(0, 1)]),
      ('two', [(0, 2)]),
      ('three', [(0, 3)]),
    ], start: 5);

    List<Object?> state(ContiguousMultilineTokens tokens) => [
      tokens.startLineNumber,
      for (var i = tokens.startLineNumber; i <= tokens.endLineNumber; i++)
        switch (tokens.getLineTokens(i)) {
          null => null,
          final line => [
            for (final (i, value) in line.indexed)
              i.isEven ? value : TokenMetadata(value).foreground.value,
          ],
        },
    ];

    test('has a range of lines', () {
      expect(create().lineRange, LineRange(5, 8));
      expect(state(create()), [
        5,
        [3, 1],
        [3, 2],
        [5, 3],
      ]);
    });

    test('edits outside of the lines', () {
      expect(state(create()..applyEdit(const Range(2, 1, 4, 1), '')), [
        3, [3, 1], [3, 2], [5, 3], //
      ]);
      expect(state(create()..applyEdit(const Range(2, 1, 2, 1), 'a\nb\n')), [
        7, [3, 1], [3, 2], [5, 3], //
      ]);
      expect(state(create()..applyEdit(const Range(4, 1, 4, 2), 'ab')), [
        5, [3, 1], [3, 2], [5, 3], //
      ]);
      expect(state(create()..applyEdit(const Range(8, 1, 9, 1), 'a\n')), [
        5, [3, 1], [3, 2], [5, 3], //
      ]);
    });

    test('a deletion that goes beyond the lines', () {
      expect(state(create()..applyEdit(const Range(4, 1, 8, 1), '')), [0]);
      expect(state(create()..applyEdit(const Range(4, 2, 6, 2), '')), [
        4, [2, 2], [5, 3], //
      ]);
      // How long the joined line is, is not known.
      expect(state(create()..applyEdit(const Range(6, 2, 8, 2), '')), [
        5, [3, 1], null, //
      ]);
      expect(state(create()..applyEdit(const Range(6, 1, 8, 1), '')), [
        5, [3, 1], null, //
      ]);
    });

    test('new lines go to the index that is their line number', () {
      // As upstream, which is right only for tokens that start at line 1.
      expect(
        state(
          _create([
            ('a', [(0, 1)]),
            ('b', [(0, 2)]),
            ('c', [(0, 3)]),
            ('d', [(0, 4)]),
          ], start: 2)..applyEdit(const Range(2, 2, 2, 2), '\n'),
        ),
        [
          2,
          [1, 1],
          [1, 2],
          null,
          [1, 3],
          [1, 4],
        ],
      );
      expect(state(create()..applyEdit(const Range(5, 4, 5, 4), '\n\n')), [
        5, [3, 1], [3, 2], [5, 3], null, null, //
      ]);
    });

    test('the list that was given does not grow', () {
      final lines = [
        Uint32List.fromList([1, 2]),
      ];
      final tokens = ContiguousMultilineTokens(1, lines)
        ..appendLineTokens(.fromList([3, 4]));

      expect(tokens.endLineNumber, 2);
      expect(lines, hasLength(1));
    });

    test('does not write lines without known tokens', () {
      final tokens = create()..applyEdit(const Range(5, 4, 5, 4), '\n');

      expect(() => tokens.serializeSize, throwsUnsupportedError);
      expect(() => tokens.serialize(.new(100), 0), throwsUnsupportedError);
    });
  });

  group('ContiguousMultilineTokensBuilder', () {
    test('joins the lines that follow each other', () {
      final builder = ContiguousMultilineTokensBuilder();
      expect(builder.finalize(), isEmpty);
      builder
        ..add(3, .fromList([1, 10]))
        ..add(4, .fromList([2, 20]))
        ..add(6, .fromList([3, 30]))
        ..add(5, .fromList([4, 40]));

      expect(
        [for (final tokens in builder.finalize()) tokens.lineRange],
        [LineRange(3, 5), LineRange(6, 7), LineRange(5, 6)],
      );
    });

    test('writes and reads bytes', () {
      final builder = ContiguousMultilineTokensBuilder()
        ..add(3, .fromList([1, 0x01020304]))
        // A view of a part of a longer list
        ..add(4, .sublistView(Uint32List.fromList([9, 9, 2, 20, 9]), 2, 4))
        ..add(0x01020304, .fromList([3, 30, 4, 40]));
      final bytes = builder.serialize();

      // The numbers around the tokens are big endian.
      expect(bytes.sublist(0, 16), [
        0, 0, 0, 2, // the count
        0, 0, 0, 3, // the first line
        0, 0, 0, 2, // its lines
        0, 0, 0, 8, // the bytes of its first line
      ]);
      expect(bytes, hasLength(4 + 8 + 2 * (4 + 8) + 8 + 4 + 16));
      expect(Uint32List.sublistView(bytes, 16, 24), [1, 0x01020304]);

      final read = ContiguousMultilineTokensBuilder.deserialize(bytes);
      expect(
        [
          for (final tokens in read) ...[
            tokens.startLineNumber,
            for (var i = tokens.startLineNumber; i <= tokens.endLineNumber; i++)
              tokens.getLineTokens(i),
          ],
        ],
        [
          3, [1, 0x01020304], [2, 20], //
          0x01020304, [3, 30, 4, 40],
        ],
      );
    });

    test('reads bytes that do not start at the start of their buffer', () {
      final bytes =
          (ContiguousMultilineTokensBuilder()..add(3, .fromList([1, 10])))
              .serialize();
      final buffer = Uint8List(bytes.length + 4)..setAll(4, bytes);
      final [tokens] = ContiguousMultilineTokensBuilder.deserialize(
        .sublistView(buffer, 4),
      );

      expect(tokens.getLineTokens(3), [1, 10]);
    });

    test('edits change the bytes that were read', () {
      final bytes =
          (ContiguousMultilineTokensBuilder()..add(3, .fromList([1, 10])))
              .serialize();
      final [tokens] = ContiguousMultilineTokensBuilder.deserialize(bytes);
      tokens.applyEdit(const Range(3, 1, 3, 1), 'ab');

      final [again] = ContiguousMultilineTokensBuilder.deserialize(bytes);
      expect(again.getLineTokens(3), [3, 10]);
    });

    test('reads nothing from an empty list', () {
      final bytes = ContiguousMultilineTokensBuilder().serialize();
      expect(bytes, [0, 0, 0, 0]);
      expect(ContiguousMultilineTokensBuilder.deserialize(bytes), isEmpty);
    });
  });

  group('the tokens of one line', () {
    Uint32List tokens() => .fromList([3, 1, 5, 2, 9, 3]);

    test('unknown and empty ones stay', () {
      expect(deleteLineTokens(null, 0, 1), isNull);
      expect(deleteLineTokensBeginning(null, 1), isNull);
      expect(deleteLineTokensEnding(null, 1), isNull);
      expect(insertIntoLineTokens(null, 0, 1), isNull);
      expect(deleteLineTokens(kEmptyLineTokens, 0, 1), isEmpty);
      expect(deleteLineTokensBeginning(kEmptyLineTokens, 1), isEmpty);
      expect(deleteLineTokensEnding(kEmptyLineTokens, 1), isEmpty);
      expect(insertIntoLineTokens(kEmptyLineTokens, 0, 1), isEmpty);
    });

    test('joining', () {
      expect(joinLineTokens(tokens(), tokens()), [
        3, 1, 5, 2, 9, 3, 12, 1, 14, 2, 18, 3, //
      ]);
      expect(joinLineTokens(tokens(), kEmptyLineTokens), tokens());
      expect(joinLineTokens(kEmptyLineTokens, tokens()), tokens());
      expect(joinLineTokens(null, tokens()), isNull);
      expect(joinLineTokens(tokens(), null), isNull);
      expect(joinLineTokens(null, kEmptyLineTokens), isNull);
      expect(joinLineTokens(kEmptyLineTokens, null), isNull);
    });

    test('changes the list in place where its length stays', () {
      for (final edit in [
        (Uint32List list) => deleteLineTokens(list, 1, 2),
        (Uint32List list) => deleteLineTokens(list, 4, 7),
        (Uint32List list) => deleteLineTokens(list, 2, 2),
        (Uint32List list) => insertIntoLineTokens(list, 4, 2),
      ]) {
        final list = tokens();
        expect(edit(list), same(list));
      }
      expect(deleteLineTokens(tokens(), 0, 9), same(kEmptyLineTokens));
    });
  });
}
