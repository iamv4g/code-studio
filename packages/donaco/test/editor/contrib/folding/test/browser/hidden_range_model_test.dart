// Upstream: src/vs/editor/contrib/folding/test/browser/hiddenRangeModel.test.ts
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/hidden_range_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';
import 'test_decoration_provider.dart';

void main() {
  (int, int) r(int startLineNumber, int endLineNumber) =>
      (startLineNumber, endLineNumber);

  void assertRanges(List<Range> actual, List<(int, int)> expectedRegions) =>
      expect([
        for (final range in actual)
          (range.startLineNumber, range.endLineNumber),
      ], expectedRegions);

  test('hasRanges', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * Comment',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  void foo() {',
      /* 6*/ '    if (true) {',
      /* 7*/ '      //hello',
      /* 8*/ '    }',
      /* 9*/ '  }',
      /* 10*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);
    final hiddenRangeModel = HiddenRangeModel(foldingModel);
    addTearDown(hiddenRangeModel.dispose);
    expect(hiddenRangeModel.hiddenRanges.isNotEmpty, false);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    foldingModel.toggleCollapseState([
      foldingModel.getRegionAtLine(1)!,
      foldingModel.getRegionAtLine(6)!,
    ]);
    assertRanges(hiddenRangeModel.hiddenRanges, [r(2, 3), r(7, 7)]);

    expect(hiddenRangeModel.hiddenRanges.isNotEmpty, true);
    expect(hiddenRangeModel.isHidden(1), false);
    expect(hiddenRangeModel.isHidden(2), true);
    expect(hiddenRangeModel.isHidden(3), true);
    expect(hiddenRangeModel.isHidden(4), false);
    expect(hiddenRangeModel.isHidden(5), false);
    expect(hiddenRangeModel.isHidden(6), false);
    expect(hiddenRangeModel.isHidden(7), true);
    expect(hiddenRangeModel.isHidden(8), false);
    expect(hiddenRangeModel.isHidden(9), false);
    expect(hiddenRangeModel.isHidden(10), false);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(4)!]);
    assertRanges(hiddenRangeModel.hiddenRanges, [r(2, 3), r(5, 9)]);

    expect(hiddenRangeModel.hiddenRanges.isNotEmpty, true);
    expect(hiddenRangeModel.isHidden(1), false);
    expect(hiddenRangeModel.isHidden(2), true);
    expect(hiddenRangeModel.isHidden(3), true);
    expect(hiddenRangeModel.isHidden(4), false);
    expect(hiddenRangeModel.isHidden(5), true);
    expect(hiddenRangeModel.isHidden(6), true);
    expect(hiddenRangeModel.isHidden(7), true);
    expect(hiddenRangeModel.isHidden(8), true);
    expect(hiddenRangeModel.isHidden(9), true);
    expect(hiddenRangeModel.isHidden(10), false);

    foldingModel.toggleCollapseState([
      foldingModel.getRegionAtLine(1)!,
      foldingModel.getRegionAtLine(6)!,
      foldingModel.getRegionAtLine(4)!,
    ]);
    assertRanges(hiddenRangeModel.hiddenRanges, []);
    expect(hiddenRangeModel.hiddenRanges.isNotEmpty, false);
    expect(hiddenRangeModel.isHidden(1), false);
    expect(hiddenRangeModel.isHidden(2), false);
    expect(hiddenRangeModel.isHidden(3), false);
    expect(hiddenRangeModel.isHidden(4), false);
    expect(hiddenRangeModel.isHidden(5), false);
    expect(hiddenRangeModel.isHidden(6), false);
    expect(hiddenRangeModel.isHidden(7), false);
    expect(hiddenRangeModel.isHidden(8), false);
    expect(hiddenRangeModel.isHidden(9), false);
    expect(hiddenRangeModel.isHidden(10), false);
  });
}
