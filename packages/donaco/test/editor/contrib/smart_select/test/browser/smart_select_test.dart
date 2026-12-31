// Upstream: src/vs/editor/contrib/smartSelect/test/browser/smartSelect.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/smart_select/browser/bracket_selections.dart';
import 'package:donaco/src/editor/contrib/smart_select/browser/smart_select.dart';
import 'package:donaco/src/editor/contrib/smart_select/browser/word_selections.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/common/modes/supports/on_enter_rules.dart';
import '../../../../test/common/modes/test_language_configuration_service.dart';
import '../../../../test/common/test_text_model.dart';

class _Provider(final List<List<Range>>? Function(List<Position>) _answer)
    implements ISelectionRangeProvider {
  @override
  List<List<Range>>? provideSelectionRanges(
    ITextModel model,
    List<Position> positions,
    CancellationToken token,
  ) => _answer(positions);
}

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  final providers = LanguageFeatureRegistry<ISelectionRangeProvider>();
  late TestLanguageConfigurationService languages;

  setUp(() {
    languages = store.add(TestLanguageConfigurationService());
    store.add(
      languages.register(
        'mockJSMode',
        LanguageConfiguration(
          brackets: const [
            (open: '(', close: ')'),
            (open: '{', close: '}'),
            (open: '[', close: ']'),
          ],
          onEnterRules: javascriptOnEnterRules,
          wordPattern: RegExp(
            r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\=\+\[\{\]\}\\\;\:\'\"\,\.\<\>\/\?\s]+)''',
          ),
        ),
      ),
    );
  });

  ITextModel create(String text) => store.add(
    createTextModel(
      text,
      languageId: 'mockJSMode',
      languageConfigurationService: languages,
    ),
  );

  void assertGetRangesToPosition(
    List<String> text,
    int lineNumber,
    int column,
    List<Range> ranges, {
    bool selectLeadingAndTrailingWhitespace = true,
  }) {
    final actual = provideSelectionRanges(
      providers,
      create(text.join('\n')),
      [Position(lineNumber, column)],
      EditorSmartSelectOptions(
        selectLeadingAndTrailingWhitespace: selectLeadingAndTrailingWhitespace,
      ),
      .none,
    );
    expect(actual, [ranges.reversed]);
  }

  /// Asks [provide] about the place of the `|` in [text].
  void assertRanges(
    List<Range> Function(ITextModel model, Position position) provide,
    String text,
    List<Range> expected,
  ) {
    final model = create(text.replaceFirst('|', ''));
    expect(
      provide(model, model.getPositionAt(text.indexOf('|'))),
      expected,
      reason: text,
    );
  }

  void assertBrackets(String text, List<Range> expected) => assertRanges(
    (model, position) => bracketSelections(model, [position]).single,
    text,
    expected,
  );

  void assertWords(
    String text,
    List<Range> expected, {
    bool selectSubwords = true,
  }) => assertRanges(
    (model, position) =>
        wordSelections(model, position, selectSubwords: selectSubwords),
    text,
    expected,
  );

  group('SmartSelect', () {
    test('getRangesToPosition #1', () {
      assertGetRangesToPosition(
        const [
          'function a(bar, foo){',
          '\tif (bar) {',
          '\t\treturn (bar + (2 * foo))',
          '\t}',
          '}',
        ],
        3,
        20,
        const [
          Range(1, 1, 5, 2), // all
          Range(1, 21, 5, 2), // {} outside
          Range(1, 22, 5, 1), // {} inside
          Range(2, 1, 4, 3), // block
          Range(2, 1, 4, 3),
          Range(2, 2, 4, 3),
          Range(2, 11, 4, 3),
          Range(2, 12, 4, 2),
          Range(3, 1, 3, 27), // line w/ triva
          Range(3, 3, 3, 27), // line w/o triva
          Range(3, 10, 3, 27), // () outside
          Range(3, 11, 3, 26), // () inside
          Range(3, 17, 3, 26), // () outside
          Range(3, 18, 3, 25), // () inside
        ],
      );
    });

    test('config: selectLeadingAndTrailingWhitespace', () {
      assertGetRangesToPosition(
        const ['aaa', '\tbbb', ''],
        2,
        3,
        const [
          Range(1, 1, 3, 1), // all
          Range(2, 1, 2, 5), // line w/ triva
          Range(2, 2, 2, 5), // bbb
        ],
      );

      assertGetRangesToPosition(
        const ['aaa', '\tbbb', ''],
        2,
        3,
        const [
          Range(1, 1, 3, 1), // all
          Range(2, 2, 2, 5), // () inside
        ],
        selectLeadingAndTrailingWhitespace: false,
      );
    });

    test('getRangesToPosition #56886. Skip empty lines correctly.', () {
      assertGetRangesToPosition(
        const ['function a(bar, foo){', '\tif (bar) {', '', '\t}', '}'],
        3,
        1,
        const [
          Range(1, 1, 5, 2),
          Range(1, 21, 5, 2),
          Range(1, 22, 5, 1),
          Range(2, 1, 4, 3),
          Range(2, 1, 4, 3),
          Range(2, 2, 4, 3),
          Range(2, 11, 4, 3),
          Range(2, 12, 4, 2),
        ],
      );
    });

    test(
      'getRangesToPosition #56886. Do not skip lines with only whitespaces.',
      () {
        assertGetRangesToPosition(
          const ['function a(bar, foo){', '\tif (bar) {', ' ', '\t}', '}'],
          3,
          1,
          const [
            Range(1, 1, 5, 2), // all
            Range(1, 21, 5, 2), // {} outside
            Range(1, 22, 5, 1), // {} inside
            Range(2, 1, 4, 3),
            Range(2, 1, 4, 3),
            Range(2, 2, 4, 3),
            Range(2, 11, 4, 3),
            Range(2, 12, 4, 2),
            Range(3, 1, 3, 2), // block
            Range(3, 1, 3, 2), // empty line
          ],
        );
      },
    );

    test('getRangesToPosition #40658. Cursor at first position inside brackets should select line inside.', () {
      assertGetRangesToPosition(
        const [' [ ]', ' { } ', '( ) '],
        2,
        3,
        const [
          Range(1, 1, 3, 5),
          Range(2, 1, 2, 6), // line w/ triava
          Range(2, 2, 2, 5), // {} inside, line w/o triva
          Range(2, 3, 2, 4), // {} inside
        ],
      );
    });

    test('getRangesToPosition #40658. Cursor in empty brackets should reveal brackets first.', () {
      assertGetRangesToPosition(
        const [' [] ', ' { } ', '  ( ) '],
        1,
        3,
        const [
          Range(1, 1, 3, 7), // all
          Range(1, 1, 1, 5), // line w/ trival
          Range(1, 2, 1, 4), // [] outside, line w/o trival
          Range(1, 3, 1, 3), // [] inside
        ],
      );
    });

    test('getRangesToPosition #40658. Tokens before bracket will be revealed first.', () {
      assertGetRangesToPosition(
        const ['  [] ', ' { } ', 'selectthis( ) '],
        3,
        11,
        const [
          Range(1, 1, 3, 15), // all
          Range(3, 1, 3, 15), // line w/ trivia
          Range(3, 1, 3, 14), // line w/o trivia
          Range(3, 1, 3, 11), // word
        ],
      );
    });

    test('bracket selection', () {
      assertBrackets('(|)', const [Range(1, 2, 1, 2), Range(1, 1, 1, 3)]);

      assertBrackets('[[[](|)]]', const [
        Range(1, 6, 1, 6), Range(1, 5, 1, 7), // ()
        Range(1, 3, 1, 7), Range(1, 2, 1, 8), // [[]()]
        Range(1, 2, 1, 8), Range(1, 1, 1, 9), // [[[]()]]
      ]);

      assertBrackets('[a[](|)a]', const [
        Range(1, 6, 1, 6),
        Range(1, 5, 1, 7),
        Range(1, 2, 1, 8),
        Range(1, 1, 1, 9),
      ]);

      // no bracket
      assertBrackets('fofof|fofo', const []);

      // empty
      assertBrackets('[[[]()]]|', const []);
      assertBrackets('|[[[]()]]', const []);

      // edge
      assertBrackets('[|[[]()]]', const [Range(1, 2, 1, 8), Range(1, 1, 1, 9)]);
      assertBrackets('[[[]()]|]', const [Range(1, 2, 1, 8), Range(1, 1, 1, 9)]);

      assertBrackets('aaa(aaa)bbb(b|b)ccc(ccc)', const [
        Range(1, 13, 1, 15),
        Range(1, 12, 1, 16),
      ]);
      assertBrackets('(aaa(aaa)bbb(b|b)ccc(ccc))', const [
        Range(1, 14, 1, 16),
        Range(1, 13, 1, 17),
        Range(1, 2, 1, 25),
        Range(1, 1, 1, 26),
      ]);
    });

    test('bracket with leading/trailing', () {
      assertBrackets('for(a of b){\n  foo(|);\n}', const [
        Range(2, 7, 2, 7),
        Range(2, 6, 2, 8),
        Range(1, 13, 3, 1),
        Range(1, 12, 3, 2),
        Range(1, 1, 3, 2),
        Range(1, 1, 3, 2),
      ]);

      assertBrackets('for(a of b)\n{\n  foo(|);\n}', const [
        Range(3, 7, 3, 7),
        Range(3, 6, 3, 8),
        Range(2, 2, 4, 1),
        Range(2, 1, 4, 2),
        Range(1, 1, 4, 2),
        Range(1, 1, 4, 2),
      ]);
    });

    test('in-word ranges', () {
      assertWords('f|ooBar', const [
        Range(1, 1, 1, 4), // foo
        Range(1, 1, 1, 7), // fooBar
        Range(1, 1, 1, 7), // doc
      ]);

      assertWords('f|oo_Ba', const [
        Range(1, 1, 1, 4),
        Range(1, 1, 1, 7),
        Range(1, 1, 1, 7),
      ]);

      assertWords('f|oo-Ba', const [
        Range(1, 1, 1, 4),
        Range(1, 1, 1, 7),
        Range(1, 1, 1, 7),
      ]);
    });

    test('in-word ranges with selectSubwords=false', () {
      assertWords('f|ooBar', const [
        Range(1, 1, 1, 7),
        Range(1, 1, 1, 7),
      ], selectSubwords: false);

      assertWords('f|oo_Ba', const [
        Range(1, 1, 1, 7),
        Range(1, 1, 1, 7),
      ], selectSubwords: false);

      assertWords('f|oo-Ba', const [
        Range(1, 1, 1, 7),
        Range(1, 1, 1, 7),
      ], selectSubwords: false);
    });

    test('Default selection should select current word/hump first in camelCase #67493', () {
      assertWords('Abs|tractSmartSelect', const [
        Range(1, 1, 1, 9),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);

      assertWords('AbstractSma|rtSelect', const [
        Range(1, 9, 1, 14),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);

      assertWords('Abstrac-Sma|rt-elect', const [
        Range(1, 9, 1, 14),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);

      assertWords('Abstrac_Sma|rt_elect', const [
        Range(1, 9, 1, 14),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);

      assertWords('Abstrac_Sma|rt-elect', const [
        Range(1, 9, 1, 14),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);

      assertWords('Abstrac_Sma|rtSelect', const [
        Range(1, 9, 1, 14),
        Range(1, 1, 1, 20),
        Range(1, 1, 1, 20),
      ]);
    });

    test('Smart select: only add line ranges if they\'re contained by the next range #73850', () {
      final registration = providers.register(
        const LanguageFilter(language: '*'),
        _Provider(
          (_) => [
            const [Range(1, 10, 1, 11), Range(1, 10, 3, 2), Range(1, 1, 3, 2)],
          ],
        ),
      );

      assertGetRangesToPosition(
        const ['type T = {', '\tx: number', '}'],
        1,
        10,
        const [
          Range(1, 1, 3, 2), // all
          Range(1, 10, 3, 2), // { ... }
          Range(1, 10, 1, 11), // {
        ],
      );

      registration.dispose();
    });

    test(
      'Expand selection in words with underscores is inconsistent #90589',
      () {
        assertWords('Hel|lo_World', const [
          Range(1, 1, 1, 6),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello_Wo|rld', const [
          Range(1, 7, 1, 12),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello|_World', const [
          Range(1, 1, 1, 6),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello_|World', const [
          Range(1, 7, 1, 12),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello|-World', const [
          Range(1, 1, 1, 6),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello-|World', const [
          Range(1, 7, 1, 12),
          Range(1, 1, 1, 12),
          Range(1, 1, 1, 12),
        ]);

        assertWords('Hello|World', const [
          Range(1, 6, 1, 11),
          Range(1, 1, 1, 11),
          Range(1, 1, 1, 11),
        ]);
      },
    );
  });
}
