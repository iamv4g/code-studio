import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';

import '../scenario.dart';

/// Covers the queue of invalid lines of `textModelTokens.ts`.
///
/// It adds no empty range, which upstream keeps and the port drops.
class RangePriorityQueueScenario extends Scenario {
  const RangePriorityQueueScenario();

  @override
  String get name => 'rangePriorityQueue';

  @override
  Object? generate(Rng rng) => [
    for (var i = 1 + rng.below(14); i > 0; i--)
      [rng.below(3), rng.below(24) - 4, rng.below(6), rng.below(5)],
  ];

  @override
  Object? run(Object? input) {
    final queue = RangePriorityQueue();
    return [
      for (final operation in input! as List<Object?>)
        if ((operation! as List<Object?>).cast<int>() case [
          final kind,
          final start,
          final length,
          final newLength,
        ])
          () {
            switch (kind) {
              case 0:
                queue.delete(start);
              case 1:
                queue.addRange(OffsetRange(start, start + length));
              case 2:
                queue.addRangeAndResize(start, start + length, newLength);
            }
            return ['$queue', queue.min];
          }(),
    ];
  }
}

/// The state after a line: whether a comment is open, and how many there were.
class CommentState(final bool isOpen, final int count) implements IState {
  @override
  IState clone() => CommentState(isOpen, count);

  @override
  bool equals(IState other) =>
      other is CommentState && other.isOpen == isOpen && other.count == count;

  @override
  String toString() => '$isOpen $count';
}

/// Covers the states of the lines of `textModelTokens.ts`.
class TokenizationStatesScenario extends Scenario {
  const TokenizationStatesScenario();

  @override
  String get name => 'tokenizationStates';

  @override
  Object? generate(Rng rng) => {
    'lineCount': 1 + rng.below(8),
    'operations': [
      for (var i = 1 + rng.below(20); i > 0; i--)
        [rng.below(8), 1 + rng.below(9), 1 + rng.below(4), 1 + rng.below(4)],
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    var lineCount = input['lineCount']! as int;
    final store = TrackingTokenizationStateStore(lineCount);
    final results = <Object?>[];
    for (final operation in input['operations']! as List<Object?>) {
      final [kind, start, wanted, newLength] = (operation! as List<Object?>)
          .cast<int>();
      final line = math.min(start, lineCount);
      final length = math.min(wanted, lineCount + 1 - line);
      Object? result;
      switch (kind) {
        case 0:
          store.acceptChange(line, length, newLength);
          lineCount += newLength - length;
        case 1:
          store.invalidateEndStateRange(LineRange(line, line + length));
        case 2:
          result = store.setEndState(line, CommentState(length.isEven, 0));
        default:
          if (store.firstInvalidEndStateLineNumber case final next?) {
            result = store.setEndState(next, CommentState(newLength.isEven, 0));
          }
      }
      results.add([
        result,
        store.firstInvalidEndStateLineNumber,
        store.firstInvalidEndStateLineNumberOrMax,
        store.allStatesValid,
        [
          for (var i = 1; i <= lineCount + 2; i++)
            (store.getEndState(i) as CommentState?)?.isOpen,
        ],
      ]);
    }
    return results;
  }
}

/// Knows the comments between two signs, and fails for a line with `!`. A
/// comment is of the language [_inner], all else of [_outer].
class CommentTokenizer(
  final List<Object?> _log, {
  final int _outer = 1,
  final int _inner = 1,
}) implements ITokenizationSupport {
  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;

  @override
  IState getInitialState() => CommentState(false, 0);

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    _log.add([line, hasEol, '$state']);
    if (line.contains('!')) {
      throw StateError('!');
    }
    var CommentState(:isOpen, :count) = state as CommentState;
    int metadata() => isOpen ? 1 << 8 | _inner : _outer;
    final tokens = [0, metadata()];
    for (var i = 0; i < line.length; i++) {
      if (line[i] == (isOpen ? ')' : '(')) {
        isOpen = !isOpen;
        count = (count + 1) % 4;
        tokens
          ..add(i)
          ..add(metadata());
      }
    }
    return EncodedTokenizationResult(
      .fromList(tokens),
      const [],
      CommentState(isOpen, count),
    );
  }
}

List<String> showTokens(LineTokens tokens) => [
  for (var i = 0; i < tokens.count; i++)
    '${tokens.getEndOffset(i)} ${tokens.getMetadata(i) as int}',
];

class _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

class _Model(final List<String> _lines) implements ITextModel {
  @override
  String get languageId => 'l7';

  @override
  int get lineCount => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  int getLineLength(int lineNumber) => _lines[lineNumber - 1].length;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _lines[lineNumber - 1].indexOf(RegExp('[^ ]')) + 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Covers the tokenizer of `textModelTokens.ts` with its states. The one in the
/// background is only covered by the tests, because it depends on the time.
class TextModelTokensScenario extends Scenario {
  const TextModelTokensScenario();

  @override
  String get name => 'textModelTokens';

  static const _texts = [
    ...['a', 'b(', 'c)', '', '  ', '  d', '    e(', '    f', '      )g', '(h)'],
    ...['  !', 'i)(j', '    k'],
  ];

  static List<String> _lines(Rng rng, int count) => [
    for (var i = 0; i < count; i++)
      // Two around the length from which on a line is not cheap
      switch (rng.below(40)) {
        0 => 'x' * 2047,
        1 => 'x' * 2048,
        _ => _texts[rng.below(_texts.length)],
      },
  ];

  @override
  Object? generate(Rng rng) => {
    'lines': _lines(rng, 1 + rng.below(12)),
    'operations': [
      for (var i = 1 + rng.below(8); i > 0; i--)
        [
          rng.below(6),
          1 + rng.below(12),
          rng.below(5),
          _lines(rng, 1 + rng.below(3)),
        ],
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final lines = [...(input['lines']! as List<Object?>).cast<String>()];
    final log = <Object?>[];
    final support = CommentTokenizer(log);
    final tokenizer = TokenizerWithStateStore(
      _Model(lines),
      support,
      support.getInitialState(),
      _Codec(),
    );
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => log.add('unexpected');
    try {
      return [
        for (final operation in input['operations']! as List<Object?>)
          _perform(tokenizer, lines, operation! as List<Object?>, log),
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  static Object? _perform(
    TokenizerWithStateStore tokenizer,
    List<String> lines,
    List<Object?> operation,
    List<Object?> log,
  ) {
    final [kind as int, start as int, count as int, given as List<Object?>] =
        operation;
    final texts = given.cast<String>();
    final line = math.min(start, lines.length);
    final last = math.min(line + count, lines.length);
    final builder = ContiguousMultilineTokensBuilder();
    Object? result;
    switch (kind) {
      case 0:
        lines.replaceRange(line - 1, last, texts);
        tokenizer.store.acceptChange(line, last - line + 1, texts.length);
      case 1:
        tokenizer.updateTokensUntilLine(builder, line);
      case 2 || 3:
        result = tokenizer.tokenizeHeuristically(builder, line, last);
      case 4:
        final int column = 1 + math.min(count, lines[line - 1].length);
        result = tokenizer
            .getTokenTypeIfInsertingCharacter(
              Position(line, column),
              texts.first,
            )
            .index;
      case 5:
        result = tokenizer
            .tokenizeLinesAt(line, texts)
            ?.map(showTokens)
            .toList();
    }
    final calls = [...log];
    log.clear();
    return [
      result,
      calls,
      [
        for (final tokens in builder.finalize())
          [
            tokens.startLineNumber,
            tokens.endLineNumber,
            [
              for (
                var i = tokens.startLineNumber;
                i <= tokens.endLineNumber;
                i++
              )
                tokens.getLineTokens(i)!.toList(),
            ],
          ],
      ],
      [
        for (var i = 1; i <= lines.length; i++)
          [
            '${tokenizer.getStartState(i)}',
            tokenizer.hasAccurateTokensForLine(i),
            tokenizer.isCheapToTokenize(i),
          ],
      ],
    ];
  }
}
