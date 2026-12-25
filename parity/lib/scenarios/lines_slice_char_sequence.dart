import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/diff/default_lines_diff_computer/lines_slice_char_sequence.dart';

import '../scenario.dart';

/// Covers `linesSliceCharSequence.ts`: the characters of a part of some lines,
/// the way back to positions, and the words.
class LinesSliceCharSequenceScenario extends Scenario {
  const LinesSliceCharSequenceScenario();

  @override
  String get name => 'linesSliceCharSequence';

  @override
  Object? generate(Rng rng) {
    // Whitespace that trim removes, the next line character that only Dart
    // removes, and each kind of character that has a score of its own.
    const space = [' ', '\t', '  ', '\u00a0', '\u3000', '\ufeff', '\u0085'];
    const parts = [
      ...['a', 'bc', 'A', 'BC', 'fooBar', '0', '12', 'đ', 'ệ', '😀'],
      ...[',', ';', '.', '(', ' ', '\t', '\r', '\r\n', '\n', '_'],
    ];
    String some(List<String> of, int max) =>
        [for (var i = rng.below(max); i > 0; i--) of[rng.below(of.length)]]
            .join();
    final lines = [
      for (var i = 1 + rng.below(5); i > 0; i--)
        some(space, 3) + some(parts, 7) + some(space, 3),
    ];
    final start = rng.below(lines.length);
    final end = start + rng.below(lines.length - start);
    return {
      'lines': lines,
      'range': [
        start + 1,
        1 + rng.below(lines[start].length + 1),
        end + 1,
        // Also 0, which a caller of upstream makes for an empty line.
        rng.below(lines[end].length + 2),
      ],
      'considerWhitespaceChanges': rng.below(2) == 0,
      // The order in which the words are asked for must not matter.
      'step': 1 + rng.below(6),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final lines = (input['lines']! as List<Object?>).cast<String>();
    final [a, b, c, d] = (input['range']! as List<Object?>).cast<int>();
    final step = input['step']! as int;
    final sequence = LinesSliceCharSequence(
      lines,
      Range(a, b, c, d),
      considerWhitespaceChanges: input['considerWhitespaceChanges']! as bool,
    );
    final length = sequence.elements.length;
    final words = <Object?>[];
    for (var i = 0; i < length + 2; i++) {
      final offset = i * step % (length + 2) - 1;
      words.add([
        offset,
        sequence.findWordContaining(offset)?.toString(),
        sequence.findSubWordContaining(offset)?.toString(),
      ]);
    }
    return [
      sequence.elements,
      sequence.getText(OffsetRange(0, length)),
      words,
      for (var i = 0; i <= length; i++)
        [
          sequence.getBoundaryScore(i),
          '${sequence.translateOffset(i)}',
          '${sequence.translateOffset(i, beforeWhitespace: true)}',
          if (i < length) sequence.isStronglyEqual(i, length - 1 - i),
          for (var j = i; j <= length; j += step)
            [
              '${sequence.translateRange(OffsetRange(i, j))}',
              sequence.countLinesIn(OffsetRange(i, j)),
              '${sequence.extendToFullLines(OffsetRange(i, j))}',
              sequence.getText(OffsetRange(i, j)),
            ],
        ],
    ];
  }
}
