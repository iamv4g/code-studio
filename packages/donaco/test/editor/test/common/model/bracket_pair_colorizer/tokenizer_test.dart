// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/tokenizer.test.ts
import 'package:donaco/src/editor/common/core/ranges/offset_range.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart'
    show tokenizationRegistry;
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/parser.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../modes/test_language_configuration_service.dart';
import '../../test_text_model.dart';
import 'tokenized_document.dart';

const _kMode1 = 'testMode1';

List<Token> _readAllTokens(ITokenizer tokenizer, {int? limit}) {
  final tokens = <Token>[];
  for (var token = tokenizer.read(); token != null; token = tokenizer.read()) {
    tokens.add(token);
    if (tokens.length == limit) {
      fail('no end after $limit tokens');
    }
  }
  return tokens;
}

void main() {
  late DenseKeyProvider<String> denseKeyProvider;
  late LanguageAgnosticBracketTokens brackets;

  group('Bracket Pair Colorizer - Tokenizer', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();

    setUp(() {
      final service = store.add(TestLanguageConfigurationService());
      store.add(
        service.register(
          _kMode1,
          const LanguageConfiguration(
            brackets: [
              (open: '{', close: '}'),
              (open: '[', close: ']'),
              (open: '(', close: ')'),
              (open: 'begin', close: 'end'),
            ],
          ),
        ),
      );
      denseKeyProvider = DenseKeyProvider();
      brackets = LanguageAgnosticBracketTokens(
        denseKeyProvider,
        service.getLanguageConfiguration,
      );
    });

    test('Basic', () {
      DocumentToken standard(String text) => (
        text: text,
        languageId: _kMode1,
        tokenType: .other,
        hasBalancedBrackets: true,
      );
      DocumentToken comment(String text) => (
        text: text,
        languageId: _kMode1,
        tokenType: .comment,
        hasBalancedBrackets: true,
      );
      final document = TokenizedDocument([
        standard(' { } '), standard('be'), standard('gin end'), //
        standard('\n'),
        standard('hello'), comment('{'), standard('}'),
      ]);

      store.add(
        tokenizationRegistry.register(_kMode1, document.tokenizationSupport),
      );
      final model = store.add(
        createTextModel(
          document.text,
          languageId: _kMode1,
          languageIdCodec: document.codec,
        ),
      );
      model.tokenization.forceTokenization(model.lineCount);

      var offset = Length.zero;
      final tokens = [
        for (final token in _readAllTokens(
          TextBufferTokenizer(model, brackets),
        ))
          () {
            final start = offset;
            offset = offset.add(token.length);
            return (
              text: model.getValueInRange(start.toRange(offset)),
              kind: token.runtimeType,
              bracketId: token is BracketToken
                  ? denseKeyProvider.reverseLookup(token.bracketId)
                  : null,
              bracketIds: token is BracketToken
                  ? denseKeyProvider.reverseLookupSet(token.bracketIds).join()
                  : '',
            );
          }(),
      ];
      ({String text, Type kind, String? bracketId, String bracketIds}) plain(
        String text,
      ) => (text: text, kind: TextToken, bracketId: null, bracketIds: '');
      ({String text, Type kind, String? bracketId, String bracketIds}) bracket(
        String text,
        Type kind,
        String id,
      ) => (text: text, kind: kind, bracketId: id, bracketIds: id);
      expect(tokens, [
        plain(' '),
        bracket('{', OpeningBracketToken, 'testMode1:::{'),
        plain(' '),
        bracket('}', ClosingBracketToken, 'testMode1:::{'),
        plain(' '),
        bracket('begin', OpeningBracketToken, 'testMode1:::begin'),
        plain(' '),
        bracket('end', ClosingBracketToken, 'testMode1:::begin'),
        plain('\nhello{'),
        bracket('}', ClosingBracketToken, 'testMode1:::{'),
      ]);
    });

    TokenizedDocument document(String text) => TokenizedDocument([
      (
        text: text,
        languageId: _kMode1,
        tokenType: .other,
        hasBalancedBrackets: true,
      ),
    ]);

    test('read goes on after peek and after skip', () {
      final tokenizer = TextBufferTokenizer(document('{ab}'), brackets);
      final peeked = tokenizer.peek();
      expect(peeked, isA<OpeningBracketToken>());
      expect(tokenizer.peek(), same(peeked));
      expect(tokenizer.offset, Length.zero);
      expect(tokenizer.read(), same(peeked));
      expect(tokenizer.offset, const Length(0, 1));
      // Upstream returns the token again that was peeked.
      expect(tokenizer.read(), isA<TextToken>());
      expect(tokenizer.peek(), isA<ClosingBracketToken>());

      final skipping = TextBufferTokenizer(document('{ab}'), brackets)
        ..peek()
        ..skip(const Length(0, 1));
      expect(skipping.read(), isA<TextToken>());
      expect(skipping.read(), isA<ClosingBracketToken>());
      expect(skipping.read(), isNull);
      expect(skipping.peek(), isNull);
    });

    test('offset is where the next token starts', () {
      final tokenizer = TextBufferTokenizer(document('a{\n\n  bc}'), brackets);
      final offsets = <Length>[];
      var end = Length.zero;
      for (Token? token; (token = tokenizer.peek()) != null;) {
        offsets.add(tokenizer.offset);
        expect(tokenizer.offset, end);
        end = end.add(token!.length);
        tokenizer.read();
        expect(tokenizer.offset, end);
      }
      expect(offsets, const [
        Length.zero,
        Length(0, 1),
        Length(0, 2),
        Length(2, 4),
      ]);
      expect(tokenizer.offset, const Length(2, 5));

      // A token that was peeked does not count for what is skipped.
      final skipping = TextBufferTokenizer(document('a{\n\n  bc}'), brackets)
        ..read()
        ..peek()
        ..skip(const Length(1, 0));
      expect(skipping.offset, const Length(1, 0));
      skipping
        ..peek()
        ..skip(const Length(1, 4));
      expect(skipping.offset, const Length(2, 4));
      expect(skipping.read(), isA<ClosingBracketToken>());
    });

    test('texts of any length', () {
      for (final lineCount in [0, 1, 2]) {
        for (final columnCount in [1, 59, 60, 61]) {
          final text = '\n' * lineCount + ' ' * columnCount;
          final length = Length(lineCount, columnCount);
          final single = brackets.getSingleLanguageBracketTokens(_kMode1);
          final signs = BracketTokens.fromLanguage(
            ResolvedLanguageConfiguration(
              'signs',
              const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
            ),
            DenseKeyProvider(),
          );
          for (final tokenizer in [
            TextBufferTokenizer(document('{$text}'), brackets),
            FastTokenizer('{$text}', single),
            FastTokenizer('{$text}', signs),
          ]) {
            expect(
              [for (final token in _readAllTokens(tokenizer)) token.length],
              [const Length(0, 1), length, const Length(0, 1)],
            );
          }
        }
      }
    });

    group('brackets of signs only', () {
      late LanguageAgnosticBracketTokens signs;
      setUp(() {
        signs = LanguageAgnosticBracketTokens(
          DenseKeyProvider(),
          (languageId) => ResolvedLanguageConfiguration(
            languageId,
            const LanguageConfiguration(
              brackets: [(open: '{', close: '}'), (open: '</', close: '/>')],
            ),
          ),
        );
      });
      List<String> read(ITokenizer tokenizer) => [
        for (final token in _readAllTokens(tokenizer, limit: 20))
          switch (token) {
            BracketToken(:final astNode) => astNode.text,
            TextToken(:final length) => '${length.columnCount}',
          },
      ];

      test('are found next to each other, and only in their token', () {
        DocumentToken token(String text, StandardTokenType type) => (
          text: text,
          languageId: _kMode1,
          tokenType: type,
          hasBalancedBrackets: true,
        );
        final document = TokenizedDocument([
          token('a{{b', .other), token('{}', .comment), //
          token('é<<//>}', .other), token('</', .string),
        ]);
        expect(read(TextBufferTokenizer(document, signs)), [
          '1', '{', '{', '5', '</', '/>', '}', '2', //
        ]);
      });

      test('in a token that is longer than its line', () {
        final tokens = _LineTokens('{a', ends: [6]);
        expect(read(TextBufferTokenizer(_OneLine(tokens), signs)), [
          '{', '5', //
        ]);
      });
    });

    test('nothing is behind the last line', () {
      for (final lineCount in [1, 2, 3]) {
        final tokenizer = TextBufferTokenizer(document('{ab}'), brackets)
          ..skip(Length(lineCount, 0));
        expect(tokenizer.read(), isNull);
      }
    });

    test('the token of an empty line does not ask for its language', () {
      final source = _OneLine(_LineTokens('', ends: [0]), lineCount: 2);
      expect(TextBufferTokenizer(source, brackets).read(), isNotNull);
      expect(brackets.didLanguageChange(_kMode1), isFalse);
    });

    test('goes through a long line in a time that grows with its length', () {
      const count = 200000;
      final line = document('{}' * (count + 1)).getLineTokens(1);
      for (final tokens in [
        line.sliceZeroCopy(OffsetRange(0, 2 * count)),
        // It copies its text with each call, because it is not from the start.
        line.sliceZeroCopy(OffsetRange(2, 2 * count + 2)),
      ]) {
        final stopwatch = Stopwatch()..start();
        final tokenizer = TextBufferTokenizer(_OneLine(tokens), brackets);
        expect(_readAllTokens(tokenizer), hasLength(2 * count));
        // About 0.1 seconds. Copies of the rest of the line take over 10.
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 4)));
      }
    });

    // Upstream returns texts of length 0 without an end for such a last line.
    test('a last line whose tokens end before its text', () {
      for (final (tokens, expected) in [
        (_LineTokens('{a}', ends: []), [const Length(0, 3)]),
        (
          _LineTokens('{a}', ends: [1]),
          [const Length(0, 1), const Length(0, 2)],
        ),
        (_LineTokens('ab}', ends: [2]), [const Length(0, 3)]),
      ]) {
        final read = _readAllTokens(
          TextBufferTokenizer(_OneLine(tokens), brackets),
          limit: 10,
        );
        expect([for (final token in read) token.length], expected);
        expect(read.last, isA<TextToken>());

        final tree = parseDocument(
          TextBufferTokenizer(_OneLine(tokens), brackets),
          const [],
        );
        expect(tree.length, const Length(0, 3));
      }
    });

    test('tokens longer than their line', () {
      final tokens = _LineTokens('{a', ends: [6]);
      // The source may count the text or the tokens.
      for (final length in [2, 6]) {
        final tokenizer = TextBufferTokenizer(
          _OneLine(tokens, length: length),
          brackets,
        );
        expect(tokenizer.read(), isA<OpeningBracketToken>());
        expect(tokenizer.read()!.length, const Length(0, 5));
        expect(tokenizer.read(), isNull);
      }
    });

    test('FastTokenizer goes on after a bracket without a token', () {
      final service = TestLanguageConfigurationService();
      final registration = service.register(
        'a',
        const LanguageConfiguration(
          brackets: [(open: '{', close: '}'), (open: 'DO', close: 'OD')],
        ),
      );
      final tokens = BracketTokens.fromLanguage(
        service.getLanguageConfiguration('a'),
        DenseKeyProvider(),
      );
      // Upstream has `undefined` in its list, where its parser stops.
      expect(
        [
          for (final token in _readAllTokens(FastTokenizer('DO {', tokens)))
            (token.runtimeType, token.length),
        ],
        [
          (TextToken, const Length(0, 3)),
          (OpeningBracketToken, const Length(0, 1)),
        ],
      );
      expect(
        () => FastTokenizer('', tokens).skip(.zero),
        throwsUnsupportedError,
      );
      registration.dispose();
      service.dispose();
    });
  });
}

/// A text of the same line [lineCount] times.
class _OneLine(
  final IViewLineTokens _tokens, {
  final int? _length,
  @override final int lineCount = 1,
}) implements ITokenizerSource, ILineTokensSource {
  @override
  int getLineLength(int lineNumber) => _length ?? _tokens.lineContent.length;

  @override
  ILineTokensSource get tokenization => this;

  @override
  IViewLineTokens getLineTokens(int lineNumber) => _tokens;
}

/// A line whose tokens can end before or after its text.
class _LineTokens(
  @override final String lineContent, {
  required final List<int> _ends,
}) implements IViewLineTokens {
  @override
  int get count => _ends.length;

  @override
  int getEndOffset(int tokenIndex) => _ends[tokenIndex];

  @override
  int findTokenIndexAtOffset(int offset) => 0;

  @override
  String getLanguageId(int tokenIndex) => _kMode1;

  @override
  TokenMetadata getMetadata(int tokenIndex) =>
      const TokenMetadata(kBalancedBracketsMask);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
