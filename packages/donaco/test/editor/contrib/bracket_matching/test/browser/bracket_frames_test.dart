import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/colorized_bracket_pairs_decoration_provider.dart'
    show themingRegistry;
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:donaco/src/editor/contrib/bracket_matching/browser/bracket_frames.dart'
    show findBracketFrames;
import 'package:test/test.dart';

import '../../../../../base/test/common/timers.dart';
import '../../../../../base/test/common/utils.dart';
import '../../../../../platform/theme/test/common/test_theme_service.dart';
import '../../../../test/browser/whole_editor.dart';
import '../../../../test/common/test_tokenization_support.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  const language = 'bracketFrames';
  late TestThemeService themes;
  late EditorServices services;

  /// The time of the test that runs.
  late TestTimers clock;
  final contribution = EditorContribution(
    (editor) => BracketFrames(editor, sinceMove: clock.stopwatch),
  );

  setUp(() {
    services = createTestServices(
      themes: themes = TestThemeService(),
      contributions: [contribution],
    );
    final registrations = [
      services.languages.registerLanguage(
        const LanguageExtensionPoint(id: language),
      ),
      services.languageConfigurations.register(
        language,
        const LanguageConfiguration(brackets: [(open: '(', close: ')')]),
      ),
    ];
    addTearDown(() {
      for (final registration in registrations) {
        registration.dispose();
      }
    });
  });

  /// The brackets with a frame, `1` for a bracket at a cursor and `0` around one.
  List<String> framesOf(CodeEditor editor, [ITextModel? text]) => [
    for (final decoration in (text ?? editor.text).getAllDecorations(
      ownerId: editor.id,
    ))
      if (decoration.options.className == 'bracket-match')
        '${decoration.range} ${decoration.options.overviewRuler == null ? 0 : 1}',
  ]..sort();
  String frame(int column, {required bool isAtCursor, int line = 1}) =>
      '${Range(line, column, line, column + 1)} ${isAtCursor ? 1 : 0}';

  /// The frames of a pair in the first line.
  List<String> pair(int open, int close, {bool isAtCursor = false}) => [
    frame(open, isAtCursor: isAtCursor),
    frame(close, isAtCursor: isAtCursor),
  ];

  /// With the focus, and with a tree of brackets.
  CodeEditor create(TestTimers timers, String text, {EditorOptions? options}) {
    final editor = createWholeEditor(
      text,
      services: services,
      options: options,
      language: language,
    )..viewModel.hasWidgetFocus = true;
    timers.elapse(50);
    return editor;
  }

  /// `(a (b) c) d`, where a cursor at 3 is in the first pair and one at 6 in the second.
  const text = '(a (b) c) d';

  test('has its place in an editor', () {
    final editor = createWholeEditor(text)..position = const Position(1, 3);
    expect(framesOf(editor), isEmpty);
    editor.viewModel.hasWidgetFocus = true;
    editor.getContribution(BracketFrames.contribution)!.update();
    expect(framesOf(editor), pair(1, 9));
  });

  test('waits for the focus', () {
    withTimers((timers) {
      clock = timers;
      final editor = createWholeEditor(
        text,
        services: services,
        language: language,
      );
      editor.position = const Position(1, 3);
      expect(timers.activeCount, 0);
      expect(editor.text.bracketPairs.hasTree, false, reason: 'nobody asked');
      editor.viewModel.hasWidgetFocus = true;
      expect(framesOf(editor), isEmpty);
      timers.elapse(49);
      expect(framesOf(editor), isEmpty);
      timers.elapse(1);
      expect(framesOf(editor), pair(1, 9));
      expect(timers.activeCount, 0, reason: 'at rest nothing runs');

      editor.viewModel.hasWidgetFocus = false;
      timers.elapse(50);
      expect(framesOf(editor), isEmpty);
      editor.position = const Position(1, 5);
      expect(timers.activeCount, 0);
    });
  });

  test('a move that comes alone shows them at once, a held key at its end', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, text);
      void moveTo(int column) => editor.position = Position(1, column);
      moveTo(3);
      expect(framesOf(editor), pair(1, 9));
      expect(timers.activeCount, 0, reason: 'a move alone needs no timer');
      timers.elapse(49);
      moveTo(5); // 49 ms after the last one
      expect(framesOf(editor), pair(1, 9));
      timers.elapse(49);
      moveTo(6);
      expect(framesOf(editor), pair(1, 9));
      timers.elapse(49);
      expect(framesOf(editor), pair(1, 9));
      timers.elapse(1);
      expect(framesOf(editor), pair(4, 6, isAtCursor: true));
      expect(timers.activeCount, 0);

      moveTo(12); // 50 ms after the last one
      expect(framesOf(editor), isEmpty);
      timers.elapse(50);
      moveTo(1);
      expect(framesOf(editor), pair(1, 9, isAtCursor: true));
      expect(timers.activeCount, 0);
    });
  });

  test('waits for a pause while the user types', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, 'a');
      editor.position = const Position(1, 2);
      timers.elapse(50);
      for (final letter in ['(', 'b', ')']) {
        editor.viewModel.type(letter, 'test');
        timers.elapse(30);
        expect(framesOf(editor), isEmpty);
      }
      expect(editor.text.getValue(), 'a(b)');
      timers.elapse(20);
      expect(framesOf(editor), pair(2, 4, isAtCursor: true));

      // A move right behind a letter waits too.
      editor.viewModel.type('c', 'test');
      editor.position = const Position(1, 3);
      expect(framesOf(editor), pair(2, 4, isAtCursor: true));
      timers.elapse(50);
      expect(framesOf(editor), pair(2, 4, isAtCursor: true));
      expect(timers.activeCount, 0);
    });
  });

  test('leaves the decorations as they are for the same pair', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(abc (d) e)');
      var count = 0;
      editor.position = const Position(1, 3);
      timers.elapse(50);
      editor.onDidChangeDecorations.listen((_) => count++);
      for (final column in [4, 5, 10, 3]) {
        editor.position = Position(1, column);
        timers.elapse(50);
      }
      expect(count, 0);
      expect(framesOf(editor), pair(1, 11));
      editor.position = const Position(1, 2);
      expect(count, 1);
      expect(framesOf(editor), pair(1, 11, isAtCursor: true));
    });
  });

  test('has them for each cursor without a selection, after a pause', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(a) (b) (c) (d d)');
      editor.selections = const [
        Selection(1, 15, 1, 15), // in the last pair
        Selection(1, 1, 1, 1),
        Selection(1, 6, 1, 7), // is not empty
        Selection(1, 16, 1, 16), // in the last pair too
      ];
      expect(framesOf(editor), pair(1, 3, isAtCursor: true));
      timers.elapse(50);
      expect(framesOf(editor), [
        frame(1, isAtCursor: true),
        frame(13, isAtCursor: false), // once
        frame(17, isAtCursor: false),
        frame(3, isAtCursor: true),
      ]);
      editor.selections = const [
        Selection(1, 14, 1, 14), // at a bracket of the last pair
        Selection(1, 15, 1, 15),
      ];
      timers.elapse(50);
      expect(framesOf(editor), pair(13, 17, isAtCursor: true));
      editor.selection = const Selection(1, 14, 1, 15);
      expect(framesOf(editor), isEmpty);
    });
  });

  test('has none with more than 100 cursors', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '()\n' * 101);
      List<Selection> cursors(int count) => [
        for (var i = 1; i <= count; i++) Selection(i, 1, i, 1),
      ];
      editor.selections = cursors(100);
      timers.elapse(50);
      expect(framesOf(editor), hasLength(200));
      editor.selections = cursors(101);
      timers.elapse(50);
      expect(framesOf(editor), isEmpty);
    });
  });

  test('follows its option', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(
        timers,
        '(abc)',
        options: EditorOptions(matchBrackets: .near),
      )..position = const Position(1, 3);
      void change(MatchBrackets value) {
        editor.updateOptions(EditorOptions(matchBrackets: value));
        timers.elapse(50);
      }

      expect(framesOf(editor), isEmpty);
      editor.position = const Position(1, 2);
      timers.elapse(50);
      expect(framesOf(editor), pair(1, 5, isAtCursor: true));

      change(.never);
      expect(framesOf(editor), isEmpty);
      editor.position = const Position(1, 1);
      editor.viewModel.type('a', 'test');
      expect(timers.activeCount, 0, reason: 'nothing listens');
      editor.position = const Position(1, 4);
      change(.always);
      expect(framesOf(editor), pair(2, 6));
      editor.position = const Position(1, 7);
      timers.elapse(50);
      expect(framesOf(editor), pair(2, 6, isAtCursor: true));
    });
  });

  test('goes along to another text, and to the end', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(abc)')..position = const Position(1, 1);
      final CodeEditor(text: one) = editor;
      expect(framesOf(editor), hasLength(2));
      final other = services.createText('x ()', language: language);
      addTearDown(other.dispose);
      editor.setText(other);
      expect(framesOf(editor, one), isEmpty);
      editor.viewModel.hasWidgetFocus = true;
      timers.elapse(50);
      expect(framesOf(editor), isEmpty);
      editor.position = const Position(1, 4);
      expect(framesOf(editor), pair(3, 4, isAtCursor: true));

      editor.position = const Position(1, 1);
      editor.setText(null);
      timers.elapse(50);
      editor.setText(one);
      editor.viewModel.hasWidgetFocus = true;
      editor.dispose();
      expect(timers.activeCount, 0);
    });
  });

  test('looks again when a language gets other brackets', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '([a])')..position = const Position(1, 3);
      expect(framesOf(editor), pair(1, 5));
      final registration = services.languageConfigurations.register(
        language,
        const LanguageConfiguration(brackets: [(open: '[', close: ']')]),
      );
      timers.elapse(50);
      expect(framesOf(editor), pair(2, 4, isAtCursor: true));
      registration.dispose();
      timers.elapse(50);
      expect(framesOf(editor), pair(1, 5));
      // It has the brackets of the editor itself.
      editor.text.setLanguage(kPlaintextLanguageId);
      timers.elapse(50);
      expect(framesOf(editor), pair(2, 4, isAtCursor: true));
    });
  });

  test('has a class for the text only while the theme has a color for it', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(abc)')..position = const Position(1, 1);

      /// The class for the text and whether it is in the overview ruler.
      Set<(String?, bool)> look() => {
        for (final decoration in editor.text.getAllDecorations(
          ownerId: editor.id,
        ))
          if (decoration.options case ModelDecorationOptions(
            className: 'bracket-match',
            :final description,
            :final inlineClassName,
            :final overviewRuler,
          ))
            (
              inlineClassName,
              switch (description) {
                'bracket-match-overview' when overviewRuler != null => true,
                'bracket-match-no-overview' when overviewRuler == null => false,
                _ => fail('$description, $overviewRuler'),
              },
            ),
      };

      /// With the cursor at a bracket and between the brackets.
      List<Set<(String?, bool)>> looks() => [
        for (final column in [1, 3])
          () {
            editor.position = Position(1, column);
            timers.elapse(50);
            return look();
          }(),
      ];
      const plain = [
        {(null, true)},
        {(null, false)},
      ];
      expect(looks(), plain);
      themes.setTheme(
        TestColorTheme(const {'editorBracketMatch.foreground': '#ff0000'}),
      );
      expect(editor.position, const Position(1, 3));
      expect(look(), {('bracket-match-inline', false)}, reason: 'at once');
      expect(framesOf(editor), pair(1, 5));
      expect(looks(), const [
        {('bracket-match-inline', true)},
        {('bracket-match-inline', false)},
      ]);
      expect(
        themingRegistry
            .createStyles(themes.colorTheme)['bracket-match-inline']
            ?.color,
        EditorColor.fromHex('#ff0000'),
      );
      themes.setTheme(TestColorTheme());
      expect(looks(), plain);
    });
  });

  test('follows the text around a cursor that stays', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(ab) (')..position = const Position(1, 2);
      expect(framesOf(editor), pair(1, 4, isAtCursor: true));
      editor.text.applyEdits([
        const .new(range: Range(1, 4, 1, 5), text: 'c'),
        const .new(range: Range(1, 7, 1, 7), text: ')'),
      ]);
      timers.elapse(49);
      expect(framesOf(editor), isNotEmpty);
      timers.elapse(1);
      expect(framesOf(editor), isEmpty);
    });
  });

  test('follows the tokens, which tell that a bracket is in a string', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(a ")" b)')
        ..position = const Position(1, 1);
      expect(framesOf(editor), pair(1, 5, isAtCursor: true));
      final code =
          services.languages.languageIdCodec.encodeLanguageId(language).value |
          kBalancedBracketsMask;
      final registration = tokenizationRegistry.register(
        language,
        TestTokenizationSupport(
          (String line, IState state) => (
            tokens: [
              0,
              code,
              3,
              code | StandardTokenType.string.index << kTokenTypeOffset,
              6,
              code,
            ],
            endState: state,
          ),
        ),
      );
      addTearDown(registration.dispose);
      editor.text.tokenization.forceTokenization(1);
      timers.elapse(1000);
      expect(framesOf(editor), pair(1, 9, isAtCursor: true));
      expect(timers.activeCount, 0);
    });
  });

  test('looks again when a listener moves the cursor meanwhile', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, 'x  (a) (b) (c)');
      var hasMoved = false;
      editor.onDidChangeDecorations.listen((_) {
        if (!hasMoved) {
          hasMoved = true;
          timers.elapse(50);
          editor.position = const Position(1, 13);
        }
      });
      editor.position = const Position(1, 5);
      expect(hasMoved, true);
      timers.elapse(50);
      expect(framesOf(editor), pair(12, 14, isAtCursor: true));
      editor.position = const Position(1, 1);
      expect(framesOf(editor), isEmpty);
    });
  });

  test('looks again when a listener moves it as the tree is made', () {
    withTimers((timers) {
      clock = timers;
      final editor = createWholeEditor(
        '(a) (b)',
        services: services,
        language: language,
      )..position = const Position(1, 1);
      timers.elapse(50);
      editor.text.bracketPairs.onDidChange.listen(
        (_) => editor.position = const Position(1, 6),
      );
      editor.viewModel.hasWidgetFocus = true;
      timers.elapse(100);
      expect(framesOf(editor), pair(5, 7, isAtCursor: true));
      expect(timers.activeCount, 0);
    });
  });

  test('shows no frame in a text that comes as the tree is made', () {
    withTimers((timers) {
      clock = timers;
      final editor = createWholeEditor(
        '(a)',
        services: services,
        language: language,
      )..position = const Position(1, 1);
      final other = services.createText('(b)', language: language);
      addTearDown(other.dispose);
      editor.text.bracketPairs.onDidChange.listen((_) => editor.setText(other));
      editor.viewModel.hasWidgetFocus = true;
      timers.elapse(50);
      expect(editor.text, other);
      expect(framesOf(editor), isEmpty);
      timers.elapse(50);
      expect(framesOf(editor), pair(1, 3, isAtCursor: true));
    });
  });

  test('leaves the decorations of another text alone', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(a) (b)');
      final CodeEditor(text: first) = editor;
      ITextModel? next;
      editor.onDidChangeDecorations.listen((_) {
        if (next case final text?) {
          next = null;
          editor.setText(text);
          editor.viewModel.hasWidgetFocus = true;
        }
      });
      // The ids begin anew after 52 texts.
      for (var i = 0; i < 60; i++) {
        final other = services.createText('(b)', language: language);
        addTearDown(other.dispose);
        final ids = other.deltaDecorations(const [], [
          for (var i = 0; i < 300; i++)
            ModelDeltaDecoration(
              range: const Range(1, 1, 1, 2),
              options: ModelDecorationOptions(description: 'other'),
            ),
        ]);
        editor
          ..setText(first)
          ..position = const Position(1, 1)
          ..viewModel.hasWidgetFocus = true;
        timers.elapse(50);
        next = other;
        editor.position = const Position(1, 6);
        timers.elapse(50);
        expect(editor.text, other);
        expect(framesOf(editor), pair(1, 3, isAtCursor: true));
        expect(framesOf(editor, first), isEmpty);
        editor.viewModel.hasWidgetFocus = false;
        timers.elapse(50);
        expect(framesOf(editor), isEmpty);
        expect(ids.map(other.getDecorationRange), everyElement(isNotNull));
      }
    });
  });

  test('all cursors together have one limit of time, the first one before', () {
    for (final findsEnclosing in [true, false]) {
      final clock = _Clock();
      final brackets = _Brackets(clock);
      const cursors = [
        Selection(3, 1, 3, 1),
        Selection(1, 1, 1, 1),
        Selection(2, 1, 2, 5), // is not empty
        Selection(4, 1, 4, 1),
        Selection(2, 1, 2, 1),
      ];
      final frames = findBracketFrames(
        brackets,
        cursors,
        findsEnclosing: findsEnclosing,
        stopwatch: clock,
      );
      expect(brackets.questions, const [(3, 20), (1, 11), (4, 2), (2, -7)]);
      expect(frames, {
        const Range(1, 1, 1, 2): true,
        const Range(1, 9, 1, 10): true,
      });
    }
  });

  test('a long search is not made again for the same cursors', () {
    // Each cursor is searched for in all of the text, as there is no pair around.
    final text = [
      '(a)',
      for (var i = 0; i < 170000; i++) 'a (b) c (d) e (f) g (h) i (j) k',
    ].join('\n');
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, text);
      expect(editor.text.bracketPairs.hasTree, false);
      editor.selections = const [
        Selection(1, 1, 1, 1),
        Selection(80000, 1, 80000, 1),
      ];
      timers.elapse(50);
      expect(framesOf(editor), pair(1, 3, isAtCursor: true));
      final frames = editor.getContribution(contribution)!;
      final times = [
        for (var i = 0; i < 5; i++)
          () {
            final stopwatch = Stopwatch()..start();
            frames.update();
            return stopwatch.elapsed;
          }(),
      ]..sort();
      expect(times.first, lessThan(const Duration(milliseconds: 15)));
      expect(framesOf(editor), pair(1, 3, isAtCursor: true));
    });
  });

  test('a text without a tree waits, and keeps its frames', () {
    withTimers((timers) {
      clock = timers;
      final editor = create(timers, '(a) (b)${' ' * 5000000}');
      expect(editor.text.bracketPairs.hasTree, false);
      timers.elapse(50);
      editor.position = const Position(1, 6);
      expect(framesOf(editor), pair(1, 3, isAtCursor: true));
      timers.elapse(50);
      expect(framesOf(editor), pair(5, 7, isAtCursor: true));
      editor.viewModel.hasWidgetFocus = false;
      timers.elapse(50);
      expect(framesOf(editor), isEmpty);
      editor.viewModel.hasWidgetFocus = true;
      timers.elapse(50);
      expect(framesOf(editor), pair(5, 7, isAtCursor: true));
      expect(timers.activeCount, 0);
    });
  });
}

/// Has one pair, and each question about a line takes 9 ms.
class _Brackets(final _Clock _clock) implements IBracketPairsTextModelPart {
  static const _pair = (Range(1, 1, 1, 2), Range(1, 9, 1, 10));

  final List<(int, int?)> questions = [];

  @override
  (Range, Range)? matchBracket(Position position, [Duration? maxDuration]) {
    questions.add((position.lineNumber, maxDuration?.inMilliseconds));
    _clock.elapsed += const Duration(milliseconds: 9);
    return _pair;
  }

  @override
  ({(Range, Range) pair, bool isAtPosition})? matchOrFindEnclosingBrackets(
    Position position, [
    Duration? maxDuration,
  ]) => (pair: matchBracket(position, maxDuration)!, isAtPosition: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clock() implements Stopwatch {
  @override
  Duration elapsed = .zero;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
