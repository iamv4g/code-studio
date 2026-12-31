import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_impl.dart';
import 'package:donaco/src/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/bracket_pairs_tree.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_bracket_pairs.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../core/test_language_id_codec.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_text_model.dart';
import '../test_tokenization_support.dart';

// These are our own tests, for what the tests of upstream do not look at.
void main() {
  final store = ensureNoDisposablesAreLeakedInTestSuite();
  late TestLanguageConfigurationService languages;

  setUp(() {
    languages = store.add(TestLanguageConfigurationService());
    store.add(
      languages.register(
        'test',
        const LanguageConfiguration(
          brackets: [
            (open: '{', close: '}'),
            (open: '(', close: ')'),
            (open: 'begin', close: 'end'),
          ],
        ),
      ),
    );
  });

  TextModel create(
    String text, {
    String languageId = 'test',
    ILanguageIdCodec? codec,
  }) => store.add(
    createTextModel(
      text,
      languageId: languageId,
      languageConfigurationService: languages,
      languageIdCodec: codec,
    ),
  );

  List<String> textsIn(TextModel model, Range range) => [
    for (final pair
        in model.bracketPairs.getBracketPairsInRange(range).toList())
      '${pair.nestingLevel} ${model.getValueInRange(pair.range)}',
  ];

  group('The tree', () {
    test('is made with the first question, and tells of it once', () {
      final model = create('{()}');
      var changes = 0;
      store.add(model.bracketPairs.onDidChange.listen((_) => changes++));
      model
        ..applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: ' '),
        ])
        ..updateOptions(tabSize: 7);
      expect(changes, 0);
      expect(textsIn(model, model.fullModelRange), ['0 {()}', '1 ()']);
      expect(textsIn(model, model.fullModelRange), ['0 {()}', '1 ()']);
      expect(changes, 1);

      // An edit changes the content, which the listeners know already.
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 1), text: '{'),
      ]);
      expect(changes, 1);
      expect(textsIn(model, model.fullModelRange).last, '2 ()');

      model.updateOptions(tabSize: 3);
      expect(changes, 2);
      model.setLanguage('none');
      expect(changes, 3);
      expect(textsIn(model, model.fullModelRange), isEmpty);
    });

    // What touches a change is read again, as in upstream, also if it only ends
    // there. For this text the brackets would be the same without it.
    test('reads the line before changed tokens again', () {
      final support = _VerifyingTokenizationSupport();
      store.add(tokenizationRegistry.register('test', support));
      final model = create('a\n}\n}\n}');
      model.tokenization.forceTokenization(4);
      for (var line = 1; line <= 4; line++) {
        support.store!.setEndState(line, support.getInitialState());
      }
      final tree = BracketPairsTree(
        model,
        languages.getLanguageConfiguration,
        onDidChange: () {},
      );
      final range = model.fullModelRange;
      tree.getBracketsInRange(range, onlyColorizedBrackets: false).toList();
      expect(support.linesRead.toSet(), {1, 2, 3, 4});

      support.linesRead.clear();
      tree
        ..handleDidChangeTokens(
          const ModelTokensChangedEvent(
            semanticTokensApplied: false,
            ranges: [(fromLineNumber: 2, toLineNumber: 2)],
          ),
        )
        ..getBracketsInRange(range, onlyColorizedBrackets: false).toList();
      expect(support.linesRead.toSet(), {1, 2, 3});
    });

    test('is made again for a new configuration of its languages only', () {
      final model = create('{<>}');
      expect(textsIn(model, model.fullModelRange), ['0 {<>}']);
      var changes = 0;
      store
        ..add(model.bracketPairs.onDidChange.listen((_) => changes++))
        ..add(languages.register('other', const LanguageConfiguration()));
      expect(changes, 0);
      store.add(
        languages.register(
          'test',
          const LanguageConfiguration(brackets: [(open: '<', close: '>')]),
          priority: 1,
        ),
      );
      expect(changes, 1);
      expect(textsIn(model, model.fullModelRange), ['0 <>']);
    });

    // Upstream shows the inner ones sooner where the outer language has none, see
    // port/notes/model.md. The comparison gives it the rule of the port.
    for (final (name, outer) in const [
      ('has none', <CharacterPair>[]),
      ('has some', [(open: '(', close: ')')]),
    ]) {
      test('has inner brackets once all is tokenized, if the outer language '
          '$name', () {
        store
          ..add(
            languages.register('outer', LanguageConfiguration(brackets: outer)),
          )
          ..add(
            languages.register(
              'inner',
              const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
            ),
          );
        final codec = TestLanguageIdCodec();
        int metadata(String languageId) =>
            codec.encodeLanguageId(languageId).value | kBalancedBracketsMask;
        final [outerToken, innerToken] = [metadata('outer'), metadata('inner')];
        store.add(
          tokenizationRegistry.register(
            'outer',
            TestTokenizationSupport(
              (line, state) => (
                tokens: [
                  0,
                  outerToken,
                  if (line == '<{}>') ...[1, innerToken, 3, outerToken],
                ],
                endState: state,
              ),
            ),
          ),
        );
        final lines = List.filled(100, 'a' * 100)..[49] = '<{}>';
        final model = create(
          lines.join('\n'),
          languageId: 'outer',
          codec: codec,
        );
        final all = model.fullModelRange;
        void insertIn(int line) => model.applyEdits([
          SingleEditOperation(range: Range(line, 1, line, 1), text: 'x'),
        ]);
        expect(textsIn(model, all), isEmpty);
        insertIn(3);
        expect(textsIn(model, all), isEmpty);
        model.tokenization.forceTokenization(60);
        insertIn(70);
        expect(textsIn(model, all), isEmpty);

        model.tokenization.forceTokenization(100);
        expect(textsIn(model, all), ['0 {}']);
      });
    }

    test('takes the new brackets of each of its languages', () {
      final codec = TestLanguageIdCodec();
      int metadata(String languageId) =>
          codec.encodeLanguageId(languageId).value | kBalancedBracketsMask;
      store
        ..add(
          languages.register(
            'inner',
            const LanguageConfiguration(brackets: [(open: '[', close: ']')]),
          ),
        )
        ..add(
          tokenizationRegistry.register(
            'test',
            TestTokenizationSupport(
              (line, state) => (
                // The 7 characters in the middle are in the other language.
                tokens: [
                  0,
                  metadata('test'),
                  2,
                  metadata('inner'),
                  9,
                  metadata('test'),
                ],
                endState: state,
              ),
            ),
          ),
        );
      final model = create('é{[](<é>)}ü', codec: codec)
        ..tokenization.forceTokenization(1);
      // Both languages before and after their configuration changes.
      expect(textsIn(model, model.fullModelRange), ['0 {[](<é>)}', '1 []']);
      store.add(
        languages.register(
          'inner',
          const LanguageConfiguration(brackets: [(open: '(<', close: '>)')]),
          priority: 1,
        ),
      );
      expect(textsIn(model, model.fullModelRange), ['0 {[](<é>)}', '1 (<é>)']);
      store.add(
        languages.register(
          'test',
          const LanguageConfiguration(brackets: [(open: 'é', close: 'ü')]),
          priority: 1,
        ),
      );
      expect(textsIn(model, model.fullModelRange), [
        '0 é{[](<é>)}ü',
        '1 (<é>)',
      ]);
    });

    test('ignores strings as soon as all tokens are there', () {
      final codec = TestLanguageIdCodec();
      final other =
          codec.encodeLanguageId('test').value | kBalancedBracketsMask;
      final string = other | StandardTokenType.string.index << kTokenTypeOffset;
      final support = _BackgroundTokenizationSupport(
        TestTokenizationSupport(
          (line, state) => (
            tokens: [0, other, 1, string, line.length - 1, other],
            endState: state,
          ),
        ),
      );
      store.add(tokenizationRegistry.register('test', support));
      final model = create('({}{)', codec: codec);
      expect(textsIn(model, model.fullModelRange), hasLength(3));

      final brackets = model.bracketPairs;
      model.tokenization.forceTokenization(1);
      var changes = 0;
      store.add(brackets.onDidChange.listen((_) => changes++));
      support.store!.backgroundTokenizationFinished();
      expect(changes, 1);
      expect(textsIn(model, model.fullModelRange), ['0 ({}{)']);
      expect(brackets.getBracketsInRange(model.fullModelRange).toList(), [
        isA<BracketInfo>().having((it) => it.range.startColumn, 'start', 1),
        isA<BracketInfo>().having((it) => it.range.startColumn, 'start', 5),
      ]);

      // From now on new tokens are told too.
      model.tokenization.resetTokenization();
      expect(changes, 2);
    });

    test('has all brackets if it is not said that only colors matter', () {
      store.add(
        languages.register(
          'test',
          const LanguageConfiguration(
            colorizedBracketPairs: [(open: '(', close: ')')],
          ),
          priority: 1,
        ),
      );
      final model = create('{()}');
      Iterable<(int, int)> levels({bool? onlyColorizedBrackets}) =>
          (onlyColorizedBrackets == null
                  ? model.bracketPairs.getBracketsInRange(model.fullModelRange)
                  : model.bracketPairs.getBracketsInRange(
                      model.fullModelRange,
                      onlyColorizedBrackets: onlyColorizedBrackets,
                    ))
              .toList()
              .map((it) => (it.range.startColumn, it.nestingLevel));
      const all = [(1, 0), (2, 1), (3, 1), (4, 0)];
      expect(levels(), all);
      expect(levels(onlyColorizedBrackets: false), all);
      expect(levels(onlyColorizedBrackets: true), [(2, 0), (3, 0)]);
    });

    test('computes the smallest indentation only for those who ask', () {
      final model = create('  {\n  }');
      final brackets = model.bracketPairs;
      final range = model.fullModelRange;
      Object indentationOf(BracketPairInfo pair) =>
          (pair as BracketPairWithMinIndentationInfo)
              .minVisibleColumnIndentation;
      expect(
        brackets
            .getBracketPairsInRangeWithMinIndentation(range)
            .toList()
            .map(indentationOf),
        [2],
      );
      expect(
        brackets.getBracketPairsInRange(range).toList().map(indentationOf),
        [-1],
      );
    });

    test('is not searched on after someone has what they want', () {
      final model = create('a{()(())}b()c');
      final brackets = model.bracketPairs;
      final all = model.fullModelRange;
      void check(CallbackIterable<Object> items, int count) {
        expect(items.toList(), hasLength(count));
        for (var wanted = 1; wanted <= count; wanted++) {
          var calls = 0;
          items.iterate((_) => ++calls < wanted);
          expect(calls, wanted);
        }
      }

      check(brackets.getBracketsInRange(all), 10);
      check(brackets.getBracketPairsInRange(all), 5);
    });

    // As upstream, a closing bracket that closes nothing is not found.
    test('knows the last and the next bracket of each place', () {
      final model = create(' begin ) (x\n(  \nend }\n)) {{}');
      final brackets = model.bracketPairs;
      const ranges = [
        Range(1, 2, 1, 7),
        Range(1, 10, 1, 11),
        Range(2, 1, 2, 2),
        Range(3, 1, 3, 4),
        Range(4, 4, 4, 5),
        Range(4, 5, 4, 6),
        Range(4, 6, 4, 7),
      ];
      for (var line = 1; line <= model.lineCount; line++) {
        for (var column = 1; column <= model.getLineMaxColumn(line); column++) {
          final position = Position(line, column);
          expect(
            brackets.findPrevBracket(position)?.range,
            ranges
                .where((range) => range.startPosition.isBefore(position))
                .lastOrNull,
            reason: 'before $position',
          );
          expect(
            brackets.findNextBracket(position)?.range,
            ranges
                .where((range) => position.isBefore(range.endPosition))
                .firstOrNull,
            reason: 'after $position',
          );
        }
      }
    });

    test('finds the last bracket in any depth', () {
      final model = create('${'(' * 100}${')' * 100}');
      final brackets = model.bracketPairs;
      for (var i = 0; i < 200; i++) {
        final Position(:lineNumber, :column) = model.fullModelRange.endPosition;
        // The place before the first closing bracket
        final middle = Position(lineNumber, (column + 1) ~/ 2);
        expect(
          brackets.findPrevBracket(middle)?.range.endPosition,
          middle,
          reason: '${100 * (i + 1)} levels',
        );
        model.applyEdits([
          .new(range: const Range(1, 1, 1, 1), text: '(' * 100),
          .new(
            range: Range(lineNumber, column, lineNumber, column),
            text: ')' * 100,
          ),
        ]);
      }
    });

    test('finds an unmatched bracket in any depth', () {
      final model = create('${'(' * 100}}${')' * 100}');
      final brackets = model.bracketPairs;
      for (var i = 0; i < 200; i++) {
        expect(
          brackets.hasUnmatchedClosingBracketAfter(const Position(1, 1), '{'),
          isTrue,
          reason: '${100 * (i + 1)} levels',
        );
        final end = model.fullModelRange.endPosition;
        model.applyEdits([
          .new(range: const Range(1, 1, 1, 1), text: '(' * 100),
          .new(range: .fromPositions(end), text: ')' * 100),
        ]);
      }
    });

    test('leaves out what begins where the range ends, but for a pair', () {
      final model = create('()(a)');
      Iterable<int> columns(int end) => model.bracketPairs
          .getBracketsInRange(Range(1, 1, 1, end))
          .toList()
          .map((it) => it.range.startColumn);
      expect(columns(3), [1, 2]);
      expect(columns(4), [1, 2, 3]);
      // The text in the pair ends there.
      expect(columns(5), [1, 2, 3]);
      expect(columns(6), [1, 2, 3, 5]);
    });

    test('finds the pair at a place or around it together', () {
      const text = '({(())()})()\n[ (a] ( )\n) (( b';
      final model = create(text);
      final withoutTree = BracketPairsTextModelPart(
        create(text),
        languages,
        maxLengthForTree: 0,
      );
      addTearDown(withoutTree.dispose);
      for (final part in [model.bracketPairs, withoutTree]) {
        var count = 0;
        for (var line = 1; line <= 3; line++) {
          for (var i = 1; i <= model.getLineMaxColumn(line); i++) {
            final position = Position(line, i);
            final match = part.matchBracket(position);
            final pair = match ?? part.findEnclosingBrackets(position);
            expect(
              part.matchOrFindEnclosingBrackets(position),
              pair == null ? null : (pair: pair, isAtPosition: match != null),
              reason: '$position',
            );
            if (pair != null) count++;
          }
        }
        expect(count, greaterThan(15));
      }
      // Nothing is outside of the text, also not beside its last bracket.
      final closed = create('(a)').bracketPairs;
      for (final position in const [Position(1, 50), Position(9, 1)]) {
        expect(closed.matchBracket(position), isNull, reason: '$position');
      }
      expect(closed.matchBracket(const Position(1, 4)), isNotNull);
    });

    test('counts the equal brackets around a pair', () {
      final model = create('({(())()})()');
      expect(
        model.bracketPairs
            .getBracketPairsInRange(model.fullModelRange)
            .toList()
            .map((it) => (it.nestingLevel, it.nestingLevelOfEqualBracketType)),
        [(0, 0), (1, 0), (2, 1), (3, 2), (2, 1), (0, 0)],
      );
    });

    test('shows a wrong bracket in the last level', () {
      final model = create('${'(' * 100}}${')' * 100}');
      final brackets = model.bracketPairs;
      int count() =>
          brackets.getBracketsInRange(model.fullModelRange).toList().length;
      expect(count(), 201);
      model.applyEdits([
        .new(range: const Range(1, 1, 1, 1), text: '(' * 100),
        .new(range: const Range(1, 202, 1, 202), text: ')' * 100),
      ]);
      expect(count(), 401);
    });

    test('goes with its part, and nobody can ask a model that is gone', () {
      final model = create('{}');
      final part = BracketPairsTextModelPart(model, languages);
      final all = model.fullModelRange;
      expect(part.getBracketPairsInRange(all).toList(), hasLength(1));
      part.dispose();
      // Nothing tells the part of this edit, so that the tree of before would
      // still have the pair.
      model.setValue('  ');
      expect(part.getBracketPairsInRange(all).toList(), isEmpty);

      final brackets = model.bracketPairs;
      model.dispose();
      expect(
        () => brackets.findNextBracket(const Position(1, 1)),
        throwsA(anything),
      );
    });

    // The parser nests 150 brackets, but it takes whole parts of the tree of
    // before an edit.
    test('shows 200 levels, however many the edits have nested', () {
      final model = create('${'(' * 100}${')' * 100}');
      final brackets = model.bracketPairs;
      final counts = <(int, int)>[];
      for (var i = 0; i < 100; i++) {
        // It has to be asked, or the parser gets all edits at once.
        final all = model.fullModelRange;
        final middle = Position(1, all.endColumn ~/ 2 + 1);
        final pairs = brackets.getBracketPairsInRange(all).toList().length;
        counts.add((pairs, brackets.getBracketsInRange(all).toList().length));
        expect(
          brackets.matchBracket(middle),
          i < 2 ? isNotNull : isNull,
          reason: '${100 * (i + 1)} levels',
        );
        model.applyEdits([
          .new(range: const Range(1, 1, 1, 1), text: '(' * 100),
          .new(range: .fromPositions(all.endPosition), text: ')' * 100),
        ]);
      }
      expect(counts.take(3), [(100, 200), (200, 400), (201, 400)]);
      expect(counts.skip(3).toSet(), {(201, 400)});
    });

    test('shows what is behind levels that are too deep', () {
      final model = create('()');
      for (var i = 0; i < 4; i++) {
        // It has to be asked, or the parser gets all edits at once.
        final Range(:endColumn) = model.fullModelRange;
        expect(textsIn(model, model.fullModelRange).last, '0 ()');
        model.applyEdits([
          .new(range: const Range(1, 1, 1, 1), text: '(' * 100),
          .new(
            range: Range(1, endColumn - 2, 1, endColumn - 2),
            text: ')' * 100,
          ),
        ]);
      }
      final all = model.fullModelRange;
      expect(textsIn(model, all), hasLength(202));
      expect(textsIn(model, all).last, '0 ()');
      expect(
        model.bracketPairs.getBracketsInRange(all).toList(),
        hasLength(402),
      );
    });
  });

  test('The pairs around a place, with a tree and without one', () {
    const text = '{(begin () a) (}\n}{ end )';
    final model = create(text);
    final long = store.add(
      BracketPairsTextModelPart(model, languages, maxLengthForTree: 0),
    );
    const outer = (Range(1, 1, 1, 2), Range(1, 16, 1, 17));
    const inner = (Range(1, 2, 1, 3), Range(1, 13, 1, 14));
    const empty = (Range(1, 9, 1, 10), Range(1, 10, 1, 11));
    for (final (column, pairs) in const [
      (1, <(Range, Range)>[]),
      (2, [outer]),
      (3, [inner, outer]),
      (5, [inner, outer]),
      (10, [empty, inner, outer]),
      (13, [inner, outer]),
      (14, [outer]),
      (16, [outer]),
    ]) {
      for (final part in [model.bracketPairs, long]) {
        expect(
          part.getPairsAround(Position(1, column)),
          pairs,
          reason: '$column, ${part == long ? 'without' : 'with'} a tree',
        );
      }
    }
  });

  test('The pairs around a place without a tree', () {
    BracketPairsTextModelPart part(String text) => store.add(
      BracketPairsTextModelPart(create(text), languages, maxLengthForTree: 0),
    );
    // A bracket that closes nothing is only text.
    expect(part('((a } b) } )').getPairsAround(const Position(1, 3)), const [
      (Range(1, 2, 1, 3), Range(1, 8, 1, 9)),
      (Range(1, 1, 1, 2), Range(1, 12, 1, 13)),
    ]);
    // One bracket more would be looked at than the time is asked for.
    final far = part('(${'{}' * 50})');
    expect(far.getPairsAround(const Position(1, 2)), hasLength(1));
    // Less than zero, as the clock of a browser can stand still for a while.
    expect(
      far.getPairsAround(
        const Position(1, 2),
        const Duration(microseconds: -1),
      ),
      isEmpty,
    );
  });

  test('Pairs that cross are not both around a place', () {
    final model = create('{a (b} c)');
    final long = store.add(
      BracketPairsTextModelPart(model, languages, maxLengthForTree: 0),
    );
    const curly = (Range(1, 1, 1, 2), Range(1, 6, 1, 7));
    for (final part in [model.bracketPairs, long]) {
      expect(part.getPairsAround(const Position(1, 5)), [curly]);
    }
    expect(model.bracketPairs.getPairsAround(const Position(1, 8)), isEmpty);
    // The search line by line counts each kind of bracket alone, as upstream.
    expect(long.getPairsAround(const Position(1, 8)), const [
      (Range(1, 4, 1, 5), Range(1, 9, 1, 10)),
    ]);
  });

  group('A text that is too long for a tree', () {
    BracketPairsTextModelPart createLimited(TextModel model, [int max = 0]) =>
        store.add(
          BracketPairsTextModelPart(model, languages, maxLengthForTree: max),
        );

    test('has no pairs, but all searches', () {
      final model = create('{ a (\n) begin end } )');
      final brackets = createLimited(model);
      var changes = 0;
      store.add(brackets.onDidChange.listen((_) => changes++));
      final all = model.fullModelRange;
      expect(brackets.getBracketPairsInRange(all).toList(), isEmpty);
      expect(
        brackets.getBracketPairsInRangeWithMinIndentation(all).toList(),
        isEmpty,
      );
      expect(brackets.getBracketsInRange(all).toList(), isEmpty);
      expect(
        brackets.hasUnmatchedClosingBracketAfter(const Position(1, 1), '('),
        isFalse,
      );
      expect(changes, 0);

      const curly = (Range(1, 1, 1, 2), Range(2, 13, 2, 14));
      const round = (Range(1, 5, 1, 6), Range(2, 1, 2, 2));
      expect(brackets.matchBracket(const Position(1, 1)), curly);
      expect(brackets.matchBracket(const Position(1, 2)), curly);
      expect(brackets.matchBracket(const Position(1, 3)), isNull);
      expect(brackets.matchBracket(const Position(1, 6)), round);
      // The one at the position comes first.
      expect(brackets.matchBracket(const Position(2, 1)), (round.$2, round.$1));
      expect(brackets.matchBracket(const Position(2, 16)), isNull);
      expect(brackets.matchBracket(const Position(2, 9)), (
        const Range(2, 9, 2, 12),
        const Range(2, 3, 2, 8),
      ));

      expect(brackets.findEnclosingBrackets(const Position(1, 3)), (
        curly.$2,
        curly.$1,
      ));
      expect(brackets.findEnclosingBrackets(const Position(2, 14)), isNull);
      expect(
        brackets.findMatchingBracketUp('END', const Position(2, 9)),
        const Range(2, 3, 2, 8),
      );
      expect(brackets.findMatchingBracketUp('x', const Position(2, 9)), isNull);
      expect(brackets.findPrevBracket(const Position(1, 5))!.range, curly.$1);
      expect(brackets.findPrevBracket(const Position(1, 1)), isNull);
      final next = brackets.findNextBracket(const Position(1, 2))!;
      expect(next.range, round.$1);
      expect(next.bracketInfo.bracketText, '(');
      expect(brackets.findNextBracket(const Position(2, 16)), isNull);
    });

    test('says whether it has a tree, also before it hears of a change', () {
      final model = create('{}');
      final brackets = createLimited(model, 3);
      final heard = <bool>[];
      store
        ..add(
          model.onDidChangeContent.listen((_) => heard.add(brackets.hasTree)),
        )
        ..add(model.onDidChangeContent.listen(brackets.handleDidChangeContent));
      expect(brackets.hasTree, isFalse, reason: 'nobody has asked');
      brackets.matchBracket(const Position(1, 1));
      expect(brackets.hasTree, isTrue);
      for (final hasTree in [true, false]) {
        model.applyEdits(const [
          SingleEditOperation(range: Range(1, 1, 1, 1), text: ' '),
        ]);
        expect(brackets.hasTree, hasTree);
      }
      expect(heard, [true, false]);
    });

    test('loses its tree when it grows, and gets it back', () {
      final model = create('{}');
      final brackets = createLimited(model, 3);
      final changes = <int>[];
      store
        ..add(model.onDidChangeContent.listen(brackets.handleDidChangeContent))
        ..add(
          brackets.onDidChange.listen(
            (_) => changes.add(model.getValueLength()),
          ),
        );
      List<Object?> pairs() =>
          brackets.getBracketPairsInRange(model.fullModelRange).toList();
      expect(pairs(), hasLength(1));
      for (final (text, count) in [(' ', 1), (' ', 0), (' ', 0)]) {
        model.applyEdits([
          SingleEditOperation(range: const Range(1, 1, 1, 1), text: text),
        ]);
        expect(pairs(), hasLength(count));
      }
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 1, 1, 4), text: null),
      ]);
      expect(pairs(), hasLength(1));
      expect(changes, [2, 4, 2]);
    });

    test('has a tree up to five million characters', () {
      final model = create('{}${' ' * 4999998}');
      final range = model.fullModelRange;
      expect(textsIn(model, const Range(1, 1, 1, 2)), hasLength(1));
      model.applyEdits(const [
        SingleEditOperation(range: Range(1, 3, 1, 3), text: ' '),
      ]);
      expect(
        model.bracketPairs.getBracketPairsInRange(range).toList(),
        isEmpty,
      );
      expect(model.bracketPairs.matchBracket(const Position(1, 1)), isNotNull);
    });

    test('only counts the brackets of the same language, and no strings', () {
      store.add(
        languages.register(
          'inner',
          const LanguageConfiguration(brackets: [(open: '{', close: '}')]),
        ),
      );
      final codec = TestLanguageIdCodec();
      final outer = codec.encodeLanguageId('test').value;
      final inner = codec.encodeLanguageId('inner').value;
      final string = outer | StandardTokenType.string.index << kTokenTypeOffset;
      store.add(
        tokenizationRegistry.register(
          'test',
          TestTokenizationSupport(
            (line, state) => (
              tokens: [
                for (var i = 0; i < line.length; i++) ...[
                  i,
                  switch (i ~/ 2) {
                    0 || 3 => outer,
                    1 => inner,
                    _ => string,
                  },
                ],
              ],
              endState: state,
            ),
          ),
        ),
      );
      //                    outer, inner, string, outer
      final model = create(
        ' {'
        '}{'
        '}}'
        ' }',
        codec: codec,
      );
      model.tokenization.forceTokenization(1);
      final brackets = createLimited(model);
      const pair = (Range(1, 2, 1, 3), Range(1, 8, 1, 9));
      expect(brackets.matchBracket(const Position(1, 2)), pair);
      expect(brackets.matchBracket(const Position(1, 9)), (pair.$2, pair.$1));
      expect(brackets.matchBracket(const Position(1, 6)), isNull);
      // Between two languages it also looks at the token before.
      expect(brackets.matchBracket(const Position(1, 3)), pair);
      expect(brackets.findEnclosingBrackets(const Position(1, 5)), (
        pair.$2,
        pair.$1,
      ));
      expect(brackets.findNextBracket(const Position(1, 5))!.range, pair.$2);
      expect(
        brackets.findPrevBracket(const Position(1, 7))!.range,
        const Range(1, 4, 1, 5),
      );
    });

    // The expression for no brackets finds the empty text, which ends a search.
    test('is not searched in an empty part of a language without brackets', () {
      store.add(
        languages.register('inner', const LanguageConfiguration(brackets: [])),
      );
      final codec = TestLanguageIdCodec();
      final outer = codec.encodeLanguageId('test').value;
      final inner = codec.encodeLanguageId('inner').value;
      store.add(
        tokenizationRegistry.register(
          'test',
          TestTokenizationSupport(
            (_, state) => (tokens: [0, outer, 1, inner], endState: state),
          ),
        ),
      );
      final model = create('}a', codec: codec);
      model.tokenization.forceTokenization(1);
      final brackets = createLimited(model);
      expect(
        brackets.findPrevBracket(const Position(1, 2))?.range,
        const Range(1, 1, 1, 2),
      );
      expect(brackets.findPrevBracket(const Position(1, 3)), isNull);
    });

    group('matches a bracket beside a string', () {
      /// The characters below which [types] has an `s` are in a string.
      BracketPairsTextModelPart createWithStrings(String text, String types) {
        final codec = TestLanguageIdCodec();
        final code = codec.encodeLanguageId('test').value;
        final string =
            code | StandardTokenType.string.index << kTokenTypeOffset;
        store.add(
          tokenizationRegistry.register(
            'test',
            TestTokenizationSupport(
              (line, state) => (
                tokens: [
                  for (var i = 0; i < line.length; i++)
                    if (i == 0 || types[i] != types[i - 1]) ...[
                      i,
                      types[i] == 's' ? string : code,
                    ],
                ],
                endState: state,
              ),
            ),
          ),
        );
        final model = create(text, codec: codec);
        model.tokenization.forceTokenization(1);
        return createLimited(model);
      }

      test('that ends before it', () {
        final brackets = createWithStrings(
          'a{}', //
          's..',
        );
        expect(brackets.matchBracket(const Position(1, 2)), const (
          Range(1, 2, 1, 3),
          Range(1, 3, 1, 4),
        ));
      });

      test('that starts behind it', () {
        final brackets = createWithStrings(
          '{a}', //
          '.s.',
        );
        expect(brackets.matchBracket(const Position(1, 2)), const (
          Range(1, 1, 1, 2),
          Range(1, 3, 1, 4),
        ));
      });

      test('but none in the string', () {
        final brackets = createWithStrings(
          '{a}', //
          's..',
        );
        expect(brackets.matchBracket(const Position(1, 2)), isNull);
      });
    });

    /// Each line gets a single token. If it does not fit to the text after an
    /// edit, that is no error of the test.
    TextModel createWithOneToken(String text) {
      // The tokens say that they do not fit to the text.
      final previous = errorHandler.unexpectedErrorHandler;
      errorHandler.unexpectedErrorHandler = (_, _) {};
      addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
      final codec = TestLanguageIdCodec();
      final metadata =
          codec.encodeLanguageId('test').value | kBalancedBracketsMask;
      store.add(
        tokenizationRegistry.register(
          'test',
          TestTokenizationSupport(
            (_, state) => (tokens: [0, metadata], endState: state),
          ),
        ),
      );
      return create(text, codec: codec);
    }

    // As in upstream, the text is cut where the longest bracket at the position
    // would end, and a word that is cut there looks like a whole one.
    test('at a position is only searched for as far as one can reach', () {
      final model = create('beginning end');
      final brackets = createLimited(model);
      expect(brackets.matchBracket(const Position(1, 1)), const (
        Range(1, 1, 1, 6),
        Range(1, 11, 1, 14),
      ));
      expect(brackets.matchBracket(const Position(1, 2)), isNull);
      expect(brackets.matchBracket(const Position(1, 6)), isNull);
    });

    // The next two have a line whose tokens end before its text, until it is
    // tokenized again. The text behind them belongs to the last token.
    test('at a position is found also over the end of the tokens', () {
      final model = createWithOneToken('be\n\nend');
      final brackets = createLimited(model);
      model
        ..tokenization.forceTokenization(3)
        ..applyEdits(const [.new(range: Range(2, 1, 2, 1), text: 'gin')])
        ..applyEdits(const [.new(range: Range(1, 3, 2, 1), text: '')]);
      expect(model.getValue(), 'begin\nend');
      expect(model.tokenization.getLineTokens(1).getEndOffset(0), 2);
      expect(brackets.matchBracket(const Position(1, 1)), const (
        Range(1, 1, 1, 6),
        Range(2, 1, 2, 4),
      ));
    });

    test('is searched backwards also behind the last token', () {
      final model = createWithOneToken('ab\n\nc');
      final brackets = createLimited(model);
      model
        ..tokenization.forceTokenization(3)
        ..applyEdits(const [.new(range: Range(2, 1, 2, 1), text: '(')])
        ..applyEdits(const [.new(range: Range(1, 3, 2, 1), text: '')]);
      expect(model.getValue(), 'ab(\nc');
      expect(model.tokenization.getLineTokens(1).getEndOffset(0), 2);
      expect(
        brackets.findPrevBracket(const Position(1, 4))?.range,
        const Range(1, 3, 1, 4),
      );
      // From a line below, the search begins with the last token of the line.
      expect(
        brackets.findPrevBracket(const Position(2, 1))?.range,
        const Range(1, 3, 1, 4),
      );
    });

    test('is not searched for longer than allowed', () {
      final model = create('{\n${'()\n' * 1000}}');
      final brackets = createLimited(model);
      const start = Position(1, 1);
      final end = model.fullModelRange.endPosition;
      final beforeEnd = Position(end.lineNumber, 1);
      for (final duration in [null, const Duration(minutes: 1)]) {
        expect(brackets.matchBracket(start, duration), isNotNull);
        expect(brackets.matchBracket(end, duration), isNotNull);
        expect(
          brackets.findEnclosingBrackets(const Position(2, 1), duration),
          isNotNull,
        );
        expect(
          brackets.findMatchingBracketUp('}', beforeEnd, duration),
          const Range(1, 1, 1, 2),
        );
      }
      // This fails in Node, where a Stopwatch counts whole milliseconds and the
      // search ends before the first one. Chrome has a finer clock.
      expect(brackets.findMatchingBracketUp('}', beforeEnd, .zero), isNull);
      expect(brackets.matchBracket(start, .zero), isNull);
      expect(brackets.matchBracket(end, .zero), isNull);
      expect(
        brackets.findEnclosingBrackets(const Position(2, 1), .zero),
        isNull,
      );
      // It looks at the clock only once in a while.
      expect(brackets.matchBracket(const Position(2, 1), .zero), isNotNull);
    });
  });
}

/// Lets the test end the work in the background.
class _BackgroundTokenizationSupport(final ITokenizationSupport _support)
    implements ITokenizationSupport {
  IBackgroundTokenizationStore? store;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    this.store = store;
    return _IdleBackgroundTokenizer();
  }

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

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

/// Logs each line whose tokens are read: the model compares them with those of
/// the background, which are never the same here.
class _VerifyingTokenizationSupport extends TestTokenizationSupport {
  new()
    : super(
        (_, state) => (tokens: [0, 1 | kBalancedBracketsMask], endState: state),
      );

  IBackgroundTokenizationStore? store;
  final List<int> linesRead = [];

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => true;

  @override
  IBackgroundTokenizer createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) {
    this.store = store;
    return _IdleBackgroundTokenizer(linesRead.add);
  }
}

class _IdleBackgroundTokenizer([
  final void Function(int lineNumber)? _onMismatch,
]) implements IBackgroundTokenizer {
  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) {}

  @override
  void reportMismatchingTokens(int lineNumber) => _onMismatch?.call(lineNumber);

  @override
  void dispose() {}
}
