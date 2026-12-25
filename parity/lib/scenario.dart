/// The contract between the generated inputs and the two implementations.
library;

import 'package:donaco/donaco.dart';

/// A module to compare. The TypeScript side has a function with the same name
/// in `parity/upstream/`.
abstract class Scenario {
  const Scenario();

  /// The name of the scenario on both sides.
  String get name;

  /// Creates one JSON-encodable input.
  Object? generate(Rng rng);

  /// Runs the Dart port on [input] and returns a JSON-encodable result.
  Object? run(Object? input);
}

/// A generator that gives the same sequence on the VM and on the web.
class Rng {
  Rng(int seed) : _state = seed % _modulus == 0 ? 1 : seed % _modulus;

  /// The sequence of the scenario [name] in a run with [seed].
  ///
  /// Each scenario has its own, so that a change of one leaves the inputs of the
  /// others as they are. Not with `hashCode`, which another version of Dart may
  /// compute in another way.
  factory Rng.forScenario(int seed, String name) {
    final rng = Rng(seed);
    for (final unit in name.codeUnits) {
      rng._state = (rng._state * _multiplier + unit) % _modulus;
    }
    return Rng(rng._state);
  }

  static const _modulus = 2147483647;
  static const _multiplier = 48271;
  int _state;

  /// Returns an integer from 0 up to, but not including, [max].
  int below(int max) {
    // The product stays below 2^53, which the web needs.
    _state = _state * _multiplier % _modulus;
    return _state % max;
  }
}

/// Returns a line or column: mostly 1 to 4, so that equal values are frequent,
/// and sometimes one that does not fit in 32 bits, as upstream passes for "the
/// end of any line". The largest leaves room for additions below 2^53.
int coordinate(Rng rng) {
  const large = [0x7fffffff, 0x80000000, 0x100000002, 0x1ffffffffffff0];
  return rng.below(20) == 0 ? large[rng.below(4)] : 1 + rng.below(4);
}

/// Returns the result of [body], or the message of the bug it reports.
///
/// For scenarios that go on after an error. The messages are upstream's own,
/// so they must be the same.
Object? attempt(Object? Function() body) {
  try {
    return body();
  } on BugIndicatingError catch (error) {
    return {'bug': error.message};
  }
}
