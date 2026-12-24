import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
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
