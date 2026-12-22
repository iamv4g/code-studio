import 'package:donaco/src/editor/common/core/misc/eol_counter.dart';

import '../scenario.dart';

/// Covers `eolCounter.ts`.
class EolCounterScenario extends Scenario {
  const EolCounterScenario();

  @override
  String get name => 'eolCounter';

  @override
  Object? generate(Rng rng) {
    // Few kinds of line ending in one text, so that none mixes them always.
    final pieces = [
      ['a', 'bc', '\u{1F600}', '\u2028'],
      ['\n', '\r\n', '\r'].skip(rng.below(3)).take(1 + rng.below(3)).toList(),
    ];
    return [
      for (var i = rng.below(8); i > 0; i--)
        if (pieces[rng.below(2)] case final kind) kind[rng.below(kind.length)],
    ].join();
  }

  @override
  Object? run(Object? input) {
    final (:eolCount, :firstLineLength, :lastLineLength, :eol) = countEOL(
      input! as String,
    );
    return [
      [eolCount, firstLineLength, lastLineLength, eol],
      [StringEOL.unknown, StringEOL.invalid, StringEOL.lf, StringEOL.crlf],
    ];
  }
}
