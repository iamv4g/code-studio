// Upstream: src/vs/editor/test/common/model/textModelWithTokens.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

const List<CharacterPair> _kBrackets = [
  (open: '{', close: '}'),
  (open: '[', close: ']'),
  (open: '(', close: ')'),
];

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  TextModel createTextModelWithBrackets(
    String text,
    List<CharacterPair> brackets,
  ) {
    const languageId = 'bracketMode2';
    final languages = store.add(TestLanguageConfigurationService());
    store.add(
      languages.register(languageId, LanguageConfiguration(brackets: brackets)),
    );
    return store.add(
      createTextModel(
        text,
        languageId: languageId,
        languageConfigurationService: languages,
      ),
    );
  }

  void assertIsNotBracket(TextModel model, int lineNumber, int column) =>
      expect(
        model.bracketPairs.matchBracket(Position(lineNumber, column)),
        isNull,
        reason: 'is not matching brackets at $lineNumber, $column',
      );

  void assertIsBracket(
    TextModel model,
    Position testPosition,
    List<Range> expected,
  ) {
    final actual = model.bracketPairs.matchBracket(testPosition);
    expect(
      actual == null
          ? null
          : ([actual.$1, actual.$2]..sort(Range.compareRangesUsingStarts)),
      expected..sort(Range.compareRangesUsingStarts),
      reason: 'matches brackets at $testPosition',
    );
  }

  group('TextModelWithTokens', () {
    void testBrackets(List<String> contents, List<CharacterPair> brackets) {
      const languageId = 'testMode';
      final languages = store.add(TestLanguageConfigurationService());
      store.add(
        languages.register(
          languageId,
          LanguageConfiguration(brackets: brackets),
        ),
      );

      final bracketTexts = {
        for (final (:open, :close) in brackets) ...[open, close],
      };
      final bracketsNew = languages
          .getLanguageConfiguration(languageId)
          .bracketsNew;
      final expectedBrackets = [
        for (final (lineIndex, lineText) in contents.indexed)
          for (var charIndex = 0; charIndex < lineText.length; charIndex++)
            if (bracketTexts.contains(lineText[charIndex]))
              FoundBracket(
                bracketInfo: bracketsNew.getBracketInfo(lineText[charIndex])!,
                range: Range(
                  lineIndex + 1,
                  charIndex + 1,
                  lineIndex + 1,
                  charIndex + 2,
                ),
              ),
      ];

      final model = store.add(
        createTextModel(
          contents.join('\n'),
          languageId: languageId,
          languageConfigurationService: languages,
        ),
      );

      (Range, Object)? toRelaxedFoundBracket(FoundBracket? bracket) =>
          bracket == null ? null : (bracket.range, bracket.bracketInfo);

      // findPrevBracket
      {
        var expectedBracketIndex = expectedBrackets.length - 1;
        var currentExpectedBracket = expectedBrackets.lastOrNull;
        for (var lineNumber = contents.length; lineNumber >= 1; lineNumber--) {
          for (
            var column = contents[lineNumber - 1].length + 1;
            column >= 1;
            column--
          ) {
            if (currentExpectedBracket != null &&
                lineNumber == currentExpectedBracket.range.startLineNumber &&
                column < currentExpectedBracket.range.endColumn) {
              expectedBracketIndex--;
              currentExpectedBracket = expectedBracketIndex >= 0
                  ? expectedBrackets[expectedBracketIndex]
                  : null;
            }
            expect(
              toRelaxedFoundBracket(
                model.bracketPairs.findPrevBracket(
                  Position(lineNumber, column),
                ),
              ),
              toRelaxedFoundBracket(currentExpectedBracket),
              reason: 'findPrevBracket of $lineNumber, $column',
            );
          }
        }
      }

      // findNextBracket
      {
        var expectedBracketIndex = 0;
        var currentExpectedBracket = expectedBrackets.firstOrNull;
        for (var lineNumber = 1; lineNumber <= contents.length; lineNumber++) {
          for (
            var column = 1;
            column <= contents[lineNumber - 1].length + 1;
            column++
          ) {
            if (currentExpectedBracket != null &&
                lineNumber == currentExpectedBracket.range.startLineNumber &&
                column > currentExpectedBracket.range.startColumn) {
              expectedBracketIndex++;
              currentExpectedBracket = expectedBrackets.elementAtOrNull(
                expectedBracketIndex,
              );
            }
            expect(
              toRelaxedFoundBracket(
                model.bracketPairs.findNextBracket(
                  Position(lineNumber, column),
                ),
              ),
              toRelaxedFoundBracket(currentExpectedBracket),
              reason: 'findNextBracket of $lineNumber, $column',
            );
          }
        }
      }
    }

    test(
      'brackets1',
      () => testBrackets(['if (a == 3) { return (7 * (a + 5)); }'], _kBrackets),
    );
  });

  group('TextModelWithTokens - bracket matching', () {
    test('bracket matching 1', () {
      const text =
          ')]}{[(\n'
          ')]}{[(';
      final model = createTextModelWithBrackets(text, _kBrackets);

      assertIsNotBracket(model, 1, 1);
      assertIsNotBracket(model, 1, 2);
      assertIsNotBracket(model, 1, 3);
      assertIsBracket(model, const Position(1, 4), [
        const Range(1, 4, 1, 5),
        const Range(2, 3, 2, 4),
      ]);
      assertIsBracket(model, const Position(1, 5), [
        const Range(1, 5, 1, 6),
        const Range(2, 2, 2, 3),
      ]);
      assertIsBracket(model, const Position(1, 6), [
        const Range(1, 6, 1, 7),
        const Range(2, 1, 2, 2),
      ]);
      assertIsBracket(model, const Position(1, 7), [
        const Range(1, 6, 1, 7),
        const Range(2, 1, 2, 2),
      ]);

      assertIsBracket(model, const Position(2, 1), [
        const Range(2, 1, 2, 2),
        const Range(1, 6, 1, 7),
      ]);
      assertIsBracket(model, const Position(2, 2), [
        const Range(2, 2, 2, 3),
        const Range(1, 5, 1, 6),
      ]);
      assertIsBracket(model, const Position(2, 3), [
        const Range(2, 3, 2, 4),
        const Range(1, 4, 1, 5),
      ]);
      assertIsBracket(model, const Position(2, 4), [
        const Range(2, 3, 2, 4),
        const Range(1, 4, 1, 5),
      ]);
      assertIsNotBracket(model, 2, 5);
      assertIsNotBracket(model, 2, 6);
      assertIsNotBracket(model, 2, 7);
    });

    test('bracket matching 2', () {
      const text =
          'var bar = {\n'
          'foo: {\n'
          '}, bar: {hallo: [{\n'
          '}, {\n'
          '}]}}';
      final model = createTextModelWithBrackets(text, _kBrackets);

      final brackets = [
        (
          const Position(1, 11),
          const Range(1, 11, 1, 12),
          const Range(5, 4, 5, 5),
        ),
        (
          const Position(1, 12),
          const Range(1, 11, 1, 12),
          const Range(5, 4, 5, 5),
        ),
        (
          const Position(2, 6),
          const Range(2, 6, 2, 7),
          const Range(3, 1, 3, 2),
        ),
        (
          const Position(2, 7),
          const Range(2, 6, 2, 7),
          const Range(3, 1, 3, 2),
        ),
        (
          const Position(3, 1),
          const Range(3, 1, 3, 2),
          const Range(2, 6, 2, 7),
        ),
        (
          const Position(3, 2),
          const Range(3, 1, 3, 2),
          const Range(2, 6, 2, 7),
        ),
        (
          const Position(3, 9),
          const Range(3, 9, 3, 10),
          const Range(5, 3, 5, 4),
        ),
        (
          const Position(3, 10),
          const Range(3, 9, 3, 10),
          const Range(5, 3, 5, 4),
        ),
        (
          const Position(3, 17),
          const Range(3, 17, 3, 18),
          const Range(5, 2, 5, 3),
        ),
        (
          const Position(3, 18),
          const Range(3, 18, 3, 19),
          const Range(4, 1, 4, 2),
        ),
        (
          const Position(3, 19),
          const Range(3, 18, 3, 19),
          const Range(4, 1, 4, 2),
        ),
        (
          const Position(4, 1),
          const Range(4, 1, 4, 2),
          const Range(3, 18, 3, 19),
        ),
        (
          const Position(4, 2),
          const Range(4, 1, 4, 2),
          const Range(3, 18, 3, 19),
        ),
        (
          const Position(4, 4),
          const Range(4, 4, 4, 5),
          const Range(5, 1, 5, 2),
        ),
        (
          const Position(4, 5),
          const Range(4, 4, 4, 5),
          const Range(5, 1, 5, 2),
        ),
        (
          const Position(5, 1),
          const Range(5, 1, 5, 2),
          const Range(4, 4, 4, 5),
        ),
        (
          const Position(5, 2),
          const Range(5, 2, 5, 3),
          const Range(3, 17, 3, 18),
        ),
        (
          const Position(5, 3),
          const Range(5, 3, 5, 4),
          const Range(3, 9, 3, 10),
        ),
        (
          const Position(5, 4),
          const Range(5, 4, 5, 5),
          const Range(1, 11, 1, 12),
        ),
        (
          const Position(5, 5),
          const Range(5, 4, 5, 5),
          const Range(1, 11, 1, 12),
        ),
      ];

      final isABracket = <Position>{};
      for (final (testPosition, bracket1, bracket2) in brackets) {
        assertIsBracket(model, testPosition, [bracket1, bracket2]);
        isABracket.add(testPosition);
      }

      for (var i = 1; i <= model.lineCount; i++) {
        for (var j = 1; j <= model.getLineContent(i).length + 1; j++) {
          if (!isABracket.contains(Position(i, j))) {
            assertIsNotBracket(model, i, j);
          }
        }
      }
    });
  });

  group('TextModelWithTokens 2', () {
    test('bracket matching 3', () {
      final text = [
        'begin',
        '    loop',
        '        if then',
        '        end if;',
        '    end loop;',
        'end;',
        '',
        'begin',
        '    loop',
        '        if then',
        '        end ifa;',
        '    end loop;',
        'end;',
      ].join('\n');
      final model = createTextModelWithBrackets(text, [
        (open: 'if', close: 'end if'),
        (open: 'loop', close: 'end loop'),
        (open: 'begin', close: 'end'),
      ]);

      // <if> ... <end ifa> is not matched
      assertIsNotBracket(model, 10, 9);

      // <if> ... <end if> is matched
      assertIsBracket(model, const Position(3, 9), [
        const Range(3, 9, 3, 11),
        const Range(4, 9, 4, 15),
      ]);
      assertIsBracket(model, const Position(4, 9), [
        const Range(4, 9, 4, 15),
        const Range(3, 9, 3, 11),
      ]);

      // <loop> ... <end loop> is matched
      assertIsBracket(model, const Position(2, 5), [
        const Range(2, 5, 2, 9),
        const Range(5, 5, 5, 13),
      ]);
      assertIsBracket(model, const Position(5, 5), [
        const Range(5, 5, 5, 13),
        const Range(2, 5, 2, 9),
      ]);

      // <begin> ... <end> is matched
      assertIsBracket(model, const Position(1, 1), [
        const Range(1, 1, 1, 6),
        const Range(6, 1, 6, 4),
      ]);
      assertIsBracket(model, const Position(6, 1), [
        const Range(6, 1, 6, 4),
        const Range(1, 1, 1, 6),
      ]);
    });

    test('bracket matching 4', () {
      final text = [
        'recordbegin',
        '  simplerecordbegin',
        '  endrecord',
        'endrecord',
      ].join('\n');
      final model = createTextModelWithBrackets(text, [
        (open: 'recordbegin', close: 'endrecord'),
        (open: 'simplerecordbegin', close: 'endrecord'),
      ]);

      // <recordbegin> ... <endrecord> is matched
      assertIsBracket(model, const Position(1, 1), [
        const Range(1, 1, 1, 12),
        const Range(4, 1, 4, 10),
      ]);
      assertIsBracket(model, const Position(4, 1), [
        const Range(4, 1, 4, 10),
        const Range(1, 1, 1, 12),
      ]);

      // <simplerecordbegin> ... <endrecord> is matched
      assertIsBracket(model, const Position(2, 3), [
        const Range(2, 3, 2, 20),
        const Range(3, 3, 3, 12),
      ]);
      assertIsBracket(model, const Position(3, 3), [
        const Range(3, 3, 3, 12),
        const Range(2, 3, 2, 20),
      ]);
    });

    /// Creates a text model whose tokenizer returns the tokens of [lines].
    TextModel createTokenizedModel(
      Map<String, List<int>> lines, {
      required String languageId,
      required TestLanguageIdCodec codec,
      required List<String> languageIds,
    }) {
      store.add(
        tokenizationRegistry.register(
          languageId,
          TestTokenizationSupport(
            (line, state) => (tokens: lines[line]!, endState: state),
          ),
        ),
      );
      final languages = store.add(TestLanguageConfigurationService());
      for (final languageId in languageIds) {
        store.add(
          languages.register(
            languageId,
            const LanguageConfiguration(brackets: _kBrackets),
          ),
        );
      }
      final model = store.add(
        createTextModel(
          lines.keys.join('\n'),
          languageId: languageId,
          languageConfigurationService: languages,
          languageIdCodec: codec,
        ),
      );
      for (var line = 1; line <= model.lineCount; line++) {
        model.tokenization.forceTokenization(line);
      }
      return model;
    }

    test('issue #95843: Highlighting of closing braces is indicating wrong brace when cursor is behind opening brace', () {
      final codec = TestLanguageIdCodec();
      final otherMetadata1 =
          codec.encodeLanguageId('testMode1').value | kBalancedBracketsMask;
      final otherMetadata2 =
          codec.encodeLanguageId('testMode2').value | kBalancedBracketsMask;
      final model = createTokenizedModel(
        {
          'function f() {': [
            for (final offset in [0, 8, 9, 10, 11, 12, 13]) ...[
              offset,
              otherMetadata1,
            ],
          ],
          '  return <p>{true}</p>;': [
            for (final offset in [0, 2, 8]) ...[offset, otherMetadata1],
            for (final offset in [9, 10, 11, 12]) ...[offset, otherMetadata2],
            13,
            otherMetadata1,
            for (final offset in [17, 18, 20, 21, 22]) ...[
              offset,
              otherMetadata2,
            ],
          ],
          '}': [0, otherMetadata1],
        },
        languageId: 'testMode1',
        codec: codec,
        languageIds: ['testMode1', 'testMode2'],
      );

      expect(model.bracketPairs.matchBracket(const Position(2, 14)), (
        const Range(2, 13, 2, 14),
        const Range(2, 18, 2, 19),
      ));
    });

    test(
      r'issue #88075: TypeScript brace matching is incorrect in `${}` strings',
      () {
        final codec = TestLanguageIdCodec();
        final otherMetadata = codec.encodeLanguageId('testMode').value;
        final stringMetadata =
            otherMetadata | StandardTokenType.string.index << kTokenTypeOffset;
        final model = createTokenizedModel(
          {
            'function hello() {': [0, otherMetadata],
            r'    console.log(`${100}`);': [
              0, otherMetadata, //
              16, stringMetadata,
              19, otherMetadata,
              22, stringMetadata,
              24, otherMetadata,
            ],
            '}': [0, otherMetadata],
          },
          languageId: 'testMode',
          codec: codec,
          languageIds: ['testMode'],
        );

        assertIsNotBracket(model, 2, 23);
        assertIsNotBracket(model, 2, 20);
      },
    );
  });

  group('TextModelWithTokens regression tests', () {
    test("microsoft/monaco-editor#122: Unhandled Exception: TypeError: Unable to get property 'replace' of undefined or null reference", () {
      const languageId1 = 'indicisiveMode1';
      const languageId2 = 'indicisiveMode2';

      void assertViewLineTokens(
        TextModel model,
        int lineNumber,
        ({int endIndex, int foreground}) expected, {
        required bool forceTokenization,
      }) {
        if (forceTokenization) {
          model.tokenization.forceTokenization(lineNumber);
        }
        final actual = model.tokenization.getLineTokens(lineNumber).inflate();
        expect(
          [
            for (var i = 0; i < actual.count; i++)
              (
                endIndex: actual.getEndOffset(i),
                foreground: actual.getForeground(i).value,
              ),
          ],
          [expected],
        );
      }

      var tokenId = 10;
      final tokenizationSupport = TestTokenizationSupport(
        (_, state) =>
            (tokens: [0, ++tokenId << kForegroundOffset], endState: state),
      );
      store
        ..add(tokenizationRegistry.register(languageId1, tokenizationSupport))
        ..add(tokenizationRegistry.register(languageId2, tokenizationSupport));

      final model = store.add(createTextModel('A model with\ntwo lines'));

      assertViewLineTokens(model, 1, (
        endIndex: 12,
        foreground: 1,
      ), forceTokenization: true);
      assertViewLineTokens(model, 2, (
        endIndex: 9,
        foreground: 1,
      ), forceTokenization: true);

      model.setLanguage(languageId1);

      assertViewLineTokens(model, 1, (
        endIndex: 12,
        foreground: 11,
      ), forceTokenization: true);
      assertViewLineTokens(model, 2, (
        endIndex: 9,
        foreground: 12,
      ), forceTokenization: true);

      model.setLanguage(languageId2);

      assertViewLineTokens(model, 1, (
        endIndex: 12,
        foreground: 1,
      ), forceTokenization: false);
      assertViewLineTokens(model, 2, (
        endIndex: 9,
        foreground: 1,
      ), forceTokenization: false);
    });

    test("microsoft/monaco-editor#133: Error: Cannot read property 'modeId' of undefined", () {
      final model = createTextModelWithBrackets(
        [
          'Imports System',
          'Imports System.Collections.Generic',
          '',
          'Module m1',
          '',
          '\tSub Main()',
          '\tEnd Sub',
          '',
          'End Module',
        ].join('\n'),
        [
          (open: 'module', close: 'end module'),
          (open: 'sub', close: 'end sub'),
        ],
      );
      expect(model.bracketPairs.matchBracket(const Position(4, 1)), (
        const Range(4, 1, 4, 7),
        const Range(9, 1, 9, 11),
      ));
    });

    test('issue #11856: Bracket matching does not work as expected if the opening brace symbol is contained in the closing brace symbol', () {
      final model = createTextModelWithBrackets(
        [
          'sequence "outer"',
          '     sequence "inner"',
          '     endsequence',
          'endsequence',
        ].join('\n'),
        [
          (open: 'sequence', close: 'endsequence'),
          (open: 'feature', close: 'endfeature'),
        ],
      );
      expect(model.bracketPairs.matchBracket(const Position(3, 9)), (
        const Range(2, 6, 2, 14),
        const Range(3, 6, 3, 17),
      ));
    });

    test('issue #63822: Wrong embedded language detected for empty lines', () {
      const outerMode = 'outerMode';
      const innerMode = 'innerMode';
      final codec = TestLanguageIdCodec();
      final encodedInnerMode = codec.encodeLanguageId(innerMode).value;
      store.add(
        tokenizationRegistry.register(
          outerMode,
          TestTokenizationSupport(
            (_, state) => (tokens: [0, encodedInnerMode], endState: state),
          ),
        ),
      );

      final model = store.add(
        createTextModel(
          'A model with one line',
          languageId: outerMode,
          languageIdCodec: codec,
        ),
      );
      model.tokenization.forceTokenization(1);
      expect(model.getLanguageIdAtPosition(1, 1), innerMode);
    });
  });

  group('TextModel.getLineIndentGuide', () {
    void assertIndentGuides(
      List<(int, int, int, int, String)> lines,
      int indentSize,
    ) {
      final text = [for (final line in lines) line.$5].join('\n');
      final model = store.add(createTextModel(text, languageId: 'testLang'))
        ..updateOptions(indentSize: IndentSize(indentSize));

      final actualIndents = model.guides.getLinesIndentGuides(
        1,
        model.lineCount,
      );
      final actual = [
        for (var line = 1; line <= model.lineCount; line++)
          () {
            final (:startLineNumber, :endLineNumber, :indent) = model.guides
                .getActiveIndentGuide(line, 1, model.lineCount);
            return (
              actualIndents[line - 1],
              startLineNumber,
              endLineNumber,
              indent,
              model.getLineContent(line),
            );
          }(),
      ];
      expect(actual, lines);
    }

    test(
      'getLineIndentGuide one level 2',
      () => assertIndentGuides([
        (0, 2, 4, 1, 'A'),
        (1, 2, 4, 1, '  A'),
        (1, 2, 4, 1, '  A'),
        (1, 2, 4, 1, '  A'),
      ], 2),
    );

    test(
      'getLineIndentGuide two levels',
      () => assertIndentGuides([
        (0, 2, 5, 1, 'A'),
        (1, 2, 5, 1, '  A'),
        (1, 4, 5, 2, '  A'),
        (2, 4, 5, 2, '    A'),
        (2, 4, 5, 2, '    A'),
      ], 2),
    );

    test(
      'getLineIndentGuide three levels',
      () => assertIndentGuides([
        (0, 2, 4, 1, 'A'),
        (1, 3, 4, 2, '  A'),
        (2, 4, 4, 3, '    A'),
        (3, 4, 4, 3, '      A'),
        (0, 5, 5, 0, 'A'),
      ], 2),
    );

    test(
      'getLineIndentGuide decreasing indent',
      () => assertIndentGuides([
        (2, 1, 1, 2, '    A'),
        (1, 1, 1, 2, '  A'),
        (0, 1, 2, 1, 'A'),
      ], 2),
    );

    test(
      'getLineIndentGuide Java',
      () => assertIndentGuides([
        (0, 2, 9, 1, 'class A {'),
        (1, 3, 4, 2, '  void foo() {'),
        (2, 3, 4, 2, '    console.log(1);'),
        (2, 3, 4, 2, '    console.log(2);'),
        (1, 3, 4, 2, '  }'),
        (1, 2, 9, 1, ''),
        (1, 8, 8, 2, '  void bar() {'),
        (2, 8, 8, 2, '    console.log(3);'),
        (1, 8, 8, 2, '  }'),
        (0, 2, 9, 1, '}'),
        (0, 12, 12, 1, 'interface B {'),
        (1, 12, 12, 1, '  void bar();'),
        (0, 12, 12, 1, '}'),
      ], 2),
    );

    test(
      'getLineIndentGuide Javadoc',
      () => assertIndentGuides([
        (0, 2, 3, 1, '/**'),
        (1, 2, 3, 1, ' * Comment'),
        (1, 2, 3, 1, ' */'),
        (0, 5, 6, 1, 'class A {'),
        (1, 5, 6, 1, '  void foo() {'),
        (1, 5, 6, 1, '  }'),
        (0, 5, 6, 1, '}'),
      ], 2),
    );

    test(
      'getLineIndentGuide Whitespace',
      () => assertIndentGuides([
        (0, 2, 7, 1, 'class A {'),
        (1, 2, 7, 1, ''),
        (1, 4, 5, 2, '  void foo() {'),
        (2, 4, 5, 2, '    '),
        (2, 4, 5, 2, '    return 1;'),
        (1, 4, 5, 2, '  }'),
        (1, 2, 7, 1, '      '),
        (0, 2, 7, 1, '}'),
      ], 2),
    );

    test(
      'getLineIndentGuide Tabs',
      () => assertIndentGuides([
        (0, 2, 7, 1, 'class A {'),
        (1, 2, 7, 1, '\t\t'),
        (1, 4, 5, 2, '\tvoid foo() {'),
        (2, 4, 5, 2, '\t \t//hello'),
        (2, 4, 5, 2, '\t    return 2;'),
        (1, 4, 5, 2, '  \t}'),
        (1, 2, 7, 1, '      '),
        (0, 2, 7, 1, '}'),
      ], 4),
    );

    test(
      'getLineIndentGuide checker.ts',
      () => assertIndentGuides([
        (0, 1, 1, 0, '/// <reference path="binder.ts"/>'),
        (0, 2, 2, 0, ''),
        (0, 3, 3, 0, '/* @internal */'),
        (0, 5, 16, 1, 'namespace ts {'),
        (1, 5, 16, 1, '    let nextSymbolId = 1;'),
        (1, 5, 16, 1, '    let nextNodeId = 1;'),
        (1, 5, 16, 1, '    let nextMergeId = 1;'),
        (1, 5, 16, 1, '    let nextFlowId = 1;'),
        (1, 5, 16, 1, ''),
        (1, 11, 15, 2, '    export function getNodeId(node: Node): number {'),
        (2, 12, 13, 3, '        if (!node.id) {'),
        (3, 12, 13, 3, '            node.id = nextNodeId;'),
        (3, 12, 13, 3, '            nextNodeId++;'),
        (2, 12, 13, 3, '        }'),
        (2, 11, 15, 2, '        return node.id;'),
        (1, 11, 15, 2, '    }'),
        (0, 5, 16, 1, '}'),
      ], 4),
    );

    test(
      'issue #8425 - Missing indentation lines for first level indentation',
      () => assertIndentGuides([
        (1, 2, 3, 2, '\tindent1'),
        (2, 2, 3, 2, '\t\tindent2'),
        (2, 2, 3, 2, '\t\tindent2'),
        (1, 2, 3, 2, '\tindent1'),
      ], 4),
    );

    test(
      'issue #8952 - Indentation guide lines going through text on .yml file',
      () => assertIndentGuides([
        (0, 2, 5, 1, 'properties:'),
        (1, 3, 5, 2, '    emailAddress:'),
        (2, 3, 5, 2, '        - bla'),
        (2, 5, 5, 3, '        - length:'),
        (3, 5, 5, 3, '            max: 255'),
        (0, 6, 6, 0, 'getters:'),
      ], 4),
    );

    test(
      'issue #11892 - Indent guides look funny',
      () => assertIndentGuides([
        (0, 2, 7, 1, 'function test(base) {'),
        (1, 3, 6, 2, '\tswitch (base) {'),
        (2, 4, 4, 3, '\t\tcase 1:'),
        (3, 4, 4, 3, '\t\t\treturn 1;'),
        (2, 6, 6, 3, '\t\tcase 2:'),
        (3, 6, 6, 3, '\t\t\treturn 2;'),
        (1, 2, 7, 1, '\t}'),
        (0, 2, 7, 1, '}'),
      ], 4),
    );

    test(
      'issue #12398 - Problem in indent guidelines',
      () => assertIndentGuides([
        (2, 2, 2, 3, '\t\t.bla'),
        (3, 2, 2, 3, '\t\t\tlabel(for)'),
        (0, 3, 3, 0, 'include script'),
      ], 4),
    );

    test('issue #49173', () {
      final model = store.add(
        createTextModel(
          [
            'class A {',
            '\tpublic m1(): void {',
            '\t}',
            '\tpublic m2(): void {',
            '\t}',
            '\tpublic m3(): void {',
            '\t}',
            '\tpublic m4(): void {',
            '\t}',
            '\tpublic m5(): void {',
            '\t}',
            '}',
          ].join('\n'),
        ),
      );
      expect(model.guides.getActiveIndentGuide(2, 4, 9), (
        startLineNumber: 2,
        endLineNumber: 9,
        indent: 1,
      ));
    });

    test(
      'tweaks - no active',
      () => assertIndentGuides([(0, 1, 1, 0, 'A'), (0, 2, 2, 0, 'A')], 2),
    );

    test(
      'tweaks - inside scope',
      () => assertIndentGuides([(0, 2, 2, 1, 'A'), (1, 2, 2, 1, '  A')], 2),
    );

    test(
      'tweaks - scope start',
      () => assertIndentGuides([
        (0, 2, 2, 1, 'A'),
        (1, 2, 2, 1, '  A'),
        (0, 2, 2, 1, 'A'),
      ], 2),
    );

    test(
      'tweaks - empty line',
      () => assertIndentGuides([
        (0, 2, 4, 1, 'A'),
        (1, 2, 4, 1, '  A'),
        (1, 2, 4, 1, ''),
        (1, 2, 4, 1, '  A'),
        (0, 2, 4, 1, 'A'),
      ], 2),
    );
  });
}
