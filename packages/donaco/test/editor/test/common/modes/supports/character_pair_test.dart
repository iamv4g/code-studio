// Upstream: src/vs/editor/test/common/modes/supports/characterPair.test.ts

import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/supports/character_pair.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../modes_test_utils.dart';

void main() {
  /// Two pairs are the same for a test if their texts and the tokens in which
  /// they are closed are.
  List<Object> render(List<AutoClosingPair> pairs) => [
    for (final pair in pairs)
      (
        pair.open,
        pair.close,
        pair is StandardAutoClosingPairConditional
            ? StandardTokenType.values.where(pair.isOK).length
            : 4,
      ),
  ];
  const ab = ('a', 'b', 4);

  bool testShouldAutoClose(
    CharacterPairSupport characterPairSupport,
    List<TokenText> line,
    int column,
  ) => characterPairSupport.autoClosingPairs.first.shouldAutoClose(
    createFakeScopedLineTokens(line),
    column,
  );

  group('CharacterPairSupport', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('only autoClosingPairs', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: 'a', close: 'b')],
        ),
      );
      expect(render(sup.autoClosingPairs), [ab]);
      expect(render(sup.surroundingPairs), [ab]);
    });

    test('only empty autoClosingPairs', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(autoClosingPairs: []),
      );
      expect(render(sup.autoClosingPairs), isEmpty);
      expect(render(sup.surroundingPairs), isEmpty);
    });

    test('only brackets', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(brackets: [(open: 'a', close: 'b')]),
      );
      expect(render(sup.autoClosingPairs), [ab]);
      expect(render(sup.surroundingPairs), [ab]);
    });

    test('only empty brackets', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(brackets: []),
      );
      expect(render(sup.autoClosingPairs), isEmpty);
      expect(render(sup.surroundingPairs), isEmpty);
    });

    test('only surroundingPairs', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          surroundingPairs: [AutoClosingPair(open: 'a', close: 'b')],
        ),
      );
      expect(render(sup.autoClosingPairs), isEmpty);
      expect(render(sup.surroundingPairs), [ab]);
    });

    test('only empty surroundingPairs', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(surroundingPairs: []),
      );
      expect(render(sup.autoClosingPairs), isEmpty);
      expect(render(sup.surroundingPairs), isEmpty);
    });

    test('brackets is ignored when having autoClosingPairs', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [],
          brackets: [(open: 'a', close: 'b')],
        ),
      );
      expect(render(sup.autoClosingPairs), isEmpty);
      expect(render(sup.surroundingPairs), isEmpty);
    });

    test('shouldAutoClosePair in empty line', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '{',
              close: '}',
              notIn: ['string', 'comment'],
            ),
          ],
        ),
      );
      const tokenText = <TokenText>[];
      expect(testShouldAutoClose(sup, tokenText, 1), true);
    });

    test('shouldAutoClosePair in not interesting line 1', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '{',
              close: '}',
              notIn: ['string', 'comment'],
            ),
          ],
        ),
      );
      const tokenText = <TokenText>[(text: 'do', type: .other)];
      expect(testShouldAutoClose(sup, tokenText, 3), true);
    });

    test('shouldAutoClosePair in not interesting line 2', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [AutoClosingPairConditional(open: '{', close: '}')],
        ),
      );
      const tokenText = <TokenText>[(text: 'do', type: .string)];
      expect(testShouldAutoClose(sup, tokenText, 3), true);
    });

    test('shouldAutoClosePair in interesting line 1', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '{',
              close: '}',
              notIn: ['string', 'comment'],
            ),
          ],
        ),
      );
      const tokenText = <TokenText>[(text: '"a"', type: .string)];
      expect(testShouldAutoClose(sup, tokenText, 1), false);
      expect(testShouldAutoClose(sup, tokenText, 2), false);
      expect(testShouldAutoClose(sup, tokenText, 3), false);
      expect(testShouldAutoClose(sup, tokenText, 4), false);
    });

    test('shouldAutoClosePair in interesting line 2', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '{',
              close: '}',
              notIn: ['string', 'comment'],
            ),
          ],
        ),
      );
      const tokenText = <TokenText>[
        (text: 'x=', type: .other),
        (text: '"a"', type: .string),
        (text: ';', type: .other),
      ];
      expect(testShouldAutoClose(sup, tokenText, 1), true);
      expect(testShouldAutoClose(sup, tokenText, 2), true);
      expect(testShouldAutoClose(sup, tokenText, 3), true);
      expect(testShouldAutoClose(sup, tokenText, 4), false);
      expect(testShouldAutoClose(sup, tokenText, 5), false);
      expect(testShouldAutoClose(sup, tokenText, 6), false);
      expect(testShouldAutoClose(sup, tokenText, 7), true);
    });

    test('shouldAutoClosePair in interesting line 3', () {
      final sup = CharacterPairSupport(
        const LanguageConfiguration(
          autoClosingPairs: [
            AutoClosingPairConditional(
              open: '{',
              close: '}',
              notIn: ['string', 'comment'],
            ),
          ],
        ),
      );
      const tokenText = <TokenText>[
        (text: ' ', type: .other),
        (text: '//a', type: .comment),
      ];
      expect(testShouldAutoClose(sup, tokenText, 1), true);
      expect(testShouldAutoClose(sup, tokenText, 2), true);
      expect(testShouldAutoClose(sup, tokenText, 3), false);
      expect(testShouldAutoClose(sup, tokenText, 4), false);
      expect(testShouldAutoClose(sup, tokenText, 5), false);
    });
  });

  test('a documentation comment is one more auto closing pair', () {
    List<Object> pairs(LanguageConfiguration config) =>
        render(CharacterPairSupport(config).autoClosingPairs);

    expect(
      pairs(
        const LanguageConfiguration(
          brackets: [(open: 'a', close: 'b')],
          docComment: DocComment(open: '/**', close: ' */'),
        ),
      ),
      [ab, ('/**', ' */', 4)],
    );
    expect(
      pairs(const LanguageConfiguration(docComment: DocComment(open: '/**'))),
      [('/**', '', 4)],
    );
  });

  test('getAutoCloseBeforeSet', () {
    final defaults = CharacterPairSupport(const LanguageConfiguration());
    expect(defaults.getAutoCloseBeforeSet(forQuotes: true), ';:.,=}])> \n\t');
    expect(
      defaults.getAutoCloseBeforeSet(forQuotes: false),
      '\'"`;:.,=}])> \n\t',
    );
    final own = CharacterPairSupport(
      const LanguageConfiguration(autoCloseBefore: ''),
    );
    expect(own.getAutoCloseBeforeSet(forQuotes: true), '');
    expect(own.getAutoCloseBeforeSet(forQuotes: false), '');
  });
}
