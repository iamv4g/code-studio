import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/js_number.dart';

import '../scenario.dart';
import 'string_edit.dart';

/// Covers `textEdit.ts`, `abstractText.ts` and `positionToOffset.ts`.
class TextEditScenario extends Scenario {
  const TextEditScenario();

  @override
  String get name => 'textEdit';

  @override
  Object? generate(Rng rng) {
    List<Object?> edit() => [
      for (var i = rng.below(5); i > 0; i--)
        [
          rng.below(1000),
          if (rng.below(3) == 0) null else rng.below(1000),
          StringEditScenario.text(rng, 4),
        ],
    ];
    List<int> position() => [rng.below(6), rng.below(8)];
    // The largest column stands for the end of a line.
    List<int> freePosition() => [
      1 + rng.below(4),
      if (rng.below(6) == 0) kMaxSafeInteger else 1 + rng.below(8),
    ];
    return {
      'text': StringEditScenario.text(rng, 16),
      'e1': edit(),
      'e2': edit(),
      'position': position(),
      'range': [...position(), ...position()],
      'offsets': [rng.below(1000), rng.below(1000)],
      // Any positions, also after the end of a line or of the text
      'free': [
        for (var i = rng.below(3); i > 0; i--)
          [
            [...freePosition(), ...freePosition()],
            StringEditScenario.text(rng, 4),
          ],
      ],
    };
  }

  static TextEdit _edit(Object? raw, StringText text) {
    final length = text.value.length;
    final result = <TextReplacement>[];
    var last = 0;
    for (final item in raw! as List<Object?>) {
      final [start as int, end as int?, newText as String] = item! as List;
      final from = last + StringEditScenario.pick(start, length - last);
      final to = end == null
          ? from
          : from + StringEditScenario.pick(end, length - from);
      result.add(
        TextReplacement(
          text.transformer.getRange(OffsetRange(from, to)),
          newText,
        ),
      );
      last = to;
    }
    return TextEdit(result);
  }

  static String _positionOrRange(PositionOrRange value) => switch (value) {
    MappedPosition(:final position) => '$position',
    MappedRange(:final range) => '$range',
  };

  static Object? _operation(SingleEditOperation operation) => [
    '${operation.range}',
    operation.text,
    operation.forceMoveMarkers,
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    List<int> numbers(String key) => (input[key]! as List<Object?>).cast();
    final s0 = StringText(input['text']! as String);
    final e1 = _edit(input['e1'], s0);
    final s1 = StringText(e1.apply(s0));
    final e2 = _edit(input['e2'], s1);
    final [line, column] = numbers('position');
    final [r0, r1, r2, r3] = numbers('range');
    final [o0, o1] = [
      for (final x in numbers('offsets')) x % (s0.value.length + 1),
    ];
    final position = Position(line, column);
    final range = Range(r0, r1, r2, r3);
    final offsets = o0 < o1 ? OffsetRange(o0, o1) : OffsetRange(o1, o0);
    final free = [
      for (final item in input['free']! as List<Object?>)
        if (item case [final List<Object?> range, final String text])
          TextReplacement(
            Range(
              range[0]! as int,
              range[1]! as int,
              range[2]! as int,
              range[3]! as int,
            ),
            text,
          ),
    ];
    final t = s0.transformer;
    return [
      '$e1',
      s1.value,
      '${e1.normalize()}',
      '${e1.compose(e2)}',
      '${e1.inverse(s0)}',
      '${e1.newRanges}',
      attempt(() => _positionOrRange(e1.mapPosition(position))),
      attempt(() => '${e1.mapRange(range)}'),
      attempt(() => _positionOrRange(e1.inverseMapPosition(position, s0))),
      attempt(() => '${e1.inverseMapRange(range, s0)}'),
      attempt(() => '${e1.toReplacement(s0)}'),
      attempt(() => '${TextReplacement.joinReplacements(e1.replacements, s0)}'),
      e1 == e2,
      e1 == TextEdit([...e1.replacements]),
      e1.toStringOn(s0),
      '${TextEdit.fromStringEdit(t.getStringEdit(e1), s0)}',
      '${t.getStringEdit(e1)}',
      '${t.getTextEdit(t.getStringEdit(e1))}',
      '${TextEdit.insert(position, 'x')} ${TextEdit.delete(range)} '
          '${TextEdit.replace(range, 'y')}',
      for (final r in e1.replacements) ...[
        r.isEmpty,
        _operation(r.toSingleEditOperation()),
        '${r.toEdit()}',
        '${r.extendToCoverRange(range, s0)}',
        '${r.extendToFullLine(s0)}',
        '${r.removeCommonPrefix(s0)}',
        '${r.removeCommonSuffix(s0)}',
        '${r.removeCommonPrefixAndSuffix(s0)}',
        r.isEffectiveDeletion(s0),
      ],
      '${TextReplacement.delete(range)}',
      _runFree(free, s0),
      _runText(s0, range, offsets),
      _runText(ArrayText(s0.lines), range, null),
      [
        [for (var i = 0; i <= s0.value.length + 1; i++) '${t.getPosition(i)}'],
        t.getOffset(position),
        '${t.getOffsetRange(range)}',
        '${t.getRange(offsets)}',
        '${t.getTextLength(offsets)}',
        '${t.textLength}',
        [
          for (var i = 1; i <= t.textLength.lineCount + 1; i++)
            t.getLineLength(i),
        ],
        t.text,
      ],
    ];
  }

  /// Replacements in any order.
  static Object? _runFree(List<TextReplacement> free, StringText text) {
    var errors = 0;
    final handler = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) => errors++;
    try {
      return [
        attempt(() => '${TextEdit.fromParallelReplacementsUnsorted(free)}'),
        attempt(() => TextEdit(free).apply(text)),
        errors,
      ];
    } finally {
      errorHandler.unexpectedErrorHandler = handler;
    }
  }

  static Object? _runText(
    AbstractText text,
    Range range,
    OffsetRange? offsets,
  ) {
    final lineCount = text.length.lineCount + 1;
    final inside = Range(
      range.startLineNumber.clamp(1, lineCount),
      range.startColumn,
      range.endLineNumber.clamp(1, lineCount),
      range.endColumn,
    );
    return [
      text.value,
      text.getValueOfRange(inside),
      '${text.length}',
      '${text.endPositionExclusive}',
      '${text.lineRange}',
      if (offsets != null) text.getValueOfOffsetRange(offsets),
      [
        for (var i = 1; i <= lineCount; i++) ...[
          text.getLineLength(i),
          text.getLineAt(i),
        ],
      ],
      text.lines,
      text.getLinesOfRange(
        LineRange(inside.startLineNumber, inside.endLineNumber + 1),
      ),
      text.equals(StringText(text.value)),
      text.equals(StringText('${text.value}x')),
    ];
  }
}
