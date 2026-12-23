// Upstream: src/vs/editor/test/common/model/bracketPairColorizer/brackets.test.ts
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/brackets.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/small_immutable_set.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/tokenizer.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../modes/test_language_configuration_service.dart';

void main() {
  group('Bracket Pair Colorizer - Brackets', () {
    final store = ensureNoDisposablesAreLeakedInTestSuite();

    test('Basic', () {
      const languageId = 'testMode1';
      final denseKeyProvider = DenseKeyProvider<String>();
      int getKey(String value) =>
          denseKeyProvider.getKey('$languageId:::$value');
      SmallImmutableSet getImmutableSet(List<String> elements) =>
          elements.fold(.empty, (set, element) => set.add(getKey(element)));

      final service = store.add(TestLanguageConfigurationService());
      store.add(
        service.register(
          languageId,
          const LanguageConfiguration(
            brackets: [
              (open: '{', close: '}'),
              (open: '[', close: ']'),
              (open: '(', close: ')'),
              // Verilog
              (open: 'begin', close: 'end'),
              (open: 'case', close: 'endcase'),
              (open: 'casez', close: 'endcase'),
              // LaTeX Parentheses
              (open: r'\left(', close: r'\right)'),
              (open: r'\left(', close: r'\right.'),
              (open: r'\left.', close: r'\right)'),
              // LaTeX Brackets
              (open: r'\left[', close: r'\right]'),
              (open: r'\left[', close: r'\right.'),
              (open: r'\left.', close: r'\right]'),
            ],
          ),
        ),
      );

      final brackets = LanguageAgnosticBracketTokens(
        denseKeyProvider,
        service.getLanguageConfiguration,
      );
      void expectToken(
        String text,
        int length,
        TypeMatcher<BracketToken> kind,
        String bracketId,
        List<String> bracketIds,
      ) {
        final token = brackets.getToken(text, languageId)!;
        expect(token, kind, reason: text);
        expect(token.length, Length(0, length), reason: text);
        expect(token.bracketId, getKey(bracketId), reason: text);
        expect(token.bracketIds, getImmutableSet(bracketIds), reason: text);
      }

      const opening = TypeMatcher<OpeningBracketToken>();
      const closing = TypeMatcher<ClosingBracketToken>();
      expectToken('{', 1, opening, '{', ['{']);
      expectToken('[', 1, opening, '[', ['[']);
      expectToken('(', 1, opening, '(', ['(']);
      expectToken('begin', 5, opening, 'begin', ['begin']);
      expectToken('case', 4, opening, 'case', ['case']);
      expectToken('casez', 5, opening, 'casez', ['casez']);
      expectToken(r'\left(', 6, opening, r'\left(', [r'\left(']);
      expectToken(r'\left.', 6, opening, r'\left.', [r'\left.']);
      expectToken(r'\left[', 6, opening, r'\left[', [r'\left[']);

      expectToken('}', 1, closing, '{', ['{']);
      expectToken(']', 1, closing, '[', ['[']);
      expectToken(')', 1, closing, '(', ['(']);
      expectToken('end', 3, closing, 'begin', ['begin']);
      expectToken('endcase', 7, closing, 'case', ['case', 'casez']);
      expectToken(r'\right)', 7, closing, r'\left(', [r'\left(', r'\left.']);
      expectToken(r'\right.', 7, closing, r'\left(', [r'\left(', r'\left[']);
      expectToken(r'\right]', 7, closing, r'\left[', [r'\left[', r'\left.']);
    });
  });

  test('a language without brackets', () {
    final tokens = BracketTokens.fromLanguage(
      ResolvedLanguageConfiguration('a', const .new()),
      DenseKeyProvider(),
    );
    expect(tokens.isEmpty, isTrue);
    expect(tokens.regExp, isNull);
    expect(tokens.getToken('{'), isNull);
  });
}
