// Not in upstream, which has no test of these classes.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:test/test.dart';

void main() {
  test('ViewLineConditions are equal if a line looks the same with them', () {
    const decoration = InlineDecoration(Range(1, 1, 1, 3), 'a', .regular);
    ViewLineConditions create({
      int lineNumber = 1,
      List<InlineDecoration> decorations = const [],
      EditorTextDirection textDirection = .ltr,
      bool hasVariableFonts = false,
      int tabSize = 4,
      bool mightContainRtl = false,
    }) => ViewLineConditions(
      lineNumber: lineNumber,
      // Each time another list
      inlineDecorations: [...decorations],
      textDirection: textDirection,
      hasVariableFonts: hasVariableFonts,
      tabSize: tabSize,
      mightContainRtl: mightContainRtl,
    );

    final plain = create();
    // Without decorations the place of the line is of no matter.
    for (final other in [create(), create(lineNumber: 2)]) {
      expect((other, other.hashCode), (plain, plain.hashCode));
    }
    final decorated = create(decorations: [decoration]);
    final same = create(decorations: [decoration]);
    expect((same, same.hashCode), (decorated, decorated.hashCode));
    // The part of the decoration in line 2 is another one.
    expect(create(lineNumber: 2, decorations: [decoration]), isNot(decorated));
    for (final other in [
      decorated,
      create(textDirection: .rtl),
      create(hasVariableFonts: true),
      create(tabSize: 5),
      create(mightContainRtl: true),
    ]) {
      expect(other, isNot(plain));
    }
  });

  group('OverviewRulerDecorationsGroup', () {
    OverviewRulerDecorationsGroup create({
      String color = '#ff0000',
      int zIndex = 1,
      List<(OverviewRulerLane, int, int)> lines = const [(.left, 1, 2)],
    }) {
      final group = OverviewRulerDecorationsGroup(.fromHex(color), zIndex);
      for (final (lane, from, to) in lines) {
        group.add(lane, from, to);
      }
      return group;
    }

    test('lines that touch are one part in their lane', () {
      expect(
        create(
          lines: [
            (.left, 1, 4),
            // Inside of the part before
            (.left, 2, 3),
            (.left, 5, 6),
            (.left, 8, 8),
            (.right, 9, 9),
          ],
        ).lines,
        [
          (lane: OverviewRulerLane.left, from: 1, to: 6),
          (lane: OverviewRulerLane.left, from: 8, to: 8),
          (lane: OverviewRulerLane.right, from: 9, to: 9),
        ],
      );
    });

    test('is in order by its place above the others, then by its color', () {
      final groups = [
        create(color: '#00ff00', zIndex: 2),
        create(color: '#ff0000'),
        create(color: '#0000ff', zIndex: 3),
        create(color: '#00ff00'),
      ]..sort();
      expect(
        [for (final group in groups) (group.zIndex, '${group.color}')],
        [(1, '#00ff00'), (1, '#ff0000'), (2, '#00ff00'), (3, '#0000ff')],
      );
    });

    test('looks like another one with the same color, place and lines', () {
      final group = create();
      expect(group.looksLike(create()), isTrue);
      expect(group.looksLike(create(color: '#00ff00')), isFalse);
      expect(group.looksLike(create(zIndex: 2)), isFalse);
      expect(group.looksLike(create(lines: [(.left, 1, 3)])), isFalse);
    });
  });
}
