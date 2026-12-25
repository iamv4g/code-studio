import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/default_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/package_lines_diff_computer.dart';
import 'package:donaco/src/editor/common/diff/verify_lines_diff.dart';

import '../scenario.dart';

/// Covers `defaultLinesDiffComputer.ts`, `computeMovedLines.ts` and
/// `verifyLinesDiff.ts`: the diff of two texts, with all options.
class DefaultLinesDiffScenario extends Scenario {
  const DefaultLinesDiffScenario();

  @override
  String get name => 'defaultLinesDiff';

  @override
  Object? generate(Rng rng) {
    const words = [
      ...['value', 'index', 'fooBar', 'BarBaz', 'x', 'ab', 'aa', 'đồng', '42'],
      ...['const', 'return', '= ', ', ', '(', ')', '; ', '.', ' + ', '// '],
    ];
    T some<T>(List<T> of) => of[rng.below(of.length)];
    String line() => rng.below(6) == 0
        ? some(const ['', '', '  ', '}', '});'])
        : [
            '\t' * rng.below(3),
            for (var i = 1 + rng.below(9); i > 0; i--)
              some(words) + some(const ['', ' ']),
          ].join();

    // Some lines occur again and again, and some texts have no others: there are
    // many ways through them that are equally good.
    final common = [for (var i = 0; i < 4; i++) line()];
    final onlyCommon = rng.below(5) == 0;
    String next() => onlyCommon || rng.below(4) == 0
        ? some(common)
        : rng.below(60) == 0
        ? line() * 12
        : line();
    String whitespace() =>
        some(const ['  ', '\t', ' ', '\u00a0', '\ufeff', '\u3000']);
    String change(String line) {
      final at = rng.below(line.length + 1);
      return switch (rng.below(7)) {
        0 => whitespace() + line,
        1 => line.trim(),
        2 => line + whitespace(),
        3 => line.substring(0, at),
        // Long texts with a short one between them.
        4 =>
          line.substring(0, at) +
              '=' * (60 + rng.below(80)) +
              line.substring(at) +
              '-' * (60 + rng.below(80)),
        _ => line.substring(0, at) + some(words) + line.substring(at),
      };
    }

    // From 1700 lines on the other algorithm compares the lines.
    final length = rng.below(60) == 0
        ? 1800
        : const [2, 8, 30, 30][rng.below(4)];
    final original = [
      for (var i = length ~/ 2 + rng.below(length); i > 0; i--) next(),
    ];
    final modified = [...original];
    for (var i = rng.below(3 + length.clamp(0, 60) ~/ 5); i >= 0; i--) {
      if (modified.isEmpty) break;
      final at = rng.below(modified.length);
      final end = at + (rng.below(12) + 1).clamp(0, modified.length - at);
      switch (rng.below(6)) {
        case 0:
          modified.insertAll(at, [
            for (var i = 1 + rng.below(6); i > 0; i--) next(),
          ]);
        case 1:
          modified.removeRange(at, end);
        case 2 || 3:
          // Moved, and sometimes changed.
          final lines = modified.sublist(at, end);
          modified.removeRange(at, end);
          modified.insertAll(rng.below(modified.length + 1), [
            for (final line in lines) rng.below(8) == 0 ? change(line) : line,
          ]);
        default:
          modified[at] = change(modified[at]);
      }
    }
    if (rng.below(3) == 0) original.add('');
    if (rng.below(3) == 0) modified.add('');
    // So far inside that a place between two lines has a score below zero.
    if (length < 60 && rng.below(10) == 0) {
      final indentation = ' ' * (400 + rng.below(300));
      for (final lines in [original, modified]) {
        for (final (i, line) in lines.indexed) {
          lines[i] = indentation + line;
        }
      }
    }
    return {
      'original': rng.below(40) == 0 ? [''] : original,
      'modified': modified.isEmpty ? [''] : modified,
      'ignoreTrimWhitespace': rng.below(2) == 0,
      'computeMoves': rng.below(3) != 0,
      'extendToSubwords': rng.below(2) == 0,
    };
  }

  @override
  Object? run(Object? input) => _withErrors(() {
    final (original, modified, options) = _parse(input);
    const computer = DefaultLinesDiffComputer();
    final (:diff, :rawChanges) = computer.computeDiffWithRawChanges(
      original,
      modified,
      options,
    );
    return [
      _result(diff),
      for (final isStrict in [false, true])
        verifyLinesDiff(
          diff,
          original,
          modified,
          ignoreTrimWhitespace: !isStrict,
        ).name,
      rawChanges.join(' '),
      _result(computer.computeDiff(original, modified, options)),
    ];
  });
}

/// Compares the default diff with the wasm of the package `@vscode/diff`, which
/// VS Code uses for it, as `externalLinesDiffComputer.ts` adapts it.
class PackageLinesDiffScenario extends DefaultLinesDiffScenario {
  const PackageLinesDiffScenario();

  @override
  String get name => 'packageLinesDiff';

  @override
  Object? run(Object? input) {
    final (original, modified, options) = _parse(input);
    final LinesDiffComputerOptions(
      :ignoreTrimWhitespace,
      :computeMoves,
      :extendToSubwords,
    ) = options;
    // The time is over before the diff begins.
    final limited = PackageLinesDiffComputer(createTimeout: (_) => _Expired());
    return [
      _withErrors(
        () => _result(
          const PackageLinesDiffComputer().computeDiff(
            original,
            modified,
            options,
          ),
        ),
      ),
      _withErrors(
        () => _result(
          limited.computeDiff(
            original,
            modified,
            LinesDiffComputerOptions(
              ignoreTrimWhitespace: ignoreTrimWhitespace,
              maxComputationTime: const Duration(milliseconds: 1),
              computeMoves: computeMoves,
              extendToSubwords: extendToSubwords,
            ),
          ),
        ),
      ),
    ];
  }
}

class _Expired implements ITimeout {
  @override
  bool get isValid => false;
}

/// The result of [body], and how often it reports an error. Both sides do that for
/// some whitespace that is deleted at the end of a text.
Object _withErrors(Object Function() body) {
  var errors = 0;
  final previousHandler = errorHandler.unexpectedErrorHandler;
  errorHandler.unexpectedErrorHandler = (_, _) => errors++;
  try {
    return [body(), errors];
  } finally {
    errorHandler.unexpectedErrorHandler = previousHandler;
  }
}

(List<String>, List<String>, LinesDiffComputerOptions) _parse(Object? input) {
  input as Map<String, Object?>;
  return (
    (input['original']! as List<Object?>).cast(),
    (input['modified']! as List<Object?>).cast(),
    LinesDiffComputerOptions(
      ignoreTrimWhitespace: input['ignoreTrimWhitespace']! as bool,
      computeMoves: input['computeMoves']! as bool,
      extendToSubwords: input['extendToSubwords']! as bool,
    ),
  );
}

Object _result(LinesDiff diff) => [
  diff.hitTimeout,
  _changes(diff.changes),
  for (final move in diff.moves)
    ['${move.lineRangeMapping}', _changes(move.changes)],
];

Object _changes(List<DetailedLineRangeMapping> changes) => [
  for (final change in changes) ['$change', change.innerChanges!.join(' ')],
];
