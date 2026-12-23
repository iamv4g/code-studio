import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/tokens/annotations.dart';

import '../scenario.dart';
import 'string_edit.dart';

/// Covers `annotations.ts`.
class AnnotationsScenario extends Scenario {
  const AnnotationsScenario();

  /// Ranges as the gap before them and their length, with a value or null.
  static List<Object?> _ranges(Rng rng, int max) => [
    for (var i = rng.below(max); i > 0; i--)
      [
        rng.below(4),
        if (rng.below(6) == 0) 0 else 1 + rng.below(4),
        if (rng.below(4) == 0) null else '$i',
      ],
  ];

  @override
  String get name => 'annotations';

  @override
  Object? generate(Rng rng) => {
    'annotations': _ranges(rng, 7),
    'update': _ranges(rng, 4),
    'rebased': _ranges(rng, 4),
    'edits': [
      for (var i = 1 + rng.below(3); i > 0; i--)
        [
          for (var j = rng.below(4); j > 0; j--)
            [
              rng.below(1000),
              if (rng.below(3) == 0) null else rng.below(1000),
              const ['', 'a', 'bcd', ''][rng.below(4)],
            ],
        ],
    ],
    'queries': [
      for (var i = 0; i < 4; i++) [rng.below(24), rng.below(6)],
    ],
  };

  static List<Annotation<String?>> _parse(Object? raw) {
    var end = 0;
    return [
      for (final item in raw! as List<Object?>)
        if (item case [final int gap, final int length, final String? value])
          Annotation(OffsetRange(end + gap, end = end + gap + length), value),
    ];
  }

  static List<Object?> _show(List<Annotation<String?>> annotations) => [
    for (final Annotation(:range, :annotation) in annotations)
      [range.start, range.endExclusive, annotation],
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final string = AnnotatedString([
      for (final Annotation(:range, :annotation) in _parse(
        input['annotations'],
      ))
        Annotation(range, annotation ?? 'none'),
    ]);
    final copy = string.clone();
    final rebased = AnnotationsUpdate(_parse(input['rebased']));
    final result = <Object?>[];

    /// Whether upstream counts from the end of the list, because the first
    /// annotation is empty and at [start]; see port/notes/model.md.
    bool isLeftOut(int start) {
      final first = string.getAllAnnotations().firstOrNull?.range;
      return first != null && first.isEmpty && first.start == start;
    }

    void set(AnnotationsUpdate<String> update) {
      for (final annotation in update.annotations) {
        if (!isLeftOut(annotation.range.start)) {
          string.setAnnotations(AnnotationsUpdate([annotation]));
        }
      }
    }

    void query() {
      for (final item in input['queries']! as List<Object?>) {
        final [start as int, length as int] = item! as List<Object?>;
        if (isLeftOut(start)) continue;
        result.add(
          _show(
            string.getAnnotationsIntersecting(
              OffsetRange.ofStartAndLength(start, length),
            ),
          ),
        );
      }
    }

    query();
    set(AnnotationsUpdate(_parse(input['update'])));
    result.add(_show(string.getAllAnnotations()));
    query();
    for (final raw in input['edits']! as List<Object?>) {
      final edit = StringEdit(StringEditScenario.replacements(raw, 24));
      result
        ..add(_show(string.applyEdit(edit)))
        ..add(_show(string.getAllAnnotations()));
      rebased.rebase(edit);
      result.add(_show(rebased.annotations));
    }
    set(rebased);
    return [
      ...result,
      _show(string.getAllAnnotations()),
      _show(copy.getAllAnnotations()),
    ];
  }
}
