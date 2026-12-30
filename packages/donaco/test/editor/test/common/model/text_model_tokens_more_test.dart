import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model/text_model_tokens.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../comment_tokenizer.dart';
import '../core/test_language_id_codec.dart';
import '../test_text_model.dart';

const _kCode = CommentState(isOpen: false);
const _kComment = CommentState(isOpen: true);

// These are our own tests of textModelTokens.ts, for what the test of upstream
// does not look at.
void main() {
  ensureNoDisposablesAreLeakedInTestSuite();

  group('RangePriorityQueue', () {
    test('is a set of numbers for whoever uses it', () {
      final random = Random(1);
      for (var round = 0; round < 300; round++) {
        final queue = RangePriorityQueue();
        var numbers = <int>{};
        for (var step = 0; step < 40; step++) {
          final start = random.nextInt(40);
          final length = random.nextInt(random.nextBool() ? 3 : 10);
          switch (random.nextInt(3)) {
            case 0:
              queue.delete(start);
              numbers.remove(start);
            case 1:
              queue.addRange(OffsetRange(start, start + length));
              numbers.addAll([for (var i = 0; i < length; i++) start + i]);
            case _:
              final newLength = random.nextInt(5);
              queue.addRangeAndResize(start, start + length, newLength);
              // A range that is only touched becomes a part of the new one,
              // which makes no difference for the set.
              numbers = {
                for (final number in numbers)
                  if (number < start)
                    number
                  else if (number >= start + length)
                    number + newLength - length,
                for (var i = 0; i < newLength; i++) start + i,
              };
          }
          final sorted = numbers.toList()..sort();
          expect([
            for (final range in queue.ranges)
              for (var i = range.start; i < range.endExclusive; i++) i,
          ], sorted);
          expect(queue.min, sorted.firstOrNull);
          for (final (index, range) in queue.ranges.indexed) {
            expect(range.isEmpty, isFalse);
            if (index > 0) {
              expect(
                range.start,
                greaterThan(queue.ranges[index - 1].endExclusive),
              );
            }
          }
        }
      }
    });

    test('can be written', () {
      final queue = RangePriorityQueue()
        ..addRange(OffsetRange(5, 7))
        ..addRange(OffsetRange(1, 3));
      expect('$queue', '[1, 3) + [5, 7)');
    });
  });

  group('TrackingTokenizationStateStore', () {
    test('knows no state at first', () {
      final store = TrackingTokenizationStateStore(3);
      expect(store.getEndState(1), isNull);
      expect(store.firstInvalidEndStateLineNumber, 1);
      expect(store.firstInvalidEndStateLineNumberOrMax, 1);
      expect(store.allStatesValid, isFalse);
    });

    test('has all states valid once each is set', () {
      final store = TrackingTokenizationStateStore(3);
      for (var line = 1; line <= 3; line++) {
        expect(store.firstInvalidEndStateLineNumber, line);
        expect(store.setEndState(line, _kCode), isTrue);
      }
      expect(store.allStatesValid, isTrue);
      expect(store.firstInvalidEndStateLineNumber, isNull);
      expect(store.firstInvalidEndStateLineNumberOrMax, 0x1FFFFFFFFFFFFF);
    });

    test('invalidates the next line only if the state changes', () {
      final store = TrackingTokenizationStateStore(3);
      for (var line = 1; line <= 3; line++) {
        store.setEndState(line, _kCode);
      }
      expect(store.setEndState(1, _kCode.clone()), isFalse);
      expect(store.allStatesValid, isTrue);
      expect(store.setEndState(1, _kComment), isTrue);
      expect(store.getEndState(1), _kComment);
      expect(store.firstInvalidEndStateLineNumber, 2);
      expect(store.setEndState(3, _kComment), isTrue);
      expect(store.setEndState(2, _kCode), isFalse);
      expect(store.allStatesValid, isTrue);
    });

    test('keeps the last state of a change', () {
      final store = TrackingTokenizationStateStore(4);
      for (var line = 1; line <= 4; line++) {
        store.setEndState(line, line == 3 ? _kComment : _kCode);
      }
      List<IState?> states() => [
        for (var line = 1; line <= 7; line++) store.getEndState(line),
      ];

      store.acceptChange(2, 1, 1);
      expect(store.firstInvalidEndStateLineNumber, 2);
      expect(states(), [_kCode, _kCode, _kComment, _kCode, null, null, null]);

      store.acceptChange(3, 1, 3);
      expect(states(), [_kCode, _kCode, null, null, _kComment, _kCode, null]);

      store.acceptChange(1, 5, 2);
      expect(states(), [null, _kComment, _kCode, null, null, null, null]);

      store
        ..setEndState(1, _kCode)
        ..setEndState(2, _kComment);
      expect(store.allStatesValid, isTrue);
      // The text has three lines now, so that there is none after the third.
      store.setEndState(3, _kComment);
      expect(store.allStatesValid, isTrue);
    });

    test('invalidates a range', () {
      final store = TrackingTokenizationStateStore(5);
      for (var line = 1; line <= 5; line++) {
        store.setEndState(line, _kCode);
      }
      store.invalidateEndStateRange(LineRange(3, 5));
      expect(store.firstInvalidEndStateLineNumber, 3);
      store.setEndState(3, _kCode);
      expect(store.firstInvalidEndStateLineNumber, 4);
      store.setEndState(4, _kCode);
      expect(store.allStatesValid, isTrue);
    });
  });

  late List<Object> unexpected;
  late CommentTokenizer support;

  setUp(() {
    unexpected = [];
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (error, _) => unexpected.add(error);
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    support = CommentTokenizer();
  });

  TokenizerWithStateStore create(TextModel model) => TokenizerWithStateStore(
    model,
    support,
    support.getInitialState(),
    TestLanguageIdCodec(),
  );

  TextModel createModel(String text) {
    final model = createTextModel(text);
    addTearDown(model.dispose);
    return model;
  }

  /// The type of each token with its end.
  List<String> show(LineTokens tokens) => [
    for (var i = 0; i < tokens.count; i++)
      '${tokens.getEndOffset(i)} ${tokens.getStandardTokenType(i).name}',
  ];

  Map<int, List<int>> built(ContiguousMultilineTokensBuilder builder) => {
    for (final tokens in builder.finalize())
      for (
        var line = tokens.startLineNumber;
        line <= tokens.endLineNumber;
        line++
      )
        line: [
          for (final (index, value) in tokens.getLineTokens(line)!.indexed)
            if (index.isEven) value,
        ],
  };

  group('TokenizerWithStateStore', () {
    test('tokenizes only the lines that need it', () {
      final model = createModel('a/*b\nc\nd*/e\nf');
      final tokenizer = create(model);
      final builder = ContiguousMultilineTokensBuilder();

      expect(tokenizer.getStartState(1), isNotNull);
      expect(tokenizer.getStartState(2), isNull);
      tokenizer.updateTokensUntilLine(builder, 3);
      expect(support.takeLines(), ['a/*b', 'c', 'd*/e']);
      expect(built(builder), {
        1: [1, 4],
        2: [1],
        3: [3, 4],
      });
      expect(
        [
          for (var line = 1; line <= 4; line++)
            '${tokenizer.getStartState(line)}',
        ],
        ['code', 'comment', 'comment', 'code'],
      );
      tokenizer.updateTokensUntilLine(builder, 3);
      expect(support.takeLines(), isEmpty);

      expect(
        [
          for (var line = 1; line <= 4; line++)
            tokenizer.hasAccurateTokensForLine(line),
        ],
        [true, true, true, false],
      );
      tokenizer.updateTokensUntilLine(builder, 4);
      expect(tokenizer.hasAccurateTokensForLine(4), isTrue);
    });

    test('goes on after a change until a state is as before', () {
      final model = createModel('a\nb\nc\nd');
      final tokenizer = create(model)
        ..updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 4);
      support.takeLines();
      void edit(Range range, String text) {
        model.applyEdits([SingleEditOperation(range: range, text: text)]);
        tokenizer.store.acceptChange(
          range.startLineNumber,
          range.endLineNumber - range.startLineNumber + 1,
          '\n'.allMatches(text).length + 1,
        );
        tokenizer.updateTokensUntilLine(
          ContiguousMultilineTokensBuilder(),
          model.lineCount,
        );
      }

      edit(const Range(2, 1, 2, 1), 'x');
      expect(support.takeLines(), ['xb']);
      edit(const Range(2, 1, 2, 1), '/*');
      expect(support.takeLines(), ['/*xb', 'c', 'd']);
      edit(const Range(3, 1, 3, 1), '*/\n');
      expect(support.takeLines(), ['*/', 'c', 'd']);
    });

    test('says whether a line is cheap to tokenize', () {
      final long = 'a' * 2048;
      final model = createModel('a\n${'a' * 2047}\n$long\nb');
      final tokenizer = create(model);
      List<bool> cheap() => [
        for (var line = 1; line <= 4; line++) tokenizer.isCheapToTokenize(line),
      ];
      final builder = ContiguousMultilineTokensBuilder();
      expect(cheap(), [true, false, false, false]);
      tokenizer.updateTokensUntilLine(builder, 1);
      expect(cheap(), [true, true, false, false]);
      tokenizer.updateTokensUntilLine(builder, 2);
      expect(cheap(), [true, true, false, false]);
      tokenizer.updateTokensUntilLine(builder, 3);
      expect(cheap(), [true, true, true, true]);
    });

    test('says what an inserted character would be', () {
      final model = createModel('ab /*\nc');
      final tokenizer = create(model);
      String type(int line, int column, String character) => tokenizer
          .getTokenTypeIfInsertingCharacter(Position(line, column), character)
          .name;

      expect(type(2, 1, 'x'), 'other'); // The state is not known yet
      tokenizer.updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 2);
      support.takeLines();
      expect(type(1, 1, 'x'), 'other');
      expect(support.takeLines(), ['xab /*']);
      expect(type(1, 6, 'x'), 'comment');
      expect(type(1, 5, ' '), 'other');
      expect(support.takeLines(), ['ab /*x', 'ab / *']);
      expect(type(2, 2, 'x'), 'comment');
      expect(support.takeLines(), ['cx']);
    });

    test('tokenizes other lines at the place of a line', () {
      final model = createModel('/*\nb');
      final tokenizer = create(model);
      expect(tokenizer.tokenizeLinesAt(2, ['a']), isNull);
      tokenizer.updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 2);
      final lines = tokenizer.tokenizeLinesAt(2, ['a', 'b*/c', 'd'])!;
      expect(lines.map(show), [
        ['1 comment'],
        ['3 comment', '4 other'],
        ['1 other'],
      ]);
      expect(lines.map((tokens) => tokens.lineContent), ['a', 'b*/c', 'd']);
    });

    test('keeps the states from a tokenizer that changes them', () {
      final tokenizer = TokenizerWithStateStore(
        createModel('a\nb\nc'),
        _CountingTokenizer(),
        _Counter(0),
        TestLanguageIdCodec(),
      )..updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 3);
      expect(
        [
          for (var line = 1; line <= 4; line++)
            (tokenizer.getStartState(line)! as _Counter).count,
        ],
        [0, 1, 2, 3],
      );
    });

    test('gives a line one token when the tokenizer throws', () {
      final model = createModel('/*\nthrow\nc');
      final tokenizer = create(model);
      final builder = ContiguousMultilineTokensBuilder();
      tokenizer.updateTokensUntilLine(builder, 3);
      expect(unexpected, [isStateError]);
      expect(built(builder), {
        1: [2],
        2: [5],
        3: [1],
      });
      // The state goes on as it was.
      expect('${tokenizer.store.getEndState(3)}', 'comment');
      final tokens = builder.finalize().single.getLineTokens(2)!;
      expect(TokenMetadata(tokens[1]).languageId, const LanguageId(1));
      expect(TokenMetadata(tokens[1]).tokenType, StandardTokenType.other);
    });
  });

  group('tokenizeHeuristically', () {
    const text = 'a {/*\n  b {\n\n    c\n\n    d\n  e';

    test('does nothing for lines that are known', () {
      final tokenizer = create(createModel(text))
        ..updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 2);
      support.takeLines();
      final builder = ContiguousMultilineTokensBuilder();
      expect(tokenizer.tokenizeHeuristically(builder, 1, 3), isFalse);
      expect(support.takeLines(), isEmpty);
      expect(builder.finalize(), isEmpty);
    });

    test('tokenizes for good when the lines before are known', () {
      final tokenizer = create(createModel(text))
        ..updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 2);
      support.takeLines();
      final builder = ContiguousMultilineTokensBuilder();
      expect(tokenizer.tokenizeHeuristically(builder, 3, 4), isFalse);
      expect(support.takeLines(), ['', '    c']);
      expect(built(builder).keys, [3, 4]);
      expect(tokenizer.store.firstInvalidEndStateLineNumber, 5);
    });

    test('guesses the state from lines with less indentation', () {
      final tokenizer = create(createModel(text));
      final builder = ContiguousMultilineTokensBuilder();
      expect(tokenizer.tokenizeHeuristically(builder, 6, 7), isTrue);
      expect(support.takeLines(), [
        'a {/* without its end',
        '  b { without its end',
        '    d',
        '  e',
      ]);
      expect(built(builder).keys, [6, 7]);
      // None of it is kept.
      expect(tokenizer.store.firstInvalidEndStateLineNumber, 1);
      expect(tokenizer.getStartState(7), isNull);
    });
  });

  group('A budget', () {
    /// One that a line of the tokenizer costs so many microseconds.
    TokenizationBudget budgetFor(int microseconds) => TokenizationBudget(
      createWatch: () => _LineWatch(support, microseconds),
    );

    /// What the lines from [from] to [to] get within [budget].
    ({List<String> lines, bool isGuess, bool hasLeftOut}) refresh(
      TokenizerWithStateStore tokenizer,
      TokenizationBudget budget,
      int from,
      int to, {
      bool isLimited = true,
    }) {
      support.takeLines();
      late final bool isGuess;
      final builder = ContiguousMultilineTokensBuilder();
      budget.spend(
        () => isGuess = tokenizer.tokenizeHeuristically(
          builder,
          from,
          to,
          budget: budget,
        ),
        isLimited: isLimited,
      );
      final lines = support.takeLines();
      expect(
        built(builder).keys,
        hasLength(lines.where((it) => !it.endsWith('without its end')).length),
      );
      return (lines: lines, isGuess: isGuess, hasLeftOut: budget.hasLeftOut);
    }

    String numbered(int from, int to, [String before = '']) =>
        [for (var i = from; i <= to; i++) '$before$i'].join('\n');

    group('of time', () {
      late int now;
      late TokenizationBudget budget;

      setUp(() {
        now = 0;
        budget = TokenizationBudget(createWatch: () => _Clock(() => now));
      });

      /// How many of [count] lines with [length] characters there was time for, each of
      /// which takes [time] microseconds.
      int linesOf(int count, int length, int time, {bool isLimited = true}) {
        var result = 0;
        budget.spend(isLimited: isLimited, () {
          while (result < count && budget.allows(length)) {
            now += time;
            result++;
          }
        });
        return result;
      }

      /// Lets the budget know that such a line takes 130 microseconds.
      void learn() {
        for (var i = 0; i < 20; i++) {
          linesOf(10, 84, 130, isLimited: false);
        }
      }

      test('is a quarter of the time that passes, and 2 ms at most', () {
        learn();
        now += 8000;
        expect(linesOf(100, 84, 130), 15);
        expect(linesOf(100, 84, 130), 0);
        now += 4000;
        expect(linesOf(100, 84, 130), 8);
        now += 8000;
        expect(linesOf(100, 84, 130), 15);
      });

      test('waits 4 s at most after a pause of the machine', () {
        linesOf(1, 0, 3600000000);
        now += 3990000;
        expect(linesOf(1, 0, 1), 0);
        now += 60000;
        expect(linesOf(1, 0, 1), 1);
      });

      test('is not spent by a call without a limit', () {
        learn();
        now += 8000;
        expect(linesOf(100, 84, 130, isLimited: false), 100);
        expect(linesOf(100, 84, 130), 15);
      });

      test('has a debt after a line that took too much', () {
        // By its length there was time for it.
        expect(linesOf(1, 984, 3000), 1);
        now += 2000;
        expect(linesOf(1, 1, 1), 0);
        now += 4000;
        expect(linesOf(1, 1, 1), 1);
      });

      test(
        'learns at once that lines are slow, and not that they are fast',
        () {
          learn();
          linesOf(1, 84, 1980);
          // There is time for one more of these.
          now += 8000;
          expect(linesOf(99, 84, 100), 1);
          now += 8000;
          expect(linesOf(99, 84, 100), 1);
          now += 8000;
          expect(linesOf(99, 84, 100), 10);
        },
      );

      test('tries again after a while', () {
        expect(linesOf(1, 84, 20000), 1);
        var turns = 0;
        do {
          now += 16000;
          turns++;
        } while (linesOf(1, 84, 1) == 0 && turns < 1000);
        // Between 3 and 4 half-lives
        expect(turns * 16, inInclusiveRange(3000, 4000));
      });

      test('does not learn from a clock that is too coarse', () {
        budget = TokenizationBudget(
          createWatch: () => _Clock(() => now ~/ 1000 * 1000),
        );
        for (var i = 0; i < 1000; i++) {
          linesOf(3, 10, 52);
          now += 16667;
        }
        expect(linesOf(1, 20000, 40000), 0);
      });

      test('does not begin a very long line after a while either', () {
        expect(linesOf(1, 5000, 5000), 0);
        now += 60000000;
        expect(linesOf(1, 5000, 5000), 0);
        // It can learn that there is time for it.
        linesOf(1, 9984, 1000, isLimited: false);
        linesOf(1, 9984, 1000, isLimited: false);
        now += 60000000;
        expect(linesOf(1, 5000, 1000), 1);
      });

      test('knows a slow line after many fast ones', () {
        for (var i = 0; i < 20; i++) {
          linesOf(3, 84, 3);
        }
        expect(linesOf(1, 84, 30000), 1);
        now += 1000000;
        expect(linesOf(1, 84, 30000), 0);
      });

      test('knows a slow line between fast ones', () {
        for (final isLimited in [true, false]) {
          now += 60000000;
          budget.spend(isLimited: isLimited, () {
            for (var i = 0; i < 50 && budget.allows(84); i++) {
              now += i == 15 ? 30000 : 5;
            }
          });
          now += 100000;
          expect(linesOf(1, 84, 5), 0);
        }
      });

      test('counts a line of 2 ms as slow', () {
        budget.spend(isLimited: false, () {
          for (var i = 0; i < 50 && budget.allows(84); i++) {
            now += i == 15 ? 2000 : 5;
          }
        });
        expect(linesOf(1, 94, 5), 0);
      });

      test('looks at a line whatever a character costs', () {
        linesOf(1, 0, 60000);
        now += 300000;
        expect(linesOf(1, 1, 1), 0);
        budget.spend(() => expect(budget.allowsLook, isTrue));
      });

      test('learns nothing about lines from a search', () {
        budget.spend(() {
          now += 1000;
          budget.allows(10);
          now += 10;
        });
        now += 8000;
        expect(linesOf(30, 84, 1), 30);
        budget.spend(() => now += 1000);
        now += 8000;
        expect(linesOf(30, 84, 1), 30);
      });

      test('ends a search', () {
        var looks = 0;
        budget.spend(() {
          while (budget.allowsLook) {
            now += 100;
            looks++;
          }
        });
        expect(looks, 20);
        expect(budget.hasLeftOut, isTrue);
      });
    });

    test('ends in the middle of the lines, and the next call goes on', () {
      final tokenizer = create(createModel(numbered(1, 40)));
      final budget = budgetFor(300);
      final first = refresh(tokenizer, budget, 1, 40);
      expect(first.lines, ['1', '2', '3', '4', '5', '6', '7']);
      expect(first.isGuess, isFalse);
      expect(first.hasLeftOut, isTrue);
      expect(tokenizer.store.firstInvalidEndStateLineNumber, 8);

      // Nothing is left, and no time has passed.
      expect(refresh(tokenizer, budget, 1, 40).lines, isEmpty);
      expect(budget.hasLeftOut, isTrue);
      // After 60 ms there is all of it again, and no more. What a line costs is known now.
      support.calls += 200;
      expect(refresh(tokenizer, budget, 1, 40).lines, hasLength(6));
    });

    test('has what a slow line took too much missing in the next calls', () {
      final tokenizer = create(createModel(numbered(1, 40)));
      final budget = budgetFor(10000);
      expect(refresh(tokenizer, budget, 1, 40).lines, ['1']);
      support.calls +=
          3; // 30 ms, of which a quarter is less than the 8 that are missing
      expect(refresh(tokenizer, budget, 1, 40).lines, isEmpty);
      // It does not begin a line for which there cannot be time.
      support.calls += 30;
      expect(refresh(tokenizer, budget, 1, 40).lines, isEmpty);
      expect(budget.hasLeftOut, isTrue);
    });

    test('learns what a line costs from a call without a limit', () {
      final tokenizer = create(createModel(numbered(1, 40)));
      final budget = budgetFor(10000);
      final all = refresh(tokenizer, budget, 1, 3, isLimited: false);
      expect(all.lines, ['1', '2', '3']);
      expect(all.hasLeftOut, isFalse);
      expect(refresh(tokenizer, budget, 1, 40).lines, isEmpty);

      final other = create(createModel(numbered(1, 40)));
      final guessing = budgetFor(10000);
      expect(refresh(other, guessing, 5, 6, isLimited: false).isGuess, isTrue);
      expect(refresh(other, guessing, 20, 21).lines, isEmpty);
    });

    test('does not begin a very long line', () {
      final tokenizer = create(createModel('a\nb\n${'c' * 5000}\nd'));
      final budget = budgetFor(20);
      final result = refresh(tokenizer, budget, 1, 4);
      expect(result.lines, ['a', 'b']);
      expect(result.hasLeftOut, isTrue);
    });

    test('is not used up by lines that are known', () {
      final tokenizer = create(createModel(numbered(1, 40)))
        ..updateTokensUntilLine(ContiguousMultilineTokensBuilder(), 40);
      final budget = budgetFor(10000);
      expect(refresh(tokenizer, budget, 1, 40).hasLeftOut, isFalse);
    });

    test('is not spent twice on a line with a guess', () {
      final tokenizer = create(createModel('/*\n${numbered(2, 90)}'));
      final budget = budgetFor(1);
      List<String> lines(int from, int to) =>
          refresh(tokenizer, budget, from, to).lines;
      expect(lines(50, 53), ['50', '51', '52', '53']);
      expect(lines(50, 53), isEmpty);
      expect(lines(51, 52), isEmpty);
      expect(lines(51, 55), ['54', '55']); // down
      expect(lines(48, 51), ['48', '49']); // up
      expect(lines(56, 57), ['56', '57']); // right below
      expect(lines(46, 47), ['46', '47']); // right above
      expect(lines(46, 57), isEmpty);
      expect(lines(45, 58), hasLength(14)); // on both sides
      expect(lines(70, 71), ['70', '71']); // elsewhere
      expect(lines(57, 58), ['57', '58']);

      expect(lines(60, 61), ['60', '61']); // not right below
      expect(lines(57, 58), ['57', '58']); // not right above
      expect(lines(56, 58), ['56']); // up to the same end

      tokenizer.forgetGuesses();
      expect(lines(57, 58), ['57', '58']);
      expect(refresh(tokenizer, budget, 20, 22, isLimited: false).lines, [
        '20',
        '21',
        '22',
      ]);
      expect(lines(21, 23), ['23']);
      expect(tokenizer.store.firstInvalidEndStateLineNumber, 1);
    });

    test('goes on with the state of the guess', () {
      final model = createModel('a\n b /*\n c\n d\n e');
      final tokenizer = create(model);
      final budget = budgetFor(1);
      final builder = ContiguousMultilineTokensBuilder();
      for (final (from, to) in [(2, 3), (3, 5)]) {
        budget.spend(
          () => tokenizer.tokenizeHeuristically(
            builder,
            from,
            to,
            budget: budget,
          ),
        );
      }
      // Alone line 4 would not know of the comment.
      final tokens = builder.finalize();
      expect(tokens.map((it) => it.startLineNumber), [2]);
      expect(
        TokenMetadata(tokens.single.getLineTokens(5)![1]).tokenType,
        StandardTokenType.comment,
      );
    });

    test('keeps the part of a guess for which there was time', () {
      final tokenizer = create(createModel(numbered(1, 90)));
      final budget = budgetFor(300);
      expect(refresh(tokenizer, budget, 50, 80).lines, hasLength(7));
      support.calls += 200;
      expect(refresh(tokenizer, budget, 50, 80).lines.first, '57');
      support.calls += 200;
      // Above it the new lines do not reach the old ones.
      final above = refresh(tokenizer, budget, 40, 60).lines;
      expect(above.first, '40');
      expect(above, hasLength(6));
      support.calls += 200;
      expect(refresh(tokenizer, budget, 40, 60).lines.first, '46');
    });

    test('looks only at some of the lines for the state of a guess', () {
      // No line is without indentation.
      final model = createModel(numbered(1, 3000, '  '));
      expect(findLikelyRelevantLines(model, 3000).likelyRelevantLines, isEmpty);
      final asked = _IndentationCounter(List.filled(3000, 3));
      final budget = budgetFor(1);
      budget.spend(() => findLikelyRelevantLines(asked, 2900, null, budget));
      expect(asked.asked.last, 1900);
      expect(budget.hasLeftOut, isTrue);
      budget.spend(() => findLikelyRelevantLines(asked, 1001, null, budget));
      expect(asked.asked.last, 1);
      expect(budget.hasLeftOut, isFalse);
      asked.asked.clear();
      var now = 0;
      final slow = TokenizationBudget(
        createWatch: () => _Clock(() => now += 100),
      );
      slow.spend(() => findLikelyRelevantLines(asked, 2900, null, slow));
      expect(asked.asked.length, lessThan(30));
      expect(slow.hasLeftOut, isTrue);
      asked.asked.clear();
      findLikelyRelevantLines(asked, 2900);
      expect(asked.asked.last, 1);
    });

    test('knows which lines of a guess are missing', () {
      final tokenizer = create(createModel(numbered(1, 90)));
      final budget = budgetFor(300);
      expect(refresh(tokenizer, budget, 60, 62).lines, ['60', '61', '62']);
      support.calls += 200;
      // Line 59 is right above those that are there.
      final above = refresh(tokenizer, budget, 53, 60);
      expect(above.lines, ['53', '54', '55', '56', '57', '58']);
      expect(above.hasLeftOut, isTrue);
      // Without time for a line elsewhere it does not forget them.
      expect(refresh(tokenizer, budget, 80, 81).lines, isEmpty);
      support.calls += 200;
      expect(refresh(tokenizer, budget, 53, 60).lines, ['59', '60']);
    });

    test(
      'has left something out as long as a guess comes from a short way',
      () {
        final tokenizer = create(createModel('/*\n${numbered(2, 1500, '  ')}'));
        final budget = budgetFor(1);
        bool hasLeftOut(int from, int to) =>
            refresh(tokenizer, budget, from, to).hasLeftOut;
        expect(hasLeftOut(900, 905), isFalse);
        expect(hasLeftOut(1400, 1405), isTrue);
        expect(hasLeftOut(1401, 1404), isTrue); // nothing new
        expect(hasLeftOut(1402, 1408), isTrue); // down
        expect(hasLeftOut(1398, 1404), isTrue); // up
        expect(hasLeftOut(1399, 1404), isTrue);
        refresh(tokenizer, budget, 1398, 1408, isLimited: false);
        expect(hasLeftOut(1398, 1408), isFalse);
        expect(hasLeftOut(1400, 1410), isFalse);
        // Elsewhere it is one from a short way again, also right above other lines.
        expect(hasLeftOut(1300, 1305), isTrue);
      },
    );

    test(
      'has left something out when lines above a guess end in another state',
      () {
        final tokenizer = create(
          createModel('${numbered(1, 9)}\n/*\n${numbered(11, 20)}'),
        );
        final budget = budgetFor(1);
        bool hasLeftOut(int from, int to) =>
            refresh(tokenizer, budget, from, to).hasLeftOut;
        expect(hasLeftOut(13, 15), isFalse);
        expect(hasLeftOut(12, 14), isFalse);
        expect(hasLeftOut(9, 12), isTrue);
        expect(hasLeftOut(9, 12), isTrue);
        refresh(tokenizer, budget, 9, 15, isLimited: false);
        expect(hasLeftOut(9, 15), isFalse);
        expect(hasLeftOut(8, 14), isFalse);
      },
    );

    test('can have no time for the state of a guess', () {
      final model = createModel(
        '${[for (var i = 0; i < 40; i++) '${' ' * i}$i'].join('\n')}\n',
      );
      final tokenizer = create(model);
      final budget = budgetFor(300);
      final result = refresh(tokenizer, budget, 39, 40);
      expect(result.lines, hasLength(7));
      expect(result.hasLeftOut, isTrue);
      expect(result.isGuess, isTrue);
    });
  });

  group('findLikelyRelevantLines', () {
    const text = 'a\n\n  b\n    c\n  \n    d\n      e\nf';

    test('goes up to a line without indentation', () {
      final model = createModel(text);
      List<String> relevant(int line) =>
          findLikelyRelevantLines(model, line).likelyRelevantLines;
      expect(relevant(7), ['a', '  b', '    d']);
      expect(relevant(6), ['a', '  b']);
      expect(relevant(4), ['a', '  b']);
      expect(relevant(3), ['a']);
      expect(relevant(8), isEmpty);
      expect(relevant(1), isEmpty);
      expect(relevant(5), isEmpty);
      expect(findLikelyRelevantLines(model, 7).initialState, isNull);
    });

    test('sees an indentation of one', () {
      final model = createModel('a\n b');
      expect(findLikelyRelevantLines(model, 2).likelyRelevantLines, ['a']);
    });

    test('does not look at the lines above one without indentation', () {
      final model = _IndentationCounter([1, 1, 1, 1, 3, 3]);
      expect(findLikelyRelevantLines(model, 4).likelyRelevantLines, isEmpty);
      expect(model.asked, [4]);
      model.asked.clear();
      expect(findLikelyRelevantLines(model, 6).likelyRelevantLines, ['4']);
      expect(model.asked, [6, 5, 4]);
    });

    test('stops at a line whose state is known', () {
      final model = createModel(text);
      final tokenizer = create(model);
      final first = findLikelyRelevantLines(model, 7, tokenizer);
      expect(first.likelyRelevantLines, ['a', '  b', '    d']);
      expect(first.initialState, same(tokenizer.getStartState(1)));

      tokenizer.store.setEndState(2, _kComment);
      final second = findLikelyRelevantLines(model, 7, tokenizer);
      expect(second.likelyRelevantLines, ['  b', '    d']);
      expect(second.initialState, _kComment);
    });
  });

  group('DefaultBackgroundTokenizer', () {
    late List<void Function(Duration)?> idle;
    late List<void Function()?> timeouts;
    late _Store store;

    setUp(() {
      idle = [];
      timeouts = [];
      store = _Store();
      final (previousIdle, previousTimeout) = (runWhenGlobalIdle, setTimeout0);
      addTearDown(() {
        runWhenGlobalIdle = previousIdle;
        setTimeout0 = previousTimeout;
      });
      runWhenGlobalIdle = (callback) {
        final index = idle.length;
        idle.add(callback);
        return _Cancel(() => idle[index] = null);
      };
      setTimeout0 = (callback) {
        final index = timeouts.length;
        timeouts.add(callback);
        return _Cancel(() => timeouts[index] = null);
      };
    });

    /// For its watches each line takes some [microseconds].
    DefaultBackgroundTokenizer background(
      TextModel model, {
      int microseconds = 100,
    }) => DefaultBackgroundTokenizer(
      create(model),
      store,
      createWatch: () => _LineWatch(support, microseconds),
    );

    /// A text that takes three milliseconds.
    final slow = List.filled(30, 'a').join('\n');

    test('waits until the text model is attached to an editor', () {
      final model = createModel('a\nb');
      final tokenizer = background(model)..handleChanges();
      expect(idle, isEmpty);

      final view = model.onBeforeAttached();
      tokenizer
        ..handleChanges()
        ..handleChanges();
      expect(idle, hasLength(1));
      idle.single!(const Duration(seconds: 100));
      expect(support.takeLines(), ['a', 'b']);
      expect(store.log, ['tokens 1-2', 'finished']);
      expect(timeouts, isEmpty);

      tokenizer.handleChanges();
      expect(idle, hasLength(1));
      model.onBeforeDetached(view);
    });

    test('stops when the text model is detached, and goes on later', () {
      final model = createModel('a\nb');
      var view = model.onBeforeAttached();
      final tokenizer = background(model)..handleChanges();
      model.onBeforeDetached(view);
      idle.single!(const Duration(seconds: 100));
      expect(store.log, isEmpty);

      view = model.onBeforeAttached();
      tokenizer.handleChanges();
      idle[1]!(const Duration(seconds: 100));
      expect(store.log, ['tokens 1-2', 'finished']);
      model.onBeforeDetached(view);
    });

    test('yields after a millisecond while there is time', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      background(model).handleChanges();
      idle.single!(const Duration(seconds: 1000));
      expect((idle.length, timeouts.length), (1, 1));
      timeouts[0]!();
      expect((idle.length, timeouts.length), (1, 2));
      timeouts[1]!();
      expect((idle.length, timeouts.length), (1, 2));
      expect(store.log, [
        'tokens 1-11',
        'tokens 12-22',
        'tokens 23-30',
        'finished',
      ]);
      model.onBeforeDetached(view);
    });

    test('waits for the next idle time when its time is over', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      background(model).handleChanges();
      idle[0]!(const Duration(microseconds: 1101));
      expect((idle.length, timeouts.length), (1, 1));
      timeouts[0]!();
      expect(store.log, ['tokens 1-11', 'tokens 12-22']);
      expect((idle.length, timeouts.length), (2, 1));
      idle[1]!(.zero);
      expect(store.log, hasLength(4));
      expect((idle.length, timeouts.length), (2, 1));
      model.onBeforeDetached(view);
    });

    test('has no time left when it is over to the microsecond', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      background(model).handleChanges();
      idle[0]!(const Duration(microseconds: 1100));
      expect((idle.length, timeouts.length), (2, 0));
      model.onBeforeDetached(view);
    });

    test('ends a step after more than a millisecond', () {
      final model = createModel('a\nb\nc');
      final view = model.onBeforeAttached();
      background(model, microseconds: 1001).handleChanges();
      idle[0]!(.zero);
      expect(support.takeLines(), ['a']);
      background(model, microseconds: 1000).handleChanges();
      idle.last!(.zero);
      expect(support.takeLines(), ['a', 'b']);
      model.onBeforeDetached(view);
    });

    test('does not begin twice', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      final tokenizer = background(model)..handleChanges();
      idle.single!(const Duration(seconds: 1000));
      tokenizer.handleChanges();
      expect((idle.length, timeouts.length), (1, 1));
      model.onBeforeDetached(view);
    });

    test('does nothing after dispose', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      final waiting = background(model)..handleChanges();
      waiting.dispose();
      expect(idle, [null]);

      final working = background(model)..handleChanges();
      idle.last!(const Duration(seconds: 1000));
      working.dispose();
      expect(timeouts, [null]);
      working.handleChanges();
      expect(idle, hasLength(2));

      store.log.clear();
      final disposing = background(model)..handleChanges();
      store.onTokens = disposing.dispose;
      idle.last!(const Duration(seconds: 1000));
      expect(store.log, hasLength(1));
      expect((idle.length, timeouts.length), (3, 1));
      disposing.checkFinished();
      expect(store.log, hasLength(1));
      model.onBeforeDetached(view);
    });

    test('goes on once when a listener changes the text', () {
      final model = createModel(slow);
      final view = model.onBeforeAttached();
      final tokenizer = background(model);
      tokenizer.handleChanges();
      store.onTokens = tokenizer.handleChanges;
      idle.single!(const Duration(seconds: 1000));
      expect((idle.length, timeouts.length), (2, 0));
      model.onBeforeDetached(view);
    });

    test('tokenizes lines again on request', () {
      final model = createModel('a\nb\nc\nd');
      final view = model.onBeforeAttached();
      final tokenizer = background(model)..handleChanges();
      idle.last!(const Duration(seconds: 1000));
      support.takeLines();
      tokenizer
        ..requestTokens(2, 4)
        ..reportMismatchingTokens(1)
        ..handleChanges();
      idle.last!(const Duration(seconds: 1000));
      expect(support.takeLines(), ['b', 'c']);
      model.onBeforeDetached(view);
    });
  });
}

/// Counts the time by the lines that were tokenized.
class _LineWatch(final CommentTokenizer _tokenizer, final int _microseconds)
    implements Stopwatch {
  late final int _start = _tokenizer.calls;

  @override
  void start() => _start;

  @override
  int get elapsedMicroseconds => (_tokenizer.calls - _start) * _microseconds;

  @override
  Duration get elapsed => Duration(microseconds: elapsedMicroseconds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Has only the indentation of its lines, and knows which it was asked for. The
/// text of a line is its number.
class _IndentationCounter(final List<int> _columns) implements ITextModel {
  final List<int> asked = [];

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    asked.add(lineNumber);
    return _columns[lineNumber - 1];
  }

  @override
  String getLineContent(int lineNumber) => '$lineNumber';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A state that its tokenizer changes in place: how many lines there were.
class _Counter(var int count) implements IState {
  @override
  IState clone() => _Counter(count);

  @override
  bool equals(IState other) => other is _Counter && count == other.count;
}

class _CountingTokenizer extends CommentTokenizer {
  @override
  IState getInitialState() => _Counter(0);

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    (state as _Counter).count++;
    return EncodedTokenizationResult(.fromList([0, 1]), const [], state);
  }
}

class _Cancel(final void Function() _cancel) implements IDisposable {
  @override
  void dispose() => _cancel();
}

class _Store implements IBackgroundTokenizationStore {
  final List<String> log = [];
  void Function()? onTokens;

  @override
  void setTokens(List<ContiguousMultilineTokens> tokens) {
    log.addAll([
      for (final part in tokens)
        'tokens ${part.startLineNumber}-${part.endLineNumber}',
    ]);
    onTokens?.call();
  }

  @override
  void backgroundTokenizationFinished() => log.add('finished');

  @override
  void setEndState(int lineNumber, IState state) => fail('No other thread');

  @override
  void setFontInfo(FontTokensUpdate changes) => fail('No fonts');
}

class _Clock(final int Function() _now) implements Stopwatch {
  @override
  void start() {}

  @override
  int get elapsedMicroseconds => _now();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
