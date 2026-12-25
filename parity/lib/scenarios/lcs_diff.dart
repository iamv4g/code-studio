import 'dart:typed_data';

import 'package:donaco/src/base/common/diff/diff.dart';
import 'package:donaco/src/base/common/diff/diff_change.dart';

import '../scenario.dart';

/// Covers `diff.ts` and `diffChange.ts`, for characters and for lines, also when
/// the caller ends the search.
class LcsDiffScenario extends Scenario {
  const LcsDiffScenario();

  @override
  String get name => 'lcsDiff';

  @override
  Object? generate(Rng rng) {
    T some<T>(List<T> of) => of[rng.below(of.length)];
    final isLines = rng.below(2) == 0;
    // Few different elements, so that there are many ways. Of the surrogate pairs
    // some have their first half in common, and some their second.
    final pool = [
      for (var i = 2 + rng.below(6); i > 0; i--)
        isLines
            ? some(const [
                ...['', '  ', '{', '}', '  }', ' }', 'a', '\ta', '\u00a0'],
                ...['return x;', 'return x; ', 'a longer line of text'],
              ])
            : some(const [
                'a',
                'b',
                'c',
                'd',
                '😀',
                '😃',
                '\u{1fa00}',
                '𫔍',
                '\ud83d',
                '\n',
              ]),
    ];
    // From about 3000 differences on the search is divided.
    final isLong = rng.below(300) == 0;
    final size = isLong ? 3000 : some(const [4, 10, 25, 60]);
    List<String> sequence() => [
      if (isLines || rng.below(20) != 0)
        for (var i = size ~/ 2 + rng.below(size); i >= 0; i--) some(pool),
    ];
    final original = sequence();
    final modified = [
      if (isLong || rng.below(3) == 0)
        ...sequence()
      else
        for (final element in original)
          ...switch (rng.below(12)) {
            0 => const <String>[],
            1 => [some(pool)],
            2 => [some(pool), element],
            3 when isLines => [' $element'],
            _ => [element],
          },
    ];
    return {
      'original': original.isEmpty ? [''] : original,
      'modified': modified.isEmpty ? [''] : modified,
      'isLines': isLines,
      // Whether a change must not end with lines that are only equal when they
      // are trimmed.
      'isStrict': rng.below(4) != 0,
      // After how many rounds the search ends.
      'rounds': rng.below(3) == 0 ? rng.below(isLong ? 2000 : 12) : null,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<String> elements(String key) => (input[key]! as List<Object?>).cast();
    final original = elements('original');
    final modified = elements('modified');
    final isLines = input['isLines']! as bool;
    final isStrict = input['isStrict']! as bool;
    final rounds = input['rounds'] as int?;

    final numbers = <String, int>{};
    DiffSequence sequence(List<String> elements) {
      if (!isLines) {
        return .ofText(elements.join());
      }
      final texts = [for (final line in elements) line.trimAscii()];
      return DiffSequence(
        Int32List.fromList([
          for (final text in texts)
            numbers.putIfAbsent(text, () => numbers.length),
        ]),
        texts,
        isStrict ? elements : null,
      );
    }

    return [
      for (final pretty in const [false, true])
        () {
          final matches = <Object?>[];
          final (:changes, :quitEarly) = LcsDiff(
            sequence(original),
            sequence(modified),
            continueProcessing: rounds == null
                ? null
                : (furthest, matchLength) {
                    // Without an equal element the first number means
                    // nothing, see port/notes/diff.md.
                    matches.add(matchLength == 0 ? 0 : [furthest, matchLength]);
                    return matches.length <= rounds;
                  },
          ).computeDiff(pretty: pretty);
          return [quitEarly, matches, _format(changes)];
        }(),
      if (!isLines)
        for (final pretty in const [false, true])
          _format(stringDiff(original.join(), modified.join(), pretty: pretty)),
    ];
  }
}

extension on String {
  /// Without the spaces and tabs at the ends.
  String trimAscii() => replaceAll(RegExp(r'^[ \t]+|[ \t]+$'), '');
}

String _format(List<DiffChange> changes) => changes.join(' ');
