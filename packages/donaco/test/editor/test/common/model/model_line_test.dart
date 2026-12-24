// Upstream: src/vs/editor/test/common/model/model.line.test.ts
import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/utils.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../test_text_model.dart';

/// The start and the color of a token.
typedef _TestToken = (int, int);

typedef _Line = ({String text, List<_TestToken> tokens});

Uint32List _encode(List<_TestToken> tokens) => .fromList([
  for (final (startOffset, color) in tokens) ...[
    startOffset,
    color << kForegroundOffset,
  ],
]);

void _assertLineTokens(LineTokens actual, List<_TestToken> expected) {
  final tokens = _encode(expected);
  LineTokens.convertToEndOffset(tokens, actual.lineContent.length);
  expect(
    [
      for (var i = 0; i < actual.count; i++)
        (actual.getEndOffset(i), actual.getClassName(i)),
    ],
    [
      for (var i = 0; i < tokens.length; i += 2)
        (tokens[i], TokenMetadata(tokens[i + 1]).className),
    ],
  );
}

/// Gives a text model the tokens that the test sets.
class _ManualTokenizationSupport implements ITokenizationSupport {
  final Set<IBackgroundTokenizationStore> _stores = {};

  void setLineTokens(int lineNumber, Uint32List tokens) {
    final builder = ContiguousMultilineTokensBuilder()..add(lineNumber, tokens);
    for (final store in _stores) {
      store.setTokens(builder.finalize());
    }
  }

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IState getInitialState() => const _LineState(1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    _stores.add(store);
    return _ManualTokenizer(() => _stores.remove(store));
  }
}

class _ManualTokenizer(final void Function() _onDispose)
    implements IBackgroundTokenizer {
  @override
  void dispose() => _onDispose();

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) {}

  @override
  void reportMismatchingTokens(int lineNumber) {}
}

class const _LineState(final int lineNumber) implements IState {
  @override
  IState clone() => this;

  @override
  bool equals(IState other) =>
      other is _LineState && other.lineNumber == lineNumber;
}

void main() {
  group('ModelLine - getIndentLevel', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('getIndentLevel', () {
      for (final (text, expected) in const [
        ('', -1),
        (' ', -1),
        ('   \t', -1),
        ('Hello', 0),
        (' Hello', 1),
        ('   Hello', 3),
        ('\tHello', 4),
        (' \tHello', 4),
        ('  \tHello', 4),
        ('   \tHello', 4),
        ('    \tHello', 8),
        ('     \tHello', 8),
        ('\t Hello', 5),
        ('\t \tHello', 8),
      ]) {
        expect(computeIndentLevel(text, 4), expected, reason: '"$text"');
      }
    });
  });

  group('ModelLinesTokens', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    void testApplyEdits(
      List<_Line> initial,
      List<({Range range, String text})> edits,
      List<_Line> expected,
    ) {
      final support = _ManualTokenizationSupport();
      final registration = tokenizationRegistry.register('test', support);

      final model = createTextModel(
        initial.map((line) => line.text).join('\n'),
        languageId: 'test',
      );
      model.onBeforeAttached();
      for (final (index, line) in initial.indexed) {
        final tokens = _encode(line.tokens);
        LineTokens.convertToEndOffset(
          tokens,
          model.getLineMaxColumn(index + 1) - 1,
        );
        support.setLineTokens(index + 1, tokens);
      }

      model.applyEdits([
        for (final (:range, :text) in edits)
          SingleEditOperation(range: range, text: text),
      ]);

      for (final (index, line) in expected.indexed) {
        expect(model.getLineContent(index + 1), line.text);
        _assertLineTokens(
          model.tokenization.getLineTokens(index + 1),
          line.tokens,
        );
      }

      model.dispose();
      registration.dispose();
    }

    for (final (name, initial, edits, expected) in const [
      (
        'single delete 1',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 1, 1, 2), text: '')],
        [
          (text: 'ello world', tokens: [(0, 1), (4, 2), (5, 3)]),
        ],
      ),
      (
        'single delete 2',
        [
          (text: 'helloworld', tokens: [(0, 1), (5, 2)]),
        ],
        [(range: Range(1, 3, 1, 8), text: '')],
        [
          (text: 'herld', tokens: [(0, 1), (2, 2)]),
        ],
      ),
      (
        'single delete 3',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 1, 1, 6), text: '')],
        [
          (text: ' world', tokens: [(0, 2), (1, 3)]),
        ],
      ),
      (
        'single delete 4',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 2, 1, 7), text: '')],
        [
          (text: 'hworld', tokens: [(0, 1), (1, 3)]),
        ],
      ),
      (
        'single delete 5',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 1, 1, 12), text: '')],
        [
          (text: '', tokens: [(0, 1)]),
        ],
      ),
      (
        'multi delete 6',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
          (text: 'hello world', tokens: [(0, 7), (5, 8), (6, 9)]),
        ],
        [(range: Range(1, 6, 3, 6), text: '')],
        [
          (text: 'hello world', tokens: [(0, 1), (5, 8), (6, 9)]),
        ],
      ),
      (
        'multi delete 7',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
          (text: 'hello world', tokens: [(0, 7), (5, 8), (6, 9)]),
        ],
        [(range: Range(1, 12, 3, 12), text: '')],
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
      ),
      (
        'multi delete 8',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
          (text: 'hello world', tokens: [(0, 7), (5, 8), (6, 9)]),
        ],
        [(range: Range(1, 1, 3, 1), text: '')],
        [
          (text: 'hello world', tokens: [(0, 7), (5, 8), (6, 9)]),
        ],
      ),
      (
        'multi delete 9',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
          (text: 'hello world', tokens: [(0, 7), (5, 8), (6, 9)]),
        ],
        [(range: Range(1, 12, 3, 1), text: '')],
        [
          (
            text: 'hello worldhello world',
            tokens: [(0, 1), (5, 2), (6, 3), (11, 7), (16, 8), (17, 9)],
          ),
        ],
      ),
      (
        'single insert 1',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 1, 1, 1), text: 'xx')],
        [
          (text: 'xxhello world', tokens: [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 2',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 2, 1, 2), text: 'xx')],
        [
          (text: 'hxxello world', tokens: [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 3',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 6, 1, 6), text: 'xx')],
        [
          (text: 'helloxx world', tokens: [(0, 1), (7, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 4',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 7, 1, 7), text: 'xx')],
        [
          (text: 'hello xxworld', tokens: [(0, 1), (5, 2), (8, 3)]),
        ],
      ),
      (
        'single insert 5',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 12, 1, 12), text: 'xx')],
        [
          (text: 'hello worldxx', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
      ),
      (
        'multi insert 6',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 1, 1, 1), text: '\n')],
        [
          (text: '', tokens: [(0, 1)]),
          (text: 'hello world', tokens: [(0, 1)]),
        ],
      ),
      (
        'multi insert 7',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 12, 1, 12), text: '\n')],
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: '', tokens: [(0, 1)]),
        ],
      ),
      (
        'multi insert 8',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
        ],
        [(range: Range(1, 7, 1, 7), text: '\n')],
        [
          (text: 'hello ', tokens: [(0, 1), (5, 2)]),
          (text: 'world', tokens: [(0, 1)]),
        ],
      ),
      (
        'multi insert 9',
        [
          (text: 'hello world', tokens: [(0, 1), (5, 2), (6, 3)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
        ],
        [(range: Range(1, 7, 1, 7), text: 'xx\nyy')],
        [
          (text: 'hello xx', tokens: [(0, 1), (5, 2)]),
          (text: 'yyworld', tokens: [(0, 1)]),
          (text: 'hello world', tokens: [(0, 4), (5, 5), (6, 6)]),
        ],
      ),
    ]) {
      test(name, () {
        testApplyEdits(initial, edits, expected);
      });
    }

    test('insertion on empty line', () {
      final support = _ManualTokenizationSupport();
      final registration = tokenizationRegistry.register('test', support);

      final model = createTextModel('some text', languageId: 'test');
      final tokens = _encode([(0, 1)]);
      LineTokens.convertToEndOffset(tokens, model.getLineMaxColumn(1) - 1);
      support.setLineTokens(1, tokens);

      model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 10), text: ''),
      ]);

      support.setLineTokens(1, Uint32List(0));

      model.applyEdits([
        const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'a'),
      ]);

      _assertLineTokens(model.tokenization.getLineTokens(1), [(0, 1)]);

      model.dispose();
      registration.dispose();
    });

    for (final (
          name,
          initialText,
          initialTokens,
          edits,
          expectedText,
          expectedTokens,
        )
        in const <
          (
            String,
            String,
            List<_TestToken>,
            List<({int startColumn, int endColumn, String text})>,
            String,
            List<_TestToken>,
          )
        >[
          (
            'updates tokens on insertion 1',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 1, text: 'a')],
            'aabcd efgh',
            [(0, 1), (5, 2), (6, 3)],
          ),
          (
            'updates tokens on insertion 2',
            'aabcd efgh',
            [(0, 1), (5, 2), (6, 3)],
            [(startColumn: 2, endColumn: 2, text: 'x')],
            'axabcd efgh',
            [(0, 1), (6, 2), (7, 3)],
          ),
          (
            'updates tokens on insertion 3',
            'axabcd efgh',
            [(0, 1), (6, 2), (7, 3)],
            [(startColumn: 3, endColumn: 3, text: 'stu')],
            'axstuabcd efgh',
            [(0, 1), (9, 2), (10, 3)],
          ),
          (
            'updates tokens on insertion 4',
            'axstuabcd efgh',
            [(0, 1), (9, 2), (10, 3)],
            [(startColumn: 10, endColumn: 10, text: '\t')],
            'axstuabcd\t efgh',
            [(0, 1), (10, 2), (11, 3)],
          ),
          (
            'updates tokens on insertion 5',
            'axstuabcd\t efgh',
            [(0, 1), (10, 2), (11, 3)],
            [(startColumn: 12, endColumn: 12, text: 'dd')],
            'axstuabcd\t ddefgh',
            [(0, 1), (10, 2), (13, 3)],
          ),
          (
            'updates tokens on insertion 6',
            'axstuabcd\t ddefgh',
            [(0, 1), (10, 2), (13, 3)],
            [(startColumn: 18, endColumn: 18, text: 'xyz')],
            'axstuabcd\t ddefghxyz',
            [(0, 1), (10, 2), (13, 3)],
          ),
          (
            'updates tokens on insertion 7',
            'axstuabcd\t ddefghxyz',
            [(0, 1), (10, 2), (13, 3)],
            [(startColumn: 1, endColumn: 1, text: 'x')],
            'xaxstuabcd\t ddefghxyz',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 8',
            'xaxstuabcd\t ddefghxyz',
            [(0, 1), (11, 2), (14, 3)],
            [(startColumn: 22, endColumn: 22, text: 'x')],
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 9',
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
            [(startColumn: 2, endColumn: 2, text: '')],
            'xaxstuabcd\t ddefghxyzx',
            [(0, 1), (11, 2), (14, 3)],
          ),
          (
            'updates tokens on insertion 10',
            '',
            [],
            [(startColumn: 1, endColumn: 1, text: 'a')],
            'a',
            [(0, 1)],
          ),
          (
            'delete second token 2',
            'abcdefghij',
            [(0, 1), (3, 2), (6, 3)],
            [(startColumn: 4, endColumn: 7, text: '')],
            'abcghij',
            [(0, 1), (3, 3)],
          ),
          (
            'insert right before second token',
            'abcdefghij',
            [(0, 1), (3, 2), (6, 3)],
            [(startColumn: 4, endColumn: 4, text: 'hello')],
            'abchellodefghij',
            [(0, 1), (8, 2), (11, 3)],
          ),
          (
            'delete first char',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 2, text: '')],
            'bcd efgh',
            [(0, 1), (3, 2), (4, 3)],
          ),
          (
            'delete 2nd and 3rd chars',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 2, endColumn: 4, text: '')],
            'ad efgh',
            [(0, 1), (2, 2), (3, 3)],
          ),
          (
            'delete first token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 5, text: '')],
            ' efgh',
            [(0, 2), (1, 3)],
          ),
          (
            'delete second token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 5, endColumn: 6, text: '')],
            'abcdefgh',
            [(0, 1), (4, 3)],
          ),
          (
            'delete second token + a bit of the third one',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 5, endColumn: 7, text: '')],
            'abcdfgh',
            [(0, 1), (4, 3)],
          ),
          (
            'delete second and third token',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 5, endColumn: 10, text: '')],
            'abcd',
            [(0, 1)],
          ),
          (
            'delete everything',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 10, text: '')],
            '',
            [(0, 1)],
          ),
          (
            'noop',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 1, text: '')],
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
          ),
          (
            'equivalent to deleting first two chars',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 1, endColumn: 3, text: '')],
            'cd efgh',
            [(0, 1), (2, 2), (3, 3)],
          ),
          (
            'equivalent to deleting from 5 to the end',
            'abcd efgh',
            [(0, 1), (4, 2), (5, 3)],
            [(startColumn: 5, endColumn: 10, text: '')],
            'abcd',
            [(0, 1)],
          ),
          (
            'updates tokens on replace 1',
            'Hello world, ciao',
            [(0, 1), (5, 0), (6, 2), (11, 0), (13, 0)],
            [(startColumn: 1, endColumn: 6, text: 'Hi')],
            'Hi world, ciao',
            [(0, 0), (3, 2), (8, 0), (10, 0)],
          ),
          (
            'updates tokens on replace 2',
            'Hello world, ciao',
            [(0, 1), (5, 0), (6, 2), (11, 0), (13, 0)],
            [
              (startColumn: 1, endColumn: 6, text: 'Hi'),
              (startColumn: 8, endColumn: 12, text: 'my friends'),
            ],
            'Hi wmy friends, ciao',
            [(0, 0), (3, 2), (14, 0), (16, 0)],
          ),
        ]) {
      test(name, () {
        testApplyEdits(
          [(text: initialText, tokens: initialTokens)],
          [
            for (final (:startColumn, :endColumn, :text) in edits)
              (range: Range(1, startColumn, 1, endColumn), text: text),
          ],
          [(text: expectedText, tokens: expectedTokens)],
        );
      });
    }

    for (final (name, splitColumn, expectedText1, expectedText2, expectedTokens)
        in const [
          ('split at the beginning', 1, '', 'abcd efgh', [(0, 1)]),
          ('split at the end', 10, 'abcd efgh', '', [(0, 1), (4, 2), (5, 3)]),
          ('split inthe middle 1', 5, 'abcd', ' efgh', [(0, 1)]),
          ('split inthe middle 2', 6, 'abcd ', 'efgh', [(0, 1), (4, 2)]),
        ]) {
      test(name, () {
        testApplyEdits(
          [
            (text: 'abcd efgh', tokens: [(0, 1), (4, 2), (5, 3)]),
          ],
          [(range: Range(1, splitColumn, 1, splitColumn), text: '\n')],
          [
            (text: expectedText1, tokens: expectedTokens),
            (text: expectedText2, tokens: [(0, 1)]),
          ],
        );
      });
    }

    for (final (
          name,
          aText,
          aTokens,
          bText,
          bTokens,
          expectedText,
          expectedTokens,
        )
        in const <
          (
            String,
            String,
            List<_TestToken>,
            String,
            List<_TestToken>,
            String,
            List<_TestToken>,
          )
        >[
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
        ]) {
      test(name, () {
        testApplyEdits(
          [(text: aText, tokens: aTokens), (text: bText, tokens: bTokens)],
          [(range: Range(1, aText.length + 1, 2, 1), text: '')],
          [(text: expectedText, tokens: expectedTokens)],
        );
      });
    }
  });
}
