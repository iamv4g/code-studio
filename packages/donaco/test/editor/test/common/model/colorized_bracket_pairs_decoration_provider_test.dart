// No upstream test covers colorizedBracketPairsDecorationProvider.ts.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../../../platform/theme/test/common/test_theme_service.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';

void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();

  TextModel create(String text) {
    final languages = store.add(TestLanguageConfigurationService());
    store.add(
      languages.register(
        'test',
        const LanguageConfiguration(
          brackets: [
            (open: '{', close: '}'),
            (open: '(', close: ')'),
            (open: '[', close: ']'),
          ],
          colorizedBracketPairs: [
            (open: '{', close: '}'),
            (open: '(', close: ')'),
          ],
        ),
      ),
    );
    return store.add(
      createTextModel(
        text,
        languageId: 'test',
        languageConfigurationService: languages,
      ),
    );
  }

  void colorize(TextModel model, {bool enabled = true, bool pools = false}) =>
      model.updateOptions(
        bracketColorizationOptions: (
          enabled: enabled,
          independentColorPoolPerBracketType: pools,
        ),
      );

  /// The text of each decoration with its class name.
  List<String> show(TextModel model, List<ModelDecoration> decorations) => [
    for (final ModelDecoration(:range, :options) in decorations)
      '${model.getValueInRange(range)} ${options.inlineClassName}',
  ];

  group('The decorations of brackets', () {
    test('have a class name for the level', () {
      final model = create('{([])}\n(}');

      final decorations = model.getAllDecorations();

      expect(show(model, decorations), [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-1',
        ') bracket-highlighting-1',
        '} bracket-highlighting-0',
        // Also an opening bracket that nobody closes.
        '( unexpected-closing-bracket',
        '} unexpected-closing-bracket',
      ]);
      expect(decorations[1].id, 'bracket[1,2 -> 1,3]-1');
      expect(decorations[1].ownerId, 0);
      expect(decorations[1].options.description, 'BracketPairColorization');
    });

    test('count the levels of each kind alone if the options say so', () {
      final model = create('{(){}}');
      expect(show(model, model.getAllDecorations()).take(4), [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-1',
        ') bracket-highlighting-1',
        '{ bracket-highlighting-1',
      ]);

      colorize(model, pools: true);

      expect(show(model, model.getAllDecorations()).take(4), [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-0',
        ') bracket-highlighting-0',
        '{ bracket-highlighting-1',
      ]);
    });

    test('begin with the first class name again after 30 levels', () {
      final model = create('(' * 32 + ')' * 32);

      expect(show(model, model.getAllDecorations()).sublist(29, 32), [
        '( bracket-highlighting-29',
        '( bracket-highlighting-0',
        '( bracket-highlighting-1',
      ]);
    });

    test('are in the answers about lines, but not about the minimap', () {
      final model = create('{}\n()\n{}');
      const both = ['( bracket-highlighting-0', ') bracket-highlighting-0'];
      const range = Range(2, 1, 2, 3);

      expect(show(model, model.getLineDecorations(2)), both);
      expect(show(model, model.getLinesDecorations(2, 2)), both);
      expect(show(model, model.getDecorationsInRange(range)), both);
      expect(
        model.getDecorationsInRange(range, onlyMinimapDecorations: true),
        isEmpty,
      );
      expect(model.getOverviewRulerDecorations(), isEmpty);
      expect(model.getAllMarginDecorations(), isEmpty);
      expect(model.getFontDecorationsInRange(range), isEmpty);
      expect(model.getCustomLineHeightsDecorations(), isEmpty);
      expect(model.getCustomLineHeightsDecorationsInRange(range), isEmpty);
      expect(model.getInjectedTextDecorations(), isEmpty);
    });

    test('come after those of the model', () {
      final model = create('()');
      model.deltaDecorations(const [], [
        ModelDeltaDecoration(
          range: const Range(1, 2, 1, 3),
          options: ModelDecorationOptions(
            description: 'own',
            inlineClassName: 'own',
          ),
        ),
      ], ownerId: 1);
      const expected = [
        ') own',
        '( bracket-highlighting-0',
        ') bracket-highlighting-0',
      ];

      expect(show(model, model.getAllDecorations(ownerId: 1)), expected);
      expect(show(model, model.getLineDecorations(1, ownerId: 1)), expected);
      expect(
        show(
          model,
          model.getDecorationsInRange(model.fullModelRange, ownerId: 2),
        ),
        expected.skip(1),
      );
    });

    test('follow the options of an open model', () {
      final model = create('{()}');
      final seen = <List<String>>[];
      store.add(
        model.onDidChangeDecorations.listen((event) {
          expect(event.affectsMinimap, isTrue);
          expect(event.affectsOverviewRuler, isTrue);
          seen.add(show(model, model.getLineDecorations(1)));
        }),
      );
      const levels = [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-1',
        ') bracket-highlighting-1',
        '} bracket-highlighting-0',
      ];
      const pools = [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-0',
        ') bracket-highlighting-0',
        '} bracket-highlighting-0',
      ];

      // The first question makes the tree of the brackets.
      expect(show(model, model.getLineDecorations(1)), levels);
      expect(seen, [levels]);

      // A listener already sees the new options, unlike in upstream.
      colorize(model, enabled: false);
      expect(seen, [levels, isEmpty]);
      expect(model.getLineDecorations(1), isEmpty);
      expect(model.getDecorationsInRange(model.fullModelRange), isEmpty);
      expect(model.getAllDecorations(), isEmpty);

      colorize(model);
      expect(seen, [levels, isEmpty, levels]);

      colorize(model, pools: true);
      expect(seen, [levels, isEmpty, levels, pools]);

      // Nothing changes.
      colorize(model, pools: true);
      expect(seen, hasLength(4));
    });

    test('follow an edit', () {
      final model = create('()');
      expect(show(model, model.getAllDecorations()), hasLength(2));
      var changes = 0;
      store.add(model.onDidChangeDecorations.listen((_) => changes++));

      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: '{'),
        SingleEditOperation(range: Range(1, 3, 1, 3), text: '}'),
      ]);

      expect(changes, greaterThan(0));
      expect(show(model, model.getAllDecorations()), [
        '{ bracket-highlighting-0',
        '( bracket-highlighting-1',
        ') bracket-highlighting-1',
        '} bracket-highlighting-0',
      ]);
    });

    for (final (name, query)
        in <(String, List<ModelDecoration> Function(TextModel))>[
          ('all', (model) => model.getAllDecorations()),
          (
            'of a range',
            (model) => model.getDecorationsInRange(const Range(1, 1, 1, 6)),
          ),
          ('of lines', (model) => model.getLinesDecorations(1, 1)),
        ]) {
      test('$name are right when a listener of the first query edits', () {
        final model = create('{()}')
          ..deltaDecorations(const [], [
            ModelDeltaDecoration(
              range: const Range(1, 2, 1, 3),
              options: ModelDecorationOptions(description: 'own'),
            ),
          ]);
        var changes = 0;
        store.add(
          model.onDidChangeDecorations.listen((_) {
            if (changes++ == 0) {
              colorize(model, pools: true);
              model.applyEdits(const [
                SingleEditOperation(range: Range(1, 1, 1, 1), text: 'X'),
              ]);
            }
          }),
        );

        expect(show(model, query(model)), [
          '( null',
          '{ bracket-highlighting-0',
          '( bracket-highlighting-0',
          ') bracket-highlighting-0',
          '} bracket-highlighting-0',
        ]);
      });
    }

    test('of a line are none when a listener of the query removes it', () {
      final model = create('{(\n(\n[()]}');
      var changes = 0;
      store.add(
        model.onDidChangeDecorations.listen((_) {
          if (changes++ == 0) {
            model.setValue('()');
          }
        }),
      );

      expect(model.getLineDecorations(3), isEmpty);
      expect(model.getLineDecorations(1), hasLength(2));
    });

    test('are right when a listener shortens a text too long for a tree', () {
      final model = create('()\n');
      expect(model.getLineDecorations(1), hasLength(2));
      model
        ..applyEdits([
          SingleEditOperation(
            range: const Range(2, 1, 2, 1),
            text: 'a' * (50000 * 100),
          ),
        ])
        ..deltaDecorations(const [], [
          ModelDeltaDecoration(
            range: const Range(1, 1, 1, 3),
            options: ModelDecorationOptions(
              description: 'own',
              stickiness: .neverGrowsWhenTypingAtEdges,
            ),
          ),
        ]);
      var changes = 0;
      store.add(
        model.bracketPairs.onDidChange.listen((_) {
          if (changes++ == 0) {
            model.applyEdits([
              SingleEditOperation(
                range: Range(2, 1, 2, model.getLineMaxColumn(2)),
                text: '',
              ),
              const SingleEditOperation(range: Range(1, 1, 1, 1), text: '\n'),
            ]);
          }
        }),
      );

      expect(model.getLineDecorations(1), isEmpty);
      expect(changes, greaterThan(0));
      expect(show(model, model.getLineDecorations(2)), [
        '() null',
        '( bracket-highlighting-0',
        ') bracket-highlighting-0',
      ]);
    });

    test('are not prepared for a line that does not exist', () {
      final model = create('()');
      var changes = 0;
      store.add(model.bracketPairs.onDidChange.listen((_) => changes++));

      expect(model.getLineDecorations(0), isEmpty);
      expect(model.getLineDecorations(2), isEmpty);
      expect(changes, 0);
      model.dispose();
      expect(model.getLineDecorations(0), isEmpty);
    });

    test('are not prepared for the minimap or without colors', () {
      final model = create('()');
      var changes = 0;
      store.add(model.bracketPairs.onDidChange.listen((_) => changes++));

      model.getDecorationsInRange(
        const Range(1, 1, 1, 3),
        onlyMinimapDecorations: true,
      );
      colorize(model, enabled: false);
      model.getAllDecorations();

      expect(changes, 0);
    });

    test('change before the listeners of the options hear of them', () {
      final model = create('()')..getAllDecorations();
      final events = <String>[];
      store
        ..add(model.onDidChangeOptions.listen((_) => events.add('options')))
        ..add(model.onDidChangeDecorations.listen((_) => events.add('colors')));

      colorize(model, enabled: false);

      expect(events, ['colors', 'options']);
    });

    test('a listener can dispose of the model when the options change', () {
      final model = create('()');
      expect(model.getAllDecorations(), hasLength(2));
      store.add(model.onDidChangeDecorations.listen((_) => model.dispose()));

      colorize(model, enabled: false);

      expect(model.isDisposed, isTrue);
    });
  });

  group('The colors of brackets', () {
    List<String?> colorsOf(IColorTheme theme, Iterable<int> levels) {
      final styles = themingRegistry.createStyles(theme);
      return [
        for (final level in levels)
          styles['bracket-highlighting-$level']?.color?.formatHexA(),
      ];
    }

    String foreground(int number) => 'editorBracketHighlight.foreground$number';

    test('are the first three of the theme without other settings', () {
      final theme = DefaultColorTheme(colorRegistry);

      expect(colorsOf(theme, [0, 1, 2, 3, 29]), [
        '#ffd700ff',
        '#da70d6ff',
        '#179fffff',
        '#ffd700ff',
        '#179fffff',
      ]);
      expect(
        themingRegistry.createStyles(theme)['unexpected-closing-bracket'],
        ClassStyle(color: EditorColor.fromHex('#ff1212cc')),
      );
    });

    test('leave out what the theme makes transparent', () {
      final theme = DefaultColorTheme(colorRegistry, .dark, {
        foreground(2): '#ffffff00',
        foreground(5): '#0000ff',
      });

      expect(colorsOf(theme, [0, 1, 2, 3]), [
        '#ffd700ff',
        '#179fffff',
        '#0000ffff',
        '#ffd700ff',
      ]);
    });

    test('in a frame are before those of the levels', () {
      final theme = DefaultColorTheme(colorRegistry, .dark, {
        'editorBracketMatch.foreground': '#ff0000',
      });
      final blue = ClassStyle(color: EditorColor.fromHex('#0000ff'));
      String? color() => themingRegistry
          .createStyles(theme)['bracket-match-inline bracket-highlighting-0']
          ?.color
          ?.formatHexA();
      String? colorWith(ThemingParticipant participant) {
        final registration = themingRegistry.register(participant);
        try {
          return color();
        } finally {
          registration.dispose();
        }
      }

      expect(color(), '#ff0000ff');
      expect(
        colorWith((_, addStyle) => addStyle('bracket-highlighting-0', blue)),
        '#ff0000ff',
      );
      // As with `!important` in CSS that comes later.
      expect(
        colorWith(
          (_, addStyle) => addStyle('bracket-match-inline', blue, priority: 1),
        ),
        '#0000ffff',
      );
      expect(color(), '#ff0000ff');
    });

    test('are none in a theme without a visible one', () {
      final transparent = {
        for (var number = 1; number <= 6; number++)
          foreground(number): '#ffffff00',
      };

      for (final theme in [
        DefaultColorTheme(colorRegistry, .dark, transparent),
        TestColorTheme(),
      ]) {
        expect(colorsOf(theme, [0, 1, 29]), [null, null, null]);
      }
      expect(themingRegistry.createStyles(TestColorTheme()).rules, isEmpty);
    });
  });

  test(
    'The text of what was found has its own color, if the theme has one',
    () {
      final styles = themingRegistry.createStyles(
        DefaultColorTheme(colorRegistry, .dark, {
          kEditorFindMatchForeground.id: '#ff0000',
          kEditorFindMatchHighlightForeground.id: '#00ff00',
        }),
      );
      expect(
        [
          styles['currentFindMatchInline']?.color?.formatHexA(),
          styles['findMatchInline']?.color?.formatHexA(),
        ],
        ['#ff0000ff', '#00ff00ff'],
      );
      final others = themingRegistry.createStyles(
        DefaultColorTheme(colorRegistry, .dark),
      );
      expect(others['currentFindMatchInline'], isNull);
      expect(others['findMatchInline'], isNull);
    },
  );

  group('The color of an option', () {
    const themed = ThemeDecorationColor(ThemeColor('a'));
    const dark = ThemeDecorationColor(ThemeColor('b'));
    final fixed = FixedDecorationColor(EditorColor.fromHex('#123456'));
    TestColorTheme theme(EditorColorScheme type) =>
        TestColorTheme({'a': '#ff0000', 'b': '#00ff00'}, type);

    test('is that of the theme, or the fixed one', () {
      DecorationOptions minimap(DecorationColor? color) =>
          ModelDecorationMinimapOptions(color: color, position: .inline);

      for (final type in EditorColorScheme.values) {
        expect(minimap(themed).getColor(theme(type)), EditorColor.red);
        expect(minimap(fixed).getColor(theme(type)), fixed.color);
        expect(minimap(null).getColor(theme(type)), isNull);
      }
      expect(minimap(themed).getColor(TestColorTheme()), isNull);
    });

    test('is another one in a dark theme if there is one', () {
      const options = ModelDecorationOverviewRulerOptions(
        color: themed,
        darkColor: dark,
      );

      // One object for all themes: it keeps no color of the last one.
      expect(
        [
          for (final type in EditorColorScheme.values)
            options.getColor(theme(type))?.formatHexA(),
        ],
        ['#00ff00ff', '#ff0000ff', '#00ff00ff', '#ff0000ff'],
      );
    });
  });
}
