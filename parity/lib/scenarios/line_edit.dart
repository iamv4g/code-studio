import 'package:donaco/donaco.dart';

import '../scenario.dart';
import 'string_edit.dart';

/// Covers `lineEdit.ts`.
class LineEditScenario extends Scenario {
  const LineEditScenario();

  @override
  String get name => 'lineEdit';

  @override
  Object? generate(Rng rng) {
    List<Object?> edit() => [
      for (var i = rng.below(4); i > 0; i--)
        [
          // Lines to skip, sometimes more than the patch shows together
          rng.below(rng.below(3) == 0 ? 12 : 3),
          rng.below(3),
          [for (var j = rng.below(3); j > 0; j--) _line(rng)],
        ],
    ];
    return {
      'lines': [
        for (var i = 1 + rng.below(rng.below(3) == 0 ? 20 : 5); i > 0; i--)
          _line(rng),
      ],
      'e1': edit(),
      'e2': edit(),
      'textEdit': [
        for (var i = rng.below(5); i > 0; i--)
          [
            rng.below(1000),
            if (rng.below(3) == 0) null else rng.below(1000),
            StringEditScenario.text(rng, 4),
          ],
      ],
      'range': [1 + rng.below(20), rng.below(5)],
      'unsorted': [
        for (var i = rng.below(4); i > 0; i--)
          [1 + rng.below(4), rng.below(3), i],
      ],
    };
  }

  static String _line(Rng rng) =>
      const ['', 'a', 'b', 'ab', 'a b', '😀"'][rng.below(6)];

  /// Fits the replacements into [lineCount] lines, in order.
  static LineEdit _edit(Object? raw, int lineCount) {
    final result = <LineReplacement>[];
    var last = 1;
    for (final item in raw! as List<Object?>) {
      final [skip as int, length as int, lines as List<Object?>] =
          item! as List;
      final start = (last + skip).clamp(1, lineCount + 1);
      final end = (start + length).clamp(1, lineCount + 1);
      result.add(LineReplacement(LineRange(start, end), lines.cast()));
      last = end;
    }
    return LineEdit(result);
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final lines = (input['lines']! as List<Object?>).cast<String>();
    final text = StringText(lines.join('\n'));
    final e1 = _edit(input['e1'], lines.length);
    final e2 = _edit(input['e2'], lines.length);
    final [rangeStart, rangeLength] = (input['range']! as List<Object?>)
        .cast<int>();
    final range = LineRange.ofLength(rangeStart, rangeLength);
    final stringEdit = StringEdit(
      StringEditScenario.replacements(input['textEdit'], text.value.length),
    );
    LineEdit fromStringEdit() => LineEdit.fromStringEdit(stringEdit, text);
    final after = e1.apply(lines);
    return [
      '$e1',
      e1.isEmpty,
      after,
      '${e1.inverse(lines)}',
      attempt(() => '${e1.toEdit(text)}'),
      e1.serialize(),
      '${LineEdit.deserialize(e1.serialize())}',
      '${e1.newLineRanges}',
      [for (var i = 1; i <= lines.length + 1; i++) e1.mapLineNumber(i)],
      attempt(() => '${e1.mapLineRange(range)}'),
      attempt(() => '${e1.mapBackLineRange(range, lines)}'),
      e1.touches(e2),
      attempt(() => '${e2.rebase(e1)}'),
      e1.humanReadablePatch(lines),
      // Too few lines
      e1.humanReadablePatch(lines.sublist(lines.length ~/ 2)),
      attempt(() => '${fromStringEdit()}'),
      attempt(() => fromStringEdit().toEdit(text).apply(text.value)),
      attempt(
        () => LineEdit.createFromUnsorted([
          for (final item in input['unsorted']! as List<Object?>)
            if (item case [final int start, final int length, final int id])
              LineReplacement(LineRange.ofLength(start, length), ['$id']),
        ]).toString(),
      ),
      for (final r in e1.replacements) ...[
        '${r.toSingleTextEdit(text)}',
        '${r.toSingleEdit(text)}',
        '${r.toLineEdit()}',
        '${r.removeCommonSuffixPrefixLines(text)}',
        identical(r, r.removeCommonSuffixPrefixLines(text)),
      ],
    ];
  }
}
