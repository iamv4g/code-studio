// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/getBracketPairsInRange.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../modes/test_language_configuration_service.dart';
import '../../test_text_model.dart';
import 'tokenized_document.dart';

const _kLanguageId = 'testLanguage';

void main() {
  group('Bracket Pair Colorizer - getBracketPairsInRange', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();
    late TestLanguageConfigurationService languages;

    setUp(() => languages = store.add(TestLanguageConfigurationService()));

    void service(
      List<CharacterPair> brackets, {
      List<CharacterPair>? colorizedBracketPairs,
      String languageId = _kLanguageId,
    }) => store.add(
      languages.register(
        languageId,
        LanguageConfiguration(
          brackets: brackets,
          colorizedBracketPairs: colorizedBracketPairs,
        ),
      ),
    );

    DocumentToken token(
      String text, {
      String languageId = _kLanguageId,
      StandardTokenType tokenType = .other,
    }) => (
      text: text,
      languageId: languageId,
      tokenType: tokenType,
      hasBalancedBrackets: true,
    );

    TextModel createTokenizedModel(
      TokenizedDocument document, {
      String languageId = _kLanguageId,
    }) => store.add(
      createTextModel(
        document.text,
        languageId: languageId,
        languageConfigurationService: languages,
        languageIdCodec: document.codec,
      ),
    );

    TextModel createModel(String text) {
      final document = TokenizedDocument([token(text)]);
      store.add(
        tokenizationRegistry.register(
          _kLanguageId,
          document.tokenizationSupport,
        ),
      );
      service(
        [(open: '<', close: '>')],
        colorizedBracketPairs: [
          (open: '{', close: '}'),
          (open: '[', close: ']'),
          (open: '(', close: ')'),
        ],
      );
      return createTokenizedModel(document);
    }

    test('Basic 1', () {
      final doc = _AnnotatedDocument('{ ( [] ¹ ) [ ² { } ] () } []');
      final model = createModel(doc.text);
      model.tokenization.getLineTokens(1).getLanguageId(0);
      expect(
        model.bracketPairs
            .getBracketPairsInRange(doc.range(1, 2))
            .map(_describePair)
            .toList(),
        [
          (
            level: 0,
            range: '[1,1 -> 1,2]',
            openRange: '[1,1 -> 1,2]',
            closeRange: '[1,23 -> 1,24]',
          ),
          (
            level: 1,
            range: '[1,3 -> 1,4]',
            openRange: '[1,3 -> 1,4]',
            closeRange: '[1,9 -> 1,10]',
          ),
          (
            level: 1,
            range: '[1,11 -> 1,12]',
            openRange: '[1,11 -> 1,12]',
            closeRange: '[1,18 -> 1,19]',
          ),
        ],
      );
    });

    test('Basic 2', () {
      final doc = _AnnotatedDocument('{ ( [] ¹ ²) [  { } ] () } []');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketPairsInRange(doc.range(1, 2))
            .map(_describePair)
            .toList(),
        [
          (
            level: 0,
            range: '[1,1 -> 1,2]',
            openRange: '[1,1 -> 1,2]',
            closeRange: '[1,23 -> 1,24]',
          ),
          (
            level: 1,
            range: '[1,3 -> 1,4]',
            openRange: '[1,3 -> 1,4]',
            closeRange: '[1,9 -> 1,10]',
          ),
        ],
      );
    });

    test('Basic Empty', () {
      final doc = _AnnotatedDocument('¹ ² { ( [] ) [  { } ] () } []');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketPairsInRange(doc.range(1, 2))
            .map(_describePair)
            .toList(),
        isEmpty,
      );
    });

    test('unmatched closing brackets after position', () {
      service([(open: '{', close: '}'), (open: '[', close: ']')]);
      final model = store.add(
        createTextModel(
          '} text }',
          languageId: _kLanguageId,
          languageConfigurationService: languages,
        ),
      );
      expect(
        [
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 1),
            '{',
          ),
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 2),
            '{',
          ),
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 9),
            '{',
          ),
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 1),
            '[',
          ),
        ],
        [true, true, false, false],
      );
    });

    test(
      'unmatched closing bracket query waits for background tokenization',
      () {
        service([(open: '{', close: '}')]);
        final document = TokenizedDocument([
          token('"}"', tokenType: .string),
          token('}'),
        ]);
        store.add(
          tokenizationRegistry.register(
            _kLanguageId,
            _WithIdleBackgroundTokenizer(document.tokenizationSupport),
          ),
        );
        final model = createTokenizedModel(document);

        model.bracketPairs.getBracketsInRange(model.fullModelRange).toList();
        final beforeTokenization = model.bracketPairs
            .hasUnmatchedClosingBracketAfter(const Position(1, 1), '{');
        model.tokenization.forceTokenization(model.lineCount);
        final afterTokenization = model.bracketPairs
            .hasUnmatchedClosingBracketAfter(const Position(1, 1), '{');
        model.setValue('x${document.text}');
        expect(
          [
            beforeTokenization,
            afterTokenization,
            model.bracketPairs.hasUnmatchedClosingBracketAfter(
              const Position(1, 1),
              '{',
            ),
          ],
          [false, true, false],
        );
      },
    );

    test('unmatched closing brackets are language scoped', () {
      const outer = 'outerLanguage';
      const inner = 'innerLanguage';
      for (final languageId in [outer, inner]) {
        service([(open: '{', close: '}')], languageId: languageId);
      }
      final document = TokenizedDocument([
        token('x', languageId: outer),
        token('}', languageId: inner),
      ]);
      store.add(
        tokenizationRegistry.register(outer, document.tokenizationSupport),
      );
      final model = createTokenizedModel(document, languageId: outer);
      model.tokenization.forceTokenization(model.lineCount);
      model.bracketPairs.getBracketsInRange(model.fullModelRange).toList();

      expect(
        [
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 1),
            '{',
          ),
          model.bracketPairs.hasUnmatchedClosingBracketAfter(
            const Position(1, 2),
            '{',
          ),
        ],
        [false, true],
      );
    });

    test('Basic All', () {
      final doc = _AnnotatedDocument('¹ { ( [] ) [  { } ] () } [] ²');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketPairsInRange(doc.range(1, 2))
            .map(_describePair)
            .toList(),
        [
          (
            level: 0,
            range: '[1,2 -> 1,3]',
            openRange: '[1,2 -> 1,3]',
            closeRange: '[1,23 -> 1,24]',
          ),
          (
            level: 1,
            range: '[1,4 -> 1,5]',
            openRange: '[1,4 -> 1,5]',
            closeRange: '[1,9 -> 1,10]',
          ),
          (
            level: 2,
            range: '[1,6 -> 1,7]',
            openRange: '[1,6 -> 1,7]',
            closeRange: '[1,7 -> 1,8]',
          ),
          (
            level: 1,
            range: '[1,11 -> 1,12]',
            openRange: '[1,11 -> 1,12]',
            closeRange: '[1,18 -> 1,19]',
          ),
          (
            level: 2,
            range: '[1,14 -> 1,15]',
            openRange: '[1,14 -> 1,15]',
            closeRange: '[1,16 -> 1,17]',
          ),
          (
            level: 1,
            range: '[1,20 -> 1,21]',
            openRange: '[1,20 -> 1,21]',
            closeRange: '[1,21 -> 1,22]',
          ),
          (
            level: 0,
            range: '[1,25 -> 1,26]',
            openRange: '[1,25 -> 1,26]',
            closeRange: '[1,26 -> 1,27]',
          ),
        ],
      );
    });

    test('getBracketsInRange', () {
      final doc = _AnnotatedDocument('¹ { [ ( [ [ (  ) ] ] ) ] } { } ²');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketsInRange(doc.range(1, 2))
            .map(
              (b) => (
                level: b.nestingLevel,
                levelEqualBracketType: b.nestingLevelOfEqualBracketType,
                range: b.range.toString(),
              ),
            )
            .toList(),
        [
          (level: 0, levelEqualBracketType: 0, range: '[1,2 -> 1,3]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,4 -> 1,5]'),
          (level: 2, levelEqualBracketType: 0, range: '[1,6 -> 1,7]'),
          (level: 3, levelEqualBracketType: 1, range: '[1,8 -> 1,9]'),
          (level: 4, levelEqualBracketType: 2, range: '[1,10 -> 1,11]'),
          (level: 5, levelEqualBracketType: 1, range: '[1,12 -> 1,13]'),
          (level: 5, levelEqualBracketType: 1, range: '[1,15 -> 1,16]'),
          (level: 4, levelEqualBracketType: 2, range: '[1,17 -> 1,18]'),
          (level: 3, levelEqualBracketType: 1, range: '[1,19 -> 1,20]'),
          (level: 2, levelEqualBracketType: 0, range: '[1,21 -> 1,22]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,23 -> 1,24]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,25 -> 1,26]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,27 -> 1,28]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,29 -> 1,30]'),
        ],
      );
    });

    test('Test Error Brackets', () {
      final doc = _AnnotatedDocument('¹ { () ] ² ');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketsInRange(doc.range(1, 2))
            .map(
              (b) => (
                level: b.nestingLevel,
                isInvalid: b.isInvalid,
                range: b.range.toString(),
              ),
            )
            .toList(),
        [
          (level: 0, isInvalid: true, range: '[1,2 -> 1,3]'),
          (level: 1, isInvalid: false, range: '[1,4 -> 1,5]'),
          (level: 1, isInvalid: false, range: '[1,5 -> 1,6]'),
          (level: 0, isInvalid: true, range: '[1,7 -> 1,8]'),
        ],
      );
    });

    test('colorizedBracketsVSBrackets', () {
      final doc = _AnnotatedDocument('¹ {} [<()>] <{>} ²');
      final model = createModel(doc.text);
      expect(
        model.bracketPairs
            .getBracketsInRange(doc.range(1, 2), onlyColorizedBrackets: true)
            .map(
              (b) => (
                level: b.nestingLevel,
                levelEqualBracketType: b.nestingLevelOfEqualBracketType,
                range: b.range.toString(),
              ),
            )
            .toList(),
        [
          (level: 0, levelEqualBracketType: 0, range: '[1,2 -> 1,3]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,3 -> 1,4]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,5 -> 1,6]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,7 -> 1,8]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,8 -> 1,9]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,10 -> 1,11]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,13 -> 1,14]'),
          (level: -1, levelEqualBracketType: 0, range: '[1,15 -> 1,16]'),
        ],
      );
      expect(
        model.bracketPairs
            .getBracketsInRange(doc.range(1, 2), onlyColorizedBrackets: false)
            .map(
              (b) => (
                level: b.nestingLevel,
                levelEqualBracketType: b.nestingLevelOfEqualBracketType,
                range: b.range.toString(),
              ),
            )
            .toList(),
        [
          (level: 0, levelEqualBracketType: 0, range: '[1,2 -> 1,3]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,3 -> 1,4]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,5 -> 1,6]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,6 -> 1,7]'),
          (level: 2, levelEqualBracketType: 0, range: '[1,7 -> 1,8]'),
          (level: 2, levelEqualBracketType: 0, range: '[1,8 -> 1,9]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,9 -> 1,10]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,10 -> 1,11]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,12 -> 1,13]'),
          (level: 1, levelEqualBracketType: 0, range: '[1,13 -> 1,14]'),
          (level: 0, levelEqualBracketType: 0, range: '[1,14 -> 1,15]'),
          (level: -1, levelEqualBracketType: 0, range: '[1,15 -> 1,16]'),
        ],
      );
    });
  });
}

({int level, String range, String openRange, String? closeRange}) _describePair(
  BracketPairInfo pair,
) => (
  level: pair.nestingLevel,
  range: pair.openingBracketRange.toString(),
  openRange: pair.openingBracketRange.toString(),
  closeRange: pair.closingBracketRange?.toString(),
);

/// A tokenizer whose work in the background never comes to an end.
class _WithIdleBackgroundTokenizer(final ITokenizationSupport _support)
    implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens =>
      _support.backgroundTokenizerShouldOnlyVerifyTokens;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => _IdleBackgroundTokenizer();

  @override
  IState getInitialState() => _support.getInitialState();

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => _support.tokenize(line, state, hasEol: hasEol);

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) => _support.tokenizeEncoded(line, state, hasEol: hasEol);
}

class _IdleBackgroundTokenizer() implements IBackgroundTokenizer {
  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A line of text in which the digits ¹ and ² mark positions.
class _AnnotatedDocument(final String _source) {
  static final _mark = RegExp('[¹²]');

  late final String text = _source.replaceAll(_mark, '');

  Range range(int start, int end) =>
      Range.fromPositions(_getPosition(start), _getPosition(end));

  Position _getPosition(int number) {
    final before = _source.substring(0, _source.indexOf('¹²'[number - 1]));
    return Position(1, before.replaceAll(_mark, '').length + 1);
  }
}
