import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_tokens_store.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/sparse_tokens_store.dart';

import '../scenario.dart';

const _texts = ['', '', 'a', '7', ' ', 'ab', '\n', 'x\n', '\nxyz', 'a\r\nb\nc'];

/// A kind, a place, a range and a text.
List<Object?> _operation(Rng rng) {
  final startLine = 1 + rng.below(9);
  final startColumn = 1 + rng.below(12);
  final (lines, columns) = switch (rng.below(4)) {
    0 => (0, 0),
    1 => (1 + rng.below(4), 0),
    _ => (0, rng.below(6)),
  };
  return [
    rng.below(6),
    rng.below(8),
    startLine,
    startColumn,
    startLine + lines,
    lines == 0 ? startColumn + columns : 1 + rng.below(12),
    _texts[rng.below(_texts.length)],
  ];
}

typedef _Operation = ({int kind, int place, Range range, String text});

List<_Operation> _operations(Object? input) => [
  for (final operation in input! as List<Object?>)
    if (operation! as List<Object?> case [
      final int kind,
      final int place,
      final int startLine,
      final int startColumn,
      final int endLine,
      final int endColumn,
      final String text,
    ])
      (
        kind: kind,
        place: place,
        range: Range(startLine, startColumn, endLine, endColumn),
        text: text,
      ),
];

/// Covers `contiguousTokensEditing.ts`, `contiguousMultilineTokens.ts` and
/// `contiguousMultilineTokensBuilder.ts`.
class ContiguousTokensScenario extends Scenario {
  const ContiguousTokensScenario();

  @override
  String get name => 'contiguousTokens';

  @override
  Object? generate(Rng rng) {
    var lineNumber = 0;
    return {
      'lines': [
        for (var i = rng.below(7); i > 0; i--)
          [
            // Mostly the next line
            lineNumber += rng.below(5) == 0 ? 2 : 1,
            () {
              var end = 0;
              return [
                for (var j = rng.below(4); j >= 0; j--) ...[
                  // Also tokens without characters
                  end += rng.below(5),
                  rng.below(1000),
                ],
              ];
            }(),
          ],
      ],
      'operations': [for (var i = rng.below(8); i > 0; i--) _operation(rng)],
    };
  }

  static List<Object?> _state(ContiguousMultilineTokens tokens) => [
    tokens.startLineNumber,
    tokens.endLineNumber,
    tokens.lineRange.toString(),
    for (var i = tokens.startLineNumber; i <= tokens.endLineNumber; i++)
      // The tokens change in place.
      tokens.getLineTokens(i)?.toList(),
  ];

  /// Keeps a column in its line, as the text model does.
  static int _validColumn(
    ContiguousMultilineTokens tokens,
    int lineNumber,
    int column,
  ) {
    final line = tokens.lineRange.contains(lineNumber)
        ? tokens.getLineTokens(lineNumber)
        : null;
    return switch (line) {
      null => column,
      [] => 1,
      [..., final length, _] => math.min(column, length + 1),
      _ => throw StateError('Half a token'),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final builder = ContiguousMultilineTokensBuilder();
    for (final line in input['lines']! as List<Object?>) {
      final [lineNumber as int, tokens as List<Object?>] =
          line! as List<Object?>;
      builder.add(lineNumber, .fromList(tokens.cast()));
    }
    final bytes = builder.serialize();
    final blocks = ContiguousMultilineTokensBuilder.deserialize(bytes);
    return [
      bytes.toList(),
      builder.finalize().map(_state).toList(),
      blocks.map(_state).toList(),
      for (final (kind: _, place: _, :range, :text) in _operations(
        input['operations'],
      ))
        for (final block in blocks)
          _state(
            block..applyEdit(
              Range(
                range.startLineNumber,
                _validColumn(block, range.startLineNumber, range.startColumn),
                range.endLineNumber,
                _validColumn(block, range.endLineNumber, range.endColumn),
              ),
              text,
            ),
          ),
    ];
  }
}

/// Covers `sparseMultilineTokens.ts`.
class SparseTokensScenario extends Scenario {
  const SparseTokensScenario();

  @override
  String get name => 'sparseTokens';

  @override
  Object? generate(Rng rng) {
    var line = 0;
    var character = 0;
    return {
      'startLineNumber': 1 + rng.below(4),
      'tokens': [
        for (var i = rng.below(8); i > 0; i--)
          ...() {
            if (rng.below(3) == 0) {
              line += 1 + rng.below(2);
              character = 0;
            }
            final start = character + rng.below(3);
            final end = character = start + rng.below(5);
            return [line, start, end, rng.below(1000)];
          }(),
      ],
      'operations': [for (var i = rng.below(8); i > 0; i--) _operation(rng)],
    };
  }

  static List<Object?> _state(SparseMultilineTokens tokens) => [
    tokens.toString(),
    tokens.startLineNumber,
    tokens.endLineNumber,
    tokens.isEmpty,
    tokens.range?.toString(),
    [
      for (var i = -1; i < 14; i++)
        switch (tokens.getLineTokens(i)) {
          null => null,
          final line => [
            for (var i = 0; i < line.count; i++)
              '${line.getStartCharacter(i)} ${line.getEndCharacter(i)} '
                  '${line.getMetadata(i)}',
          ],
        },
    ],
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final pieces = [
      SparseMultilineTokens(
        input['startLineNumber']! as int,
        .fromList((input['tokens']! as List<Object?>).cast()),
      ),
    ];
    final result = <Object?>[_state(pieces.single)];
    for (final (:kind, :place, :range, :text) in _operations(
      input['operations'],
    )) {
      final index = place % pieces.length;
      switch (kind) {
        case 0:
          pieces[index].removeTokens(range);
        case 1:
          final (:before, :after) = pieces[index].split(range);
          pieces.replaceRange(index, index + 1, [before, after]);
        default:
          for (final piece in pieces) {
            piece.applyEdit(range, text);
          }
      }
      result.add(pieces.map(_state).toList());
    }
    return result;
  }
}

/// Covers `sparseTokensStore.ts`.
class SparseTokensStoreScenario extends Scenario {
  const SparseTokensStoreScenario();

  static const _lineCount = 12;

  @override
  String get name => 'sparseTokensStore';

  @override
  Object? generate(Rng rng) => {
    'line': [
      for (var i = rng.below(4), end = 0; i >= 0; i--) ...[
        end += rng.below(5),
        rng.below(1 << 16) * (1 << 16) + rng.below(1 << 16),
      ],
    ],
    'operations': [
      for (var i = rng.below(6); i >= 0; i--)
        [_operation(rng), _pieces(rng), rng.below(2)],
    ],
  };

  /// Pieces one after the other, sometimes with tokens that overlap.
  static List<Object?> _pieces(Rng rng) {
    var line = 1 + rng.below(4);
    var character = 0;
    return [
      for (var i = rng.below(4); i > 0; i--)
        () {
          final start = line;
          final tokens = [
            for (var j = rng.below(5); j > 0; j--)
              ...() {
                if (rng.below(2) == 0) {
                  line += 1 + rng.below(2);
                  character = 0;
                }
                final start = character + rng.below(3);
                final end = start + rng.below(5);
                character = rng.below(6) == 0 ? start : end;
                return [
                  line,
                  start,
                  end,
                  rng.below(1 << 16) * (1 << 16) + rng.below(1 << 16),
                ];
              }(),
          ];
          line += rng.below(2);
          return [
            start,
            [
              for (final (j, value) in tokens.indexed)
                j % 4 == 0 ? value - start : value,
            ],
          ];
        }(),
    ];
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    const codec = _Codec();
    final numbers = (input['line']! as List<Object?>).cast<int>();
    final line = LineTokens(
      .fromList(numbers),
      'a' * numbers[numbers.length - 2],
      codec,
    );
    final store = SparseTokensStore(codec);
    return [
      for (final step in input['operations']! as List<Object?>)
        () {
          final [operation, pieces as List<Object?>, isComplete as int] =
              step! as List<Object?>;
          final [(:kind, place: _, :range, :text)] = _operations([operation])
              .toList();
          final tokens = [
            for (final piece in pieces)
              if (piece case [final int start, final List<Object?> tokens])
                SparseMultilineTokens(start, .fromList(tokens.cast())),
          ];
          String? changed;
          switch (kind) {
            case 0:
              store.set(tokens, isComplete: isComplete == 1);
            case 1 || 2:
              changed = store.setPartial(range, tokens).toString();
            default:
              final (:eolCount, :firstLineLength, :lastLineLength, eol: _) =
                  countEol(text);
              store.acceptEdit(
                range,
                eolCount: eolCount,
                firstLineLength: firstLineLength,
                lastLineLength: lastLineLength,
                firstCharCode: text.isEmpty ? 0 : text.codeUnitAt(0),
              );
          }
          return [
            changed,
            store.isEmpty,
            store.isComplete,
            for (var i = 1; i <= _lineCount; i++)
              _tokensOf(store.addSparseTokens(i, line)),
          ];
        }(),
    ];
  }
}

/// Covers `contiguousTokensStore.ts`.
class ContiguousTokensStoreScenario extends Scenario {
  const ContiguousTokensStoreScenario();

  @override
  String get name => 'contiguousTokensStore';

  /// Each step has the lengths of the lines after it. All edits are valid in a
  /// text with such lines, as in a text model.
  @override
  Object? generate(Rng rng) {
    // They may end before their line, but not after it.
    List<int> tokens(int length) {
      var end = 0;
      return [
        for (var i = rng.below(4); i > 0; i--) ...[
          end = math.min(length, end + rng.below(5)),
          rng.below(3) | rng.below(1000) << 8,
        ],
      ];
    }

    final lengths = [for (var i = rng.below(5); i >= 0; i--) rng.below(9)];
    return {
      'steps': [
        for (var i = 2 + rng.below(7); i > 0; i--)
          () {
            final line = rng.below(lengths.length);
            switch (rng.below(3)) {
              case 0:
                return [
                  'set',
                  [...lengths],
                  line,
                  rng.below(5) == 0 ? null : tokens(lengths[line]),
                ];
              case 1:
                return [
                  'multi',
                  [...lengths],
                  [
                    for (var j = rng.below(3); j > 0; j--)
                      () {
                        final start = rng.below(lengths.length);
                        final count = 1 + rng.below(lengths.length - start);
                        return [
                          start + 1,
                          [
                            for (var k = 0; k < count; k++)
                              tokens(lengths[start + k]),
                          ],
                        ];
                      }(),
                  ],
                ];
              default:
                final endLine =
                    line +
                    (rng.below(2) == 0 ? 0 : rng.below(lengths.length - line));
                final start = rng.below(lengths[line] + 1);
                final end = line == endLine
                    ? start + rng.below(lengths[line] + 1 - start)
                    : rng.below(lengths[endLine] + 1);
                final eolCount = rng.below(3) == 0 ? 1 + rng.below(2) : 0;
                final first = rng.below(4);
                final last = eolCount == 0 ? 0 : rng.below(4);
                final rest = lengths[endLine] - end;
                lengths.replaceRange(line, endLine + 1, [
                  start + first + (eolCount == 0 ? rest : 0),
                  for (var j = 1; j < eolCount; j++) 0,
                  if (eolCount > 0) last + rest,
                ]);
                return [
                  'edit',
                  [...lengths],
                  [line + 1, start + 1, endLine + 1, end + 1],
                  eolCount,
                  first,
                ];
            }
          }(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    // Edits can leave a line with tokens that end before it, which is reported.
    var errors = 0;
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => errors++;
    try {
      final states = _run(input['steps']! as List<Object?>);
      return [states, errors];
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }

  static List<Object?> _run(List<Object?> steps) {
    final store = ContiguousTokensStore(const _Codec());
    return [
      for (final step in steps)
        () {
          final [_, lineLengths as List<Object?>, ...] = step! as List<Object?>;
          final lengths = lineLengths.cast<int>();
          final result = switch (step) {
            ['set', _, final int line, final List<Object?>? tokens] =>
              store.setTokens(
                'l1',
                line,
                lengths[line],
                tokens == null ? null : .fromList(tokens.cast()),
              ),
            ['multi', _, final List<Object?> blocks] => [
              for (final (:fromLineNumber, :toLineNumber)
                  in store.setMultilineTokens([
                    for (final block in blocks)
                      if (block case [
                        final int start,
                        final List<Object?> lines,
                      ])
                        ContiguousMultilineTokens(start, [
                          for (final line in lines)
                            .fromList((line! as List<Object?>).cast()),
                        ]),
                  ], _Model(lengths)))
                [fromLineNumber, toLineNumber],
            ],
            [
              'edit',
              _,
              [
                final int startLine,
                final int startColumn,
                final int endLine,
                final int endColumn,
              ],
              final int eolCount,
              final int firstLineLength,
            ] =>
              () {
                store.acceptEdit(
                  Range(startLine, startColumn, endLine, endColumn),
                  eolCount: eolCount,
                  firstLineLength: firstLineLength,
                );
                return null;
              }(),
            _ => throw FormatException('$step'),
          };
          return [
            result,
            store.hasTokens,
            for (final (i, length) in lengths.indexed)
              _tokensOf(store.getTokens('l1', i, 'a' * length)),
          ];
        }(),
    ];
  }
}

/// Covers what `ContiguousTokensStore` keeps from one change to the next: the
/// tokens of many lines in blocks, of which it copies the used ones together
/// when much is waste.
///
/// Most steps give one line other tokens again and again, so that the blocks
/// fill up while other lines still have a few tokens in each.
class ContiguousTokensLongRunScenario extends Scenario {
  const ContiguousTokensLongRunScenario();

  @override
  String get name => 'contiguousTokensLongRun';

  @override
  Object? generate(Rng rng) {
    final lengths = [
      for (var i = 10 + rng.below(20); i > 0; i--)
        // Around 256 the port stores a line with one token in another way.
        rng.below(8) == 0 ? 250 + rng.below(12) : 20 + rng.below(100),
    ];
    List<Object?> set(int line, int times, int count) => [
      line,
      lengths[line],
      times,
      count,
      // How much longer the line gets each time, before it is short again
      if (count > 0) rng.below(3) else 0,
      rng.below(1000) << 8 | 1 + rng.below(2),
      // Mostly the language of the text, or another one
      if (rng.below(5) > 0) 1 else 2,
    ];
    return {
      'lines': lengths.length,
      // Tokens that somebody has read are not changed in place. So the lines
      // are not read after each step.
      'readEvery': 1 + rng.below(12),
      'steps': [
        // Each line has tokens at first.
        for (var line = 0; line < lengths.length; line++)
          set(line, 1, 1 + rng.below(18)),
        for (var i = 20 + rng.below(20); i > 0; i--)
          if (rng.below(4) > 0)
            set(
              rng.below(lengths.length),
              1 + rng.below(16),
              // Now and then a line without tokens, with one, or a long one
              switch (rng.below(14)) {
                0 => 0,
                1 => 1,
                2 => 40 + rng.below(80),
                _ => 6 + rng.below(14),
              },
            )
          else
            () {
              final line = rng.below(lengths.length);
              final endLine = math.min(
                line + (rng.below(2) == 0 ? 0 : rng.below(3)),
                lengths.length - 1,
              );
              final start = rng.below(lengths[line] + 1);
              final end = line == endLine
                  ? start + rng.below(lengths[line] + 1 - start)
                  : rng.below(lengths[endLine] + 1);
              final eolCount = rng.below(2) == 0 ? rng.below(3) : 0;
              final first = rng.below(4);
              final rest = lengths[endLine] - end;
              lengths.replaceRange(line, endLine + 1, [
                start + first + (eolCount == 0 ? rest : 0),
                for (var j = 1; j < eolCount; j++) 0,
                if (eolCount > 0) rest,
              ]);
              return [
                [line + 1, start + 1, endLine + 1, end + 1],
                eolCount,
                first,
                [...lengths],
              ];
            }(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final store = ContiguousTokensStore(const _Codec());
    var lengths = List.filled(input['lines']! as int, 0);
    // An edit leaves tokens that do not fit the text, which is reported.
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) {};
    var language = 'l1';
    LineTokens get(int line) =>
        store.getTokens(language, line, 'a' * lengths[line]);

    // A view has the tokens of its last picture while the text changes. Those of
    // upstream change with an edit in the line, so that only the port is asked.
    final held = <(LineTokens, List<int>)>[];
    try {
      return [
        for (final (index, step) in (input['steps']! as List<Object?>).indexed)
          () {
            var changes = 0;
            switch (step) {
              case [
                final int line,
                final int length,
                final int times,
                final int firstCount,
                final int growth,
                final int metadata,
                final int languageId,
              ]:
                lengths[line] = length;
                language = 'l$languageId';
                for (var time = 0; time < times; time++) {
                  final count = firstCount + growth * (time % 4);
                  final changed = store.setTokens(
                    language,
                    line,
                    length,
                    count == 0
                        ? null
                        : .fromList([
                            for (var i = 1; i <= count; i++) ...[
                              length * i ~/ count,
                              // Every third time the same as before
                              metadata + ((i + time - time ~/ 3) % 5 << 8),
                            ],
                          ]),
                  );
                  if (changed) changes++;
                }
              case [
                [
                  final int startLine,
                  final int startColumn,
                  final int endLine,
                  final int endColumn,
                ],
                final int eolCount,
                final int firstLineLength,
                final List<Object?> newLengths,
              ]:
                store.acceptEdit(
                  Range(startLine, startColumn, endLine, endColumn),
                  eolCount: eolCount,
                  firstLineLength: firstLineLength,
                );
                lengths = [...newLengths.cast()];
              default:
                throw FormatException('$step');
            }
            if (index % (input['readEvery']! as int) > 0) {
              return changes;
            }
            var sum = 0;
            for (var line = 0; line < lengths.length; line++) {
              final tokens = get(line);
              final numbers = _tokensOf(tokens);
              for (final number in numbers) {
                sum = (sum * 31 + number) % 1000003;
              }
              held.add((tokens, numbers));
            }
            return [changes, sum];
          }(),
        for (var line = 0; line < lengths.length; line++) _tokensOf(get(line)),
        // No tokens that were given out have changed.
        held.every((entry) => '${_tokensOf(entry.$1)}' == '${entry.$2}'),
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

List<int> _tokensOf(LineTokens tokens) => [
  for (var i = 0; i < tokens.count; i++) ...[
    tokens.getEndOffset(i),
    tokens.getMetadata(i),
  ],
];

class const _Codec() implements ILanguageIdCodec {
  @override
  LanguageId encodeLanguageId(String languageId) =>
      LanguageId(int.parse(languageId.substring(1)));

  @override
  String decodeLanguageId(LanguageId languageId) => 'l${languageId.value}';
}

class const _Model(final List<int> _lengths) implements ITextModel {
  @override
  String get languageId => 'l1';

  @override
  int getLineLength(int lineNumber) => _lengths[lineNumber - 1];

  @override
  Never noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
