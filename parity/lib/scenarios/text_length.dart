import 'package:donaco/donaco.dart';

import '../scenario.dart';

/// Covers every member of `TextLength`.
class TextLengthScenario extends Scenario {
  const TextLengthScenario();

  static const _parts = ['a', 'bc', '\n', '\r\n', '\r', '😀', '\ud83d', 'é'];

  @override
  String get name => 'textLength';

  @override
  Object? generate(Rng rng) => {
    'a': [_number(rng) - 1, _number(rng) - 1],
    'b': [_number(rng) - 1, _number(rng) - 1],
    'range': [for (var i = 0; i < 4; i++) _number(rng)],
    // Indexes, because JSON written by Dart and JavaScript treats a lone
    // surrogate differently.
    'text': [for (var i = rng.below(8); i > 0; i--) rng.below(_parts.length)],
    'window': switch (rng.below(8)) {
      final start => [start, start + rng.below(6)],
    },
  };

  /// A [coordinate] small enough that the sum of two stays below 2^53.
  static int _number(Rng rng) => coordinate(rng) % 0x4000000000000;

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    final [al, ac] = numbers('a');
    final [bl, bc] = numbers('b');
    final [r0, r1, r2, r3] = numbers('range');
    final [w0, w1] = numbers('window');
    final fragments = [for (final part in numbers('text')) _parts[part]];
    final text = fragments.join();
    final a = TextLength(al, ac);
    final b = TextLength(bl, bc);
    final start = Position(r0, r1);
    final end = Position(r2, r3);
    final range = Range(r0, r1, r2, r3);
    return [
      TextLength.zero.toString(),
      a.lineCount,
      a.columnCount,
      a.toString(),
      a.lengthDiffNonNegative(b).toString(),
      identical(a.lengthDiffNonNegative(b), TextLength.zero),
      TextLength.betweenPositions(start, end).toString(),
      TextLength.fromPosition(start).toString(),
      TextLength.ofRange(range).toString(),
      TextLength.ofText(text).toString(),
      TextLength.ofSubstr(text, OffsetRange(w0, w1)).toString(),
      TextLength.sum(fragments, TextLength.ofText).toString(),
      a.isZero,
      a.isLessThan(b),
      a.isGreaterThan(b),
      a.isGreaterThanOrEqualTo(b),
      a == b,
      a.compareTo(b),
      a.add(b).toString(),
      a.createRange(start).toString(),
      a.toRange().toString(),
      a.toLineRange().toString(),
      a.addToPosition(start).toString(),
      a.addToRange(range).toString(),
    ];
  }
}
