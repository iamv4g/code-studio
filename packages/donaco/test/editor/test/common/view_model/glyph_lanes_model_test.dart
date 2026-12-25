// Upstream: src/vs/editor/test/common/viewModel/glyphLanesModel.test.ts
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/view_model/glyph_lanes_model.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

void main() {
  late GlyphMarginLanesModel model;
  setUp(() => model = GlyphMarginLanesModel(10));

  Range lineRange(int startLineNumber, int endLineNumber) =>
      Range(startLineNumber, 1, endLineNumber, 1);
  void assertLines(int fromLine, List<List<GlyphMarginLane>> expected) =>
      expect([
        for (var i = 0; i < expected.length; i++)
          model.getLanesAtLine(fromLine + i),
      ], expected);

  group('GlyphLanesModel', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('handles empty', () {
      expect(model.requiredLanes, 1);
      assertLines(1, [
        [.center],
      ]);
    });

    test('works with a single line range', () {
      model.push(.left, lineRange(2, 3));
      expect(model.requiredLanes, 1);
      assertLines(1, [
        [.center], // 1
        [.left], // 2
        [.left], // 3
        [.center], // 4
        [.center], // 5
      ]);
    });

    test('persists ranges', () {
      model.push(.left, lineRange(2, 3), persist: true);
      expect(model.requiredLanes, 1);
      assertLines(1, [
        [.left], // 1
        [.left], // 2
        [.left], // 3
        [.left], // 4
        [.left], // 5
      ]);
    });

    test('handles overlaps', () {
      model
        ..push(.left, lineRange(6, 9))
        ..push(.right, lineRange(5, 7))
        ..push(.center, lineRange(7, 8));
      expect(model.requiredLanes, 3);
      assertLines(5, [
        [.right], // 5
        [.left, .right], // 6
        [.left, .center, .right], // 7
        [.left, .center], // 8
        [.left], // 9
        [.center], // 10
      ]);
    });
  });

  group('not in upstream', () {
    test('reset keeps only the lanes that every line has', () {
      model
        ..push(.left, lineRange(1, 1), persist: true)
        ..push(.right, lineRange(1, 10));
      expect(model.requiredLanes, 2);
      for (final maxLine in [5, 10, 11]) {
        model.reset(maxLine);
        expect(model.requiredLanes, 1);
        assertLines(1, List.filled(maxLine, [.left]));
        model.push(.center, lineRange(maxLine, maxLine));
        assertLines(maxLine, [
          [.left, .center],
        ]);
        expect(model.requiredLanes, 2);
      }
    });

    test('the last line has lanes, and one behind it only the persistent '
        'ones', () {
      model.push(.right, lineRange(9, 20));
      assertLines(9, [
        [.right], // 9
        [.right], // 10
        [.center], // 11
      ]);
      model
        ..reset(12)
        ..push(.right, lineRange(12, 20));
      assertLines(12, [
        [.right], // 12
        [.center], // 13
      ]);
    });

    test('a range behind the last line only adds the persistent lane', () {
      model
        ..push(.right, lineRange(20, 21))
        ..push(.left, lineRange(20, 21), persist: true)
        ..reset(10);
      assertLines(9, [
        [.left], // 9
        [.left], // 10
      ]);
      model
        ..push(.center, lineRange(20, 21), persist: true)
        ..reset(10);
      expect(model.requiredLanes, 1);
      model.push(.left, lineRange(20, 21));
      expect(model.requiredLanes, 2);
    });
  });
}
