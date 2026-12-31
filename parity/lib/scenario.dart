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

  /// The [input] with the character before it in Unicode for each of [characters], on
  /// which the version of Unicode of Node and that of the port do not agree, see
  /// `unicode_versions.dart`. So it stays as long as it was. For scenarios that ask
  /// Node what a character is, and give it any that Unicode has.
  Object? leaveOut(Object? input, Set<int> characters) => input;

  /// Runs the Dart port on [input] and returns a JSON-encodable result.
  Object? run(Object? input);
}

/// A generator that gives the same sequence on the VM and on the web.
///
/// It combines two simple ones, as P. L'Ecuyer described it in 1988, and starts
/// to repeat itself after 2.3 * 10^18 numbers. A seed only chooses a place in
/// this circle. One simple generator has a circle of 2 * 10^9, of which a run
/// takes some millions for each scenario: after a few hundred seeds a third of
/// the inputs of some scenarios were not new.
class Rng {
  Rng(int seed) : this._(seed, seed);

  /// Neither of the two states may be 0, which would stay 0.
  Rng._(int first, int second)
    : _first = 1 + first % (_firstModulus - 1),
      _second = 1 + second % (_secondModulus - 1);

  /// The sequence of the scenario [name] in a run with [seed].
  ///
  /// Each scenario has its own, so that a change of one leaves the inputs of the
  /// others as they are. Not with `hashCode`, which another version of Dart may
  /// compute in another way.
  factory Rng.forScenario(int seed, String name) {
    var Rng(_first: first, _second: second) = Rng(seed);
    for (final unit in name.codeUnits) {
      first = (first * _firstMultiplier + unit) % _firstModulus;
      second = (second * _secondMultiplier + unit) % _secondModulus;
    }
    return Rng._(first, second);
  }

  static const _firstModulus = 2147483563;
  static const _firstMultiplier = 40014;
  static const _secondModulus = 2147483399;
  static const _secondMultiplier = 40692;
  int _first;
  int _second;

  /// Returns an integer from 0 up to, but not including, [max].
  int below(int max) {
    // The products stay below 2^53, which the web needs.
    _first = _first * _firstMultiplier % _firstModulus;
    _second = _second * _secondMultiplier % _secondModulus;
    return (_first - _second) % (_firstModulus - 1) % max;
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

/// The last character up to [character] that is not one of [others]: mostly of the
/// same script.
int lastBefore(Set<int> others, int character) {
  while (others.contains(character)) {
    character--;
  }
  return character;
}
