import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens.dart';
import 'package:donaco/src/editor/common/tokens/contiguous_multiline_tokens_builder.dart';
import 'package:donaco/src/editor/common/tokens/sparse_multiline_tokens.dart';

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
