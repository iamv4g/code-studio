import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/algorithms/diff_algorithm.dart';
import 'package:donaco/src/editor/common/diff/legacy_lines_diff_computer.dart';

import '../scenario.dart';
import 'default_lines_diff.dart';

/// Covers `legacyLinesDiffComputer.ts`, also when its time ends.
class LegacyLinesDiffScenario extends DefaultLinesDiffScenario {
  const LegacyLinesDiffScenario();

  @override
  String get name => 'legacyLinesDiff';

  @override
  Object? generate(Rng rng) {
    final input = super.generate(rng)! as Map<String, Object?>;
    final modified = input['modified']! as List<String>;
    // More lines that only differ in the spaces and tabs at their ends.
    if (rng.below(2) == 0) {
      String space() => const ['', ' ', '\t', '  ', ' \t', '\t '][rng.below(6)];
      final start = rng.below(modified.length);
      final end = rng.below(3) == 0 ? modified.length : start + 1;
      for (var i = start; i < end; i++) {
        modified[i] = space() + modified[i].trim() + space();
      }
    }
    return {
      ...input,
      'computeCharChanges': rng.below(3) != 0,
      'postProcessCharChanges': rng.below(2) == 0,
      // How often the clock can be asked before the time is over.
      'limit': rng.below(3) == 0 ? 1 + rng.below(60) : null,
      // How many milliseconds it moves on then. The characters get at most 5
      // seconds.
      'step': rng.below(2) == 0 ? 1 : 300,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<String> lines(String key) => (input[key]! as List<Object?>).cast();
    final original = lines('original');
    final modified = lines('modified');
    final ignoreTrimWhitespace = input['ignoreTrimWhitespace']! as bool;
    final step = input['step']! as int;
    final maxComputationTime = switch (input['limit'] as int?) {
      null => null,
      final limit => Duration(milliseconds: limit * step),
    };
    LegacyLinesDiffComputer computer() {
      final clock = _Clock(step);
      return LegacyLinesDiffComputer(
        createTimeout: (time) => _Timeout(clock, time.inMilliseconds),
      );
    }

    return withErrors(() {
      final diff = computer().computeDiff(
        original,
        modified,
        LinesDiffComputerOptions(
          ignoreTrimWhitespace: ignoreTrimWhitespace,
          maxComputationTime: maxComputationTime,
          computeMoves: true,
        ),
      );
      final (:changes, :quitEarly) = computer().computeLineChanges(
        original,
        modified,
        ignoreTrimWhitespace: ignoreTrimWhitespace,
        maxComputationTime: maxComputationTime,
        computeCharChanges: input['computeCharChanges']! as bool,
        postProcessCharChanges: input['postProcessCharChanges']! as bool,
      );
      return [
        diff.hitTimeout,
        _format(diff.changes),
        diff.moves.length,
        quitEarly,
        _format(changes),
      ];
    });
  }
}

/// Moves on by some milliseconds each time it is asked.
class _Clock(final int _step) {
  int _time = 0;

  int get now => _time += _step;
}

class _Timeout(final _Clock _clock, final int _milliseconds)
    implements ITimeout {
  final int _start = _clock.now;

  @override
  bool get isValid => _clock.now - _start < _milliseconds;
}

Object _format(List<DetailedLineRangeMapping> changes) => [
  for (final change in changes) ['$change', change.innerChanges?.join(' ')],
];
