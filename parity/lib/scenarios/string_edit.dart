import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/core/edits/array_edit.dart';

import '../scenario.dart';

/// Covers `stringEdit.ts`, `edit.ts`, `arrayEdit.ts` and `lengthEdit.ts`.
class StringEditScenario extends Scenario {
  const StringEditScenario();

  static const _parts = [
    'a',
    'b',
    'a',
    'b',
    'c',
    '\n',
    '\r\n',
    '😀',
    '"',
    r'\',
    '\x01',
  ];

  static String text(Rng rng, int max) => [
    for (var i = rng.below(max); i > 0; i--) _parts[rng.below(_parts.length)],
  ].join();

  /// Offsets as numbers of any size, which [replacements] fits into a text, because
  /// the text of the second edit is a result of the first.
  static List<Object?> _rawEdit(Rng rng) => [
    for (var i = rng.below(5); i > 0; i--)
      [
        rng.below(1000),
        // Often an insertion
        if (rng.below(3) == 0) null else rng.below(1000),
        text(rng, 4),
      ],
  ];

  @override
  String get name => 'stringEdit';

  @override
  Object? generate(Rng rng) {
    final invalid = rng.below(20) == 0;
    return {
      'text': text(rng, 14),
      'e1': _rawEdit(rng),
      'e2': _rawEdit(rng),
      'e3': _rawEdit(rng),
      'ranges': [for (var i = rng.below(4) * 2; i > 0; i--) rng.below(16)],
      'eol': rng.below(2) == 0 ? '\n' : '\r\n',
      // Replacements in any order, which the constructor may reject
      'unsorted': [
        for (var i = invalid ? rng.below(4) : 0; i > 0; i--)
          [rng.below(8), rng.below(4), text(rng, 3)],
      ],
    };
  }

  /// A number from 0 to [max], so that the end of a text is reached, but small
  /// ones are more frequent to leave room for the next replacement.
  static int pick(int number, int max) =>
      number % (max + 1) ~/ (1 + number % 3);

  /// Spreads the replacements over a text of [length], in order. Those that
  /// end where the next one starts are frequent.
  static List<StringReplacement> replacements(Object? raw, int length) {
    final result = <StringReplacement>[];
    var last = 0;
    for (final item in raw! as List<Object?>) {
      final [start as int, end as int?, text as String] = item! as List;
      final from = last + pick(start, length - last);
      final to = end == null ? from : from + pick(end, length - from);
      result.add(StringReplacement(OffsetRange(from, to), text));
      last = to;
    }
    return result;
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final s0 = input['text']! as String;
    final e1 = StringEdit(replacements(input['e1'], s0.length));
    final s1 = e1.apply(s0);
    final e2 = StringEdit(replacements(input['e2'], s1.length));
    final other = StringEdit(replacements(input['e3'], s0.length));
    final offsets = (input['ranges']! as List<Object?>).cast<int>();
    final sorted = [...offsets]..sort();
    final ranges = [
      for (var i = 0; i < sorted.length; i += 2)
        OffsetRange(sorted[i], sorted[i + 1]),
    ];
    final eol = input['eol']! as String;
    final split = e1.decomposeSplit((r) => r.newText.length.isOdd);
    final swapped = e1.trySwap(e2);
    return [
      '$e1',
      s1,
      attempt(
        () => StringEdit([
          for (final item in input['unsorted']! as List<Object?>)
            if (item case [
              final int start,
              final int length,
              final String text,
            ])
              StringReplacement(
                OffsetRange.ofStartAndLength(start, length),
                text,
              ),
        ]).toString(),
      ),
      '${e1.inverse(s0)}',
      '${e1.normalize()}',
      '${e1.compose(e2)}',
      '${e1.newRanges}',
      e1.joinedReplaceRange?.toString(),
      e1.isEmpty,
      e1.lengthDelta,
      e1.getNewDataLength(s0.length),
      [
        for (var i = 0; i <= s0.length + 1; i++) ...[
          e1.applyToOffset(i),
          e1.applyToOffsetOrNull(i),
        ],
      ],
      [for (var i = 0; i <= s1.length + 1; i++) e1.applyInverseToOffset(i)],
      for (final range in ranges) ...[
        '${e1.applyToOffsetRange(range)}',
        e1.applyToOffsetRangeOrNull(range)?.toString(),
      ],
      '${split.e1} ${split.e2}',
      if (swapped != null) '${swapped.e1} ${swapped.e2}',
      '${e1.rebaseSkipConflicting(other)}',
      e1.tryRebase(other)?.toString(),
      e1 == other,
      e1.normalize() == other.normalize(),
      e1 == StringEdit.fromJson(e1.toJson()),
      e1.toJson(),
      e1.isNeutralOn(s0),
      '${e1.removeCommonSuffixPrefix(s0)}',
      '${e1.removeCommonSuffixAndPrefix(s0)}',
      '${e1.normalizeEol(eol)}',
      '${e1.normalizeOnSource(s0)}',
      e1.applyOnText(StringText(s0)).value,
      '${StringEdit.parse('$e1')}',
      BaseStringEdit.composeOrNull<StringReplacement, StringEdit>([e1, e2])
          ?.toString(),
      '${StringEdit.composeAll([e1, e2])} ${StringEdit.composeAll([])}',
      attempt(
        () => StringEdit.composeSequentialReplacements([
          ...e1.replacements.reversed,
          ...e2.replacements,
        ]).toString(),
      ),
      '${applyEditsToRanges(ranges, e1)}',
      '${StringEdit.single(StringReplacement.insert(1, eol))} '
          '${StringEdit.insert(1, eol)} ${StringEdit.replace(OffsetRange(0, 1), eol)} '
          '${StringEdit.delete(OffsetRange(1, 2))}',
      for (final r in e1.replacements) ...[
        r.replace(s0),
        r.isNeutralOn(s0),
        r.lengthDelta,
        r.isEmpty,
        '${r.rangeAfterReplace}',
        '${r.toEdit()}',
        '${r.delta(3)}',
      ],
      _runAnnotated(e1, e2),
      _runLengths(e1, e2, s0),
      _runArrays(e1, e2, s0),
    ];
  }

  /// Joins data of the same parity only.
  static Object? _runAnnotated(StringEdit e1, StringEdit e2) {
    final a1 = e1.mapData((r) => _Data(r.newLength));
    final a2 = e2.mapData((r) => _Data(r.newLength));
    String describe(AnnotatedStringEdit<_Data> edit) =>
        '$edit ${[for (final r in edit.replacements) r.data.value]}';
    final first = a1.replacements.firstOrNull;
    return [
      describe(a1.normalize()),
      describe(a1.compose(a2)),
      describe(AnnotatedStringEdit.composeAll([a1, a2])),
      describe(AnnotatedStringEdit.composeAll([])),
      '${a1.toStringEdit()} ${a1.toStringEdit((r) => r.data.value.isEven)}',
      a1 == a1.normalize(),
      if (first != null) ...[
        describe(AnnotatedStringEdit.single(first)),
        describe(
          AnnotatedStringEdit.replace(OffsetRange(0, 1), 'x', first.data),
        ),
        describe(AnnotatedStringEdit.insert(1, 'x', first.data)),
        describe(AnnotatedStringEdit.delete(OffsetRange(0, 1), first.data)),
      ],
      '${e1.mapData((r) => VoidEditData()).normalize()}',
    ];
  }

  static Object? _runLengths(StringEdit e1, StringEdit e2, String s0) {
    final l1 = LengthEdit.fromEdit(e1);
    final l2 = LengthEdit.fromEdit(e2);
    Edit<AnnotationReplacement<int>> annotated(StringEdit edit) => Edit([
      for (final r in edit.replacements)
        AnnotationReplacement(r.replaceRange, r.newLength, r.newLength % 2),
    ]);
    String describe(Edit<AnnotationReplacement<int>> edit) =>
        '$edit ${[for (final r in edit.replacements) r.annotation]}';
    return [
      '$l1',
      '${l1.compose(l2)}',
      '${LengthEdit.composeAll([l1, l2])} ${LengthEdit.composeAll([])}',
      '${l1.inverse()}',
      l1.applyArray(s0.codeUnits, -1),
      l1 == l1.inverse().inverse(),
      l1 == l2,
      '${LengthEdit.single(LengthReplacement.create(1, 3, 5))} '
          '${LengthEdit.insert(1, 2)} ${LengthEdit.replace(OffsetRange(0, 1), 3)} '
          '${LengthEdit.delete(OffsetRange(1, 2))}',
      describe(annotated(e1).normalize()),
      describe(annotated(e1).compose(annotated(e2))),
      annotated(e1) == annotated(e2),
      describe(Edit.single(AnnotationReplacement(OffsetRange(0, 1), 2, 3))),
    ];
  }

  static Object? _runArrays(StringEdit e1, StringEdit e2, String s0) {
    ArrayEdit<int> toArrayEdit(StringEdit edit) => ArrayEdit([
      for (final r in edit.replacements)
        ArrayReplacement(r.replaceRange, r.newText.codeUnits),
    ]);
    List<Object?> describe(ArrayEdit<int> edit) => [
      for (final r in edit.replacements) ['${r.replaceRange}', r.newValue],
    ];
    final a1 = toArrayEdit(e1);
    final a2 = toArrayEdit(e2);
    return [
      a1.apply(s0.codeUnits),
      describe(a1.compose(a2)),
      describe(a1.inverse(s0.codeUnits)),
      a1 == a2,
      a1 == toArrayEdit(e1),
      describe(ArrayEdit.single(ArrayReplacement(OffsetRange(0, 1), [1]))),
      describe(ArrayEdit.insert(1, [2])),
      describe(ArrayEdit.replace(OffsetRange(0, 1), [3])),
      describe(ArrayEdit.delete(OffsetRange(1, 2))),
    ];
  }
}

class _Data(final int value) implements IEditData<_Data> {
  @override
  _Data? join(_Data other) =>
      value.isEven == other.value.isEven ? _Data(value + other.value) : null;
}
