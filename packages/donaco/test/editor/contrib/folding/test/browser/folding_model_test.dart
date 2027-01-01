// Upstream: src/vs/editor/contrib/folding/test/browser/foldingModel.test.ts
import 'package:donaco/src/editor/common/core/edit_operation.dart';
import 'package:donaco/src/editor/common/core/position.dart';
import 'package:donaco/src/editor/common/core/range.dart';
import 'package:donaco/src/editor/common/core/selection.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_model.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';
import 'test_decoration_provider.dart';

typedef ExpectedRegion = ({
  int startLineNumber,
  int endLineNumber,
  bool isCollapsed,
});

void main() {
  ExpectedRegion r(
    int startLineNumber,
    int endLineNumber, {
    bool isCollapsed = false,
  }) => (
    startLineNumber: startLineNumber,
    endLineNumber: endLineNumber,
    isCollapsed: isCollapsed,
  );

  ExpectedRegion describe(FoldingRegion region) => r(
    region.startLineNumber,
    region.endLineNumber,
    isCollapsed: region.isCollapsed,
  );

  void assertRegion(
    FoldingRegion? actual,
    ExpectedRegion? expected, [
    String? message,
  ]) => expect(
    actual == null ? null : describe(actual),
    expected,
    reason: message,
  );

  List<FoldingRegion> allOf(FoldingModel foldingModel) => [
    for (var i = 0; i < foldingModel.regions.length; i++)
      foldingModel.regions.toRegion(i),
  ];

  void assertFoldedRanges(
    FoldingModel foldingModel,
    List<ExpectedRegion> expectedRegions, [
    String? message,
  ]) => expect(
    [
      for (final region in allOf(foldingModel))
        if (region.isCollapsed) r(region.startLineNumber, region.endLineNumber),
    ],
    expectedRegions,
    reason: message,
  );

  void assertRegions(
    List<FoldingRegion> actual,
    List<ExpectedRegion> expectedRegions, [
    String? message,
  ]) => expect(actual.map(describe), expectedRegions, reason: message);

  void assertRanges(
    FoldingModel foldingModel,
    List<ExpectedRegion> expectedRegions,
  ) => assertRegions(allOf(foldingModel), expectedRegions);

  void assertDecorations(
    FoldingModel foldingModel,
    List<(int line, String type)> expectedDecorations,
  ) => expect(
    TestDecorationProvider(foldingModel.text).getDecorations(),
    expectedDecorations,
  );

  test('getRegionAtLine', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * Comment',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  void foo() {',
      /* 6*/ '    // comment {',
      /* 7*/ '  }',
      /* 8*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 3);
    final r2 = r(4, 7);
    final r3 = r(5, 6);

    assertRanges(foldingModel, [r1, r2, r3]);

    assertRegion(foldingModel.getRegionAtLine(1), r1, '1');
    assertRegion(foldingModel.getRegionAtLine(2), r1, '2');
    assertRegion(foldingModel.getRegionAtLine(3), r1, '3');
    assertRegion(foldingModel.getRegionAtLine(4), r2, '4');
    assertRegion(foldingModel.getRegionAtLine(5), r3, '5');
    assertRegion(foldingModel.getRegionAtLine(6), r3, '5');
    assertRegion(foldingModel.getRegionAtLine(7), r2, '6');
    assertRegion(foldingModel.getRegionAtLine(8), null, '7');
  });

  test('collapse', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * Comment',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  void foo() {',
      /* 6*/ '    // comment {',
      /* 7*/ '  }',
      /* 8*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 3);
    final r2 = r(4, 7);
    final r3 = r(5, 6);

    assertRanges(foldingModel, [r1, r2, r3]);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(1)!]);
    foldingModel.update(ranges);

    assertRanges(foldingModel, [r(1, 3, isCollapsed: true), r2, r3]);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(5)!]);
    foldingModel.update(ranges);

    assertRanges(foldingModel, [
      r(1, 3, isCollapsed: true),
      r2,
      r(5, 6, isCollapsed: true),
    ]);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(7)!]);
    foldingModel.update(ranges);

    assertRanges(foldingModel, [
      r(1, 3, isCollapsed: true),
      r(4, 7, isCollapsed: true),
      r(5, 6, isCollapsed: true),
    ]);
  });

  test('update', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * Comment',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  void foo() {',
      /* 6*/ '    // comment {',
      /* 7*/ '  }',
      /* 8*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 3);
    final r2 = r(4, 7);
    final r3 = r(5, 6);

    assertRanges(foldingModel, [r1, r2, r3]);
    foldingModel.toggleCollapseState([
      foldingModel.getRegionAtLine(2)!,
      foldingModel.getRegionAtLine(5)!,
    ]);

    textModel.applyEdits([
      SingleEditOperation.insert(const Position(4, 1), '//hello\n'),
    ]);

    foldingModel.update(computeRanges(textModel, offSide: false));

    assertRanges(foldingModel, [
      r(1, 3, isCollapsed: true),
      r(5, 8),
      r(6, 7, isCollapsed: true),
    ]);
  });

  test('delete', () {
    const lines = [
      /* 1*/ 'function foo() {',
      /* 2*/ '  switch (x) {',
      /* 3*/ '    case 1:',
      /* 4*/ '      //hello1',
      /* 5*/ '      break;',
      /* 6*/ '    case 2:',
      /* 7*/ '      //hello2',
      /* 8*/ '      break;',
      /* 9*/ '    case 3:',
      /* 10*/ '      //hello3',
      /* 11*/ '      break;',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 12);
    final r2 = r(2, 11);
    final r3 = r(3, 5);
    final r4 = r(6, 8);
    final r5 = r(9, 11);

    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);
    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(6)!]);

    textModel.applyEdits([
      const SingleEditOperation.delete(Range(6, 11, 9, 0)),
    ]);

    foldingModel.update(
      computeRanges(textModel, offSide: true),
      SelectedLines([const Selection(7, 1, 7, 1)]),
    );

    assertRanges(foldingModel, [r(1, 9), r(2, 8), r(3, 5), r(6, 8)]);
  });

  test('getRegionsInside', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * Comment',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  void foo() {',
      /* 6*/ '    // comment {',
      /* 7*/ '  }',
      /* 8*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 3);
    final r2 = r(4, 7);
    final r3 = r(5, 6);

    assertRanges(foldingModel, [r1, r2, r3]);
    final region1 = foldingModel.getRegionAtLine(r1.startLineNumber);
    final region2 = foldingModel.getRegionAtLine(r2.startLineNumber);
    final region3 = foldingModel.getRegionAtLine(r3.startLineNumber);

    assertRegions(foldingModel.getRegionsInside(null), [r1, r2, r3], '1');
    assertRegions(foldingModel.getRegionsInside(region1), [], '2');
    assertRegions(foldingModel.getRegionsInside(region2), [r3], '3');
    assertRegions(foldingModel.getRegionsInside(region3), [], '4');
  });

  test('getRegionsInsideWithLevel', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '    if (true) {',
      /* 9*/ '      return;',
      /* 10*/ '    }',
      /* 11*/ '  }',
      /* 12*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);

    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 11);
    final r3 = r(4, 10);
    final r4 = r(5, 6);
    final r5 = r(8, 9);

    final region1 = foldingModel.getRegionAtLine(r1.startLineNumber);
    final region2 = foldingModel.getRegionAtLine(r2.startLineNumber);
    final region3 = foldingModel.getRegionAtLine(r3.startLineNumber);

    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    assertRegions(
      foldingModel.getRegionsInside(null, (r, level) => level == 1),
      [r1, r2],
      '1',
    );
    assertRegions(
      foldingModel.getRegionsInside(null, (r, level) => level == 2),
      [r3],
      '2',
    );
    assertRegions(
      foldingModel.getRegionsInside(null, (r, level) => level == 3),
      [r4, r5],
      '3',
    );

    assertRegions(
      foldingModel.getRegionsInside(region2, (r, level) => level == 1),
      [r3],
      '4',
    );
    assertRegions(
      foldingModel.getRegionsInside(region2, (r, level) => level == 2),
      [r4, r5],
      '5',
    );
    assertRegions(
      foldingModel.getRegionsInside(region3, (r, level) => level == 1),
      [r4, r5],
      '6',
    );

    assertRegions(
      foldingModel.getRegionsInside(region2, (r, level) => r.hidesLine(9)),
      [r3, r5],
      '7',
    );

    assertRegions(
      foldingModel.getRegionsInside(region1, (r, level) => level == 1),
      [],
      '8',
    );
  });

  test('getRegionAtLine2', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ 'class A {',
      /* 3*/ '  void foo() {',
      /* 4*/ '    if (true) {',
      /* 5*/ '      //hello',
      /* 6*/ '    }',
      /* 7*/ '',
      /* 8*/ '  }',
      /* 9*/ '}',
      /* 10*/ '//#endregion',
      /* 11*/ '',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 10);
    final r2 = r(2, 8);
    final r3 = r(3, 7);
    final r4 = r(4, 5);

    assertRanges(foldingModel, [r1, r2, r3, r4]);

    assertRegions(foldingModel.getAllRegionsAtLine(1), [r1], '1');
    assertRegions(
      foldingModel.getAllRegionsAtLine(2),
      [r1, r2].reversed.toList(),
      '2',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(3),
      [r1, r2, r3].reversed.toList(),
      '3',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(4),
      [r1, r2, r3, r4].reversed.toList(),
      '4',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(5),
      [r1, r2, r3, r4].reversed.toList(),
      '5',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(6),
      [r1, r2, r3].reversed.toList(),
      '6',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(7),
      [r1, r2, r3].reversed.toList(),
      '7',
    );
    assertRegions(
      foldingModel.getAllRegionsAtLine(8),
      [r1, r2].reversed.toList(),
      '8',
    );
    assertRegions(foldingModel.getAllRegionsAtLine(9), [r1], '9');
    assertRegions(foldingModel.getAllRegionsAtLine(10), [r1], '10');
    assertRegions(foldingModel.getAllRegionsAtLine(11), [], '10');
  });

  test('setCollapseStateRecursivly', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 12);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    foldingModel.setCollapsedDown(isCollapsed: true, lineNumbers: [4]);
    assertFoldedRanges(foldingModel, [r3, r4, r5], '1');

    foldingModel.setCollapsedDown(isCollapsed: false, lineNumbers: [8]);
    assertFoldedRanges(foldingModel, [], '2');

    foldingModel.setCollapsedDown(isCollapsed: true, lineNumbers: [12]);
    assertFoldedRanges(foldingModel, [r2, r3, r4, r5], '1');

    foldingModel.setCollapsedDown(isCollapsed: false, lineNumbers: [7]);
    assertFoldedRanges(foldingModel, [r2], '1');

    foldingModel.setCollapsedDown(isCollapsed: false);
    assertFoldedRanges(foldingModel, [], '1');

    foldingModel.setCollapsedDown(isCollapsed: true);
    assertFoldedRanges(foldingModel, [r1, r2, r3, r4, r5], '1');
  });

  test('setCollapseStateAtLevel', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '  //#region',
      /* 14*/ '  const bar = 9;',
      /* 15*/ '  //#endregion',
      /* 16*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^\s*//#region$'),
        end: RegExp(r'^\s*//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 15);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    final r6 = r(13, 15);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5, r6]);

    foldingModel.setCollapsedAtLevel(
      1,
      isCollapsed: true,
      except: SelectedLines([]),
    );
    assertFoldedRanges(foldingModel, [r1, r2], '1');

    foldingModel.setCollapsedAtLevel(
      1,
      isCollapsed: false,
      except: SelectedLines([const Selection(5, 1, 5, 1)]),
    );
    assertFoldedRanges(foldingModel, [r2], '2');

    foldingModel.setCollapsedAtLevel(
      1,
      isCollapsed: false,
      except: SelectedLines([const Selection(1, 1, 1, 1)]),
    );
    assertFoldedRanges(foldingModel, [], '3');

    foldingModel.setCollapsedAtLevel(
      2,
      isCollapsed: true,
      except: SelectedLines([]),
    );
    assertFoldedRanges(foldingModel, [r3, r6], '4');

    foldingModel.setCollapsedAtLevel(
      2,
      isCollapsed: false,
      except: SelectedLines([
        const Selection(5, 1, 5, 1),
        const Selection(6, 1, 6, 1),
      ]),
    );
    assertFoldedRanges(foldingModel, [r3], '5');

    foldingModel.setCollapsedAtLevel(
      3,
      isCollapsed: true,
      except: SelectedLines([
        const Selection(4, 1, 4, 1),
        const Selection(9, 1, 9, 1),
      ]),
    );
    assertFoldedRanges(foldingModel, [r3, r4], '6');

    foldingModel.setCollapsedAtLevel(
      3,
      isCollapsed: false,
      except: SelectedLines([
        const Selection(4, 1, 4, 1),
        const Selection(9, 1, 9, 1),
      ]),
    );
    assertFoldedRanges(foldingModel, [r3], '7');
  });

  test('setCollapseStateLevelsDown', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 12);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    foldingModel.setCollapsedDown(
      isCollapsed: true,
      levels: 1,
      lineNumbers: [4],
    );
    assertFoldedRanges(foldingModel, [r3], '1');

    foldingModel.setCollapsedDown(
      isCollapsed: true,
      levels: 2,
      lineNumbers: [4],
    );
    assertFoldedRanges(foldingModel, [r3, r4, r5], '2');

    foldingModel.setCollapsedDown(
      isCollapsed: false,
      levels: 2,
      lineNumbers: [3],
    );
    assertFoldedRanges(foldingModel, [r4, r5], '3');

    foldingModel.setCollapsedDown(
      isCollapsed: false,
      levels: 2,
      lineNumbers: [2],
    );
    assertFoldedRanges(foldingModel, [r4, r5], '4');

    foldingModel.setCollapsedDown(
      isCollapsed: true,
      levels: 4,
      lineNumbers: [2],
    );
    assertFoldedRanges(foldingModel, [r1, r4, r5], '5');

    foldingModel.setCollapsedDown(
      isCollapsed: false,
      levels: 4,
      lineNumbers: [2, 3],
    );
    assertFoldedRanges(foldingModel, [], '6');
  });

  test('setCollapseStateLevelsUp', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 12);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    foldingModel.setCollapsedUp([4], isCollapsed: true, levels: 1);
    assertFoldedRanges(foldingModel, [r3], '1');

    foldingModel.setCollapsedUp([4], isCollapsed: true, levels: 2);
    assertFoldedRanges(foldingModel, [r2, r3], '2');

    foldingModel.setCollapsedUp([1, 3, 4], isCollapsed: false, levels: 4);
    assertFoldedRanges(foldingModel, [], '3');

    foldingModel.setCollapsedUp([10], isCollapsed: true, levels: 2);
    assertFoldedRanges(foldingModel, [r3, r5], '4');
  });

  test('setCollapseStateUp', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 12);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    foldingModel.setNextCollapsed([5], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r4], '1');

    foldingModel.setNextCollapsed([5], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r3, r4], '2');

    foldingModel.setNextCollapsed([4], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r2, r3, r4], '2');
  });

  test('setCollapseStateForMatchingLines', () {
    const lines = [
      /* 1*/ '/**',
      /* 2*/ ' * the class',
      /* 3*/ ' */',
      /* 4*/ 'class A {',
      /* 5*/ '  /**',
      /* 6*/ '   * the foo',
      /* 7*/ '   */',
      /* 8*/ '  void foo() {',
      /* 9*/ '    /*',
      /* 10*/ '     * the comment',
      /* 11*/ '     */',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 3);
    final r2 = r(4, 12);
    final r3 = r(5, 7);
    final r4 = r(8, 11);
    final r5 = r(9, 11);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    final regExp = RegExp('^\\s*${RegExp.escape('/*')}');
    foldingModel.setCollapsedForMatchingLines(regExp, isCollapsed: true);
    assertFoldedRanges(foldingModel, [r1, r3, r5], '1');
  });

  test('setCollapseStateForRest', () {
    const lines = [
      /* 1*/ '//#region',
      /* 2*/ '//#endregion',
      /* 3*/ 'class A {',
      /* 4*/ '  void foo() {',
      /* 5*/ '    if (true) {',
      /* 6*/ '        return;',
      /* 7*/ '    }',
      /* 8*/ '',
      /* 9*/ '    if (true) {',
      /* 10*/ '      return;',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(
      textModel,
      offSide: false,
      markers: FoldingMarkers(
        start: RegExp(r'^//#region$'),
        end: RegExp(r'^//#endregion$'),
      ),
    );
    foldingModel.update(ranges);

    final r1 = r(1, 2);
    final r2 = r(3, 12);
    final r3 = r(4, 11);
    final r4 = r(5, 6);
    final r5 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5]);

    foldingModel.setCollapsedForRest([5], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r1, r5], '1');

    foldingModel.setCollapsedForRest([5], isCollapsed: false);
    assertFoldedRanges(foldingModel, [], '2');

    foldingModel.setCollapsedForRest([1], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r2, r3, r4, r5], '3');

    foldingModel.setCollapsedForRest([3], isCollapsed: true);
    assertFoldedRanges(foldingModel, [r1, r2, r3, r4, r5], '3');
  });

  test('folding decoration', () {
    const lines = [
      /* 1*/ 'class A {',
      /* 2*/ '  void foo() {',
      /* 3*/ '    if (true) {',
      /* 4*/ '      hoo();',
      /* 5*/ '    }',
      /* 6*/ '  }',
      /* 7*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 6);
    final r2 = r(2, 5);
    final r3 = r(3, 4);

    assertRanges(foldingModel, [r1, r2, r3]);
    assertDecorations(foldingModel, [
      (1, 'expanded'),
      (2, 'expanded'),
      (3, 'expanded'),
    ]);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(2)!]);

    assertRanges(foldingModel, [r1, r(2, 5, isCollapsed: true), r3]);
    assertDecorations(foldingModel, [
      (1, 'expanded'),
      (2, 'collapsed'),
      (3, 'hidden'),
    ]);

    foldingModel.update(ranges);

    assertRanges(foldingModel, [r1, r(2, 5, isCollapsed: true), r3]);
    assertDecorations(foldingModel, [
      (1, 'expanded'),
      (2, 'collapsed'),
      (3, 'hidden'),
    ]);

    foldingModel.toggleCollapseState([foldingModel.getRegionAtLine(1)!]);

    assertRanges(foldingModel, [
      r(1, 6, isCollapsed: true),
      r(2, 5, isCollapsed: true),
      r3,
    ]);
    assertDecorations(foldingModel, [
      (1, 'collapsed'),
      (2, 'hidden'),
      (3, 'hidden'),
    ]);

    foldingModel.update(ranges);

    assertRanges(foldingModel, [
      r(1, 6, isCollapsed: true),
      r(2, 5, isCollapsed: true),
      r3,
    ]);
    assertDecorations(foldingModel, [
      (1, 'collapsed'),
      (2, 'hidden'),
      (3, 'hidden'),
    ]);

    foldingModel.toggleCollapseState([
      foldingModel.getRegionAtLine(1)!,
      foldingModel.getRegionAtLine(3)!,
    ]);

    assertRanges(foldingModel, [
      r1,
      r(2, 5, isCollapsed: true),
      r(3, 4, isCollapsed: true),
    ]);
    assertDecorations(foldingModel, [
      (1, 'expanded'),
      (2, 'collapsed'),
      (3, 'hidden'),
    ]);

    foldingModel.update(ranges);

    assertRanges(foldingModel, [
      r1,
      r(2, 5, isCollapsed: true),
      r(3, 4, isCollapsed: true),
    ]);
    assertDecorations(foldingModel, [
      (1, 'expanded'),
      (2, 'collapsed'),
      (3, 'hidden'),
    ]);
  });

  test('fold jumping', () {
    const lines = [
      /* 1*/ 'class A {',
      /* 2*/ '  void foo() {',
      /* 3*/ '    if (1) {',
      /* 4*/ '      a();',
      /* 5*/ '    } else if (2) {',
      /* 6*/ '      if (true) {',
      /* 7*/ '        b();',
      /* 8*/ '      }',
      /* 9*/ '    } else {',
      /* 10*/ '      c();',
      /* 11*/ '    }',
      /* 12*/ '  }',
      /* 13*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(1, 12);
    final r2 = r(2, 11);
    final r3 = r(3, 4);
    final r4 = r(5, 8);
    final r5 = r(6, 7);
    final r6 = r(9, 10);
    assertRanges(foldingModel, [r1, r2, r3, r4, r5, r6]);

    // Test jump to parent.
    expect(foldingModel.getParentFoldLine(7), 6);
    expect(foldingModel.getParentFoldLine(6), 5);
    expect(foldingModel.getParentFoldLine(5), 2);
    expect(foldingModel.getParentFoldLine(2), 1);
    expect(foldingModel.getParentFoldLine(1), null);

    // Test jump to previous.
    expect(foldingModel.getPreviousFoldLine(10), 9);
    expect(foldingModel.getPreviousFoldLine(9), 5);
    expect(foldingModel.getPreviousFoldLine(5), 3);
    expect(foldingModel.getPreviousFoldLine(3), null);
    // Test when not on a folding region start line.
    expect(foldingModel.getPreviousFoldLine(4), 3);
    expect(foldingModel.getPreviousFoldLine(7), 6);
    expect(foldingModel.getPreviousFoldLine(8), 6);

    // Test jump to next.
    expect(foldingModel.getNextFoldLine(3), 5);
    expect(foldingModel.getNextFoldLine(5), 9);
    expect(foldingModel.getNextFoldLine(9), null);
    // Test when not on a folding region start line.
    expect(foldingModel.getNextFoldLine(4), 5);
    expect(foldingModel.getNextFoldLine(7), 9);
    expect(foldingModel.getNextFoldLine(8), 9);
  });

  test('fold jumping issue #129503', () {
    const lines = [
      /* 1*/ '',
      /* 2*/ 'if True:',
      /* 3*/ '  print(1)',
      /* 4*/ 'if True:',
      /* 5*/ '  print(1)',
      /* 6*/ '',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);

    final ranges = computeRanges(textModel, offSide: false);
    foldingModel.update(ranges);

    final r1 = r(2, 3);
    final r2 = r(4, 6);
    assertRanges(foldingModel, [r1, r2]);

    // Test jump to next.
    expect(foldingModel.getNextFoldLine(1), 2);
    expect(foldingModel.getNextFoldLine(2), 4);
    expect(foldingModel.getNextFoldLine(3), 4);
    expect(foldingModel.getNextFoldLine(4), null);
    expect(foldingModel.getNextFoldLine(5), null);
    expect(foldingModel.getNextFoldLine(6), null);

    // Test jump to previous.
    expect(foldingModel.getPreviousFoldLine(1), null);
    expect(foldingModel.getPreviousFoldLine(2), null);
    expect(foldingModel.getPreviousFoldLine(3), 2);
    expect(foldingModel.getPreviousFoldLine(4), 2);
    expect(foldingModel.getPreviousFoldLine(5), 4);
    expect(foldingModel.getPreviousFoldLine(6), 4);
  });

  test(
    'removeManualRanges - cursor on manual range removes innermost only',
    () {
      const lines = [
        /* 1*/ 'class A {',
        /* 2*/ '  void foo() {',
        /* 3*/ '    if (true) {',
        /* 4*/ '      return;',
        /* 5*/ '    }',
        /* 6*/ '  }',
        /* 7*/ '}',
      ];

      final textModel = createTextModel(lines.join('\n'));
      addTearDown(textModel.dispose);
      final foldingModel = FoldingModel(
        textModel,
        TestDecorationProvider(textModel),
      );
      addTearDown(foldingModel.dispose);

      // Set up ranges: outer provider range + two nested manual ranges
      const ranges = [
        FoldRange(1, 6),
        FoldRange(2, 5, source: .userDefined),
        FoldRange(3, 4, source: .userDefined),
      ];
      foldingModel.update(.fromRanges(ranges));
      assertRanges(foldingModel, [r(1, 6), r(2, 5), r(3, 4)]);

      // Cursor on line 4 (inside innermost manual range 3-4): should remove only 3-4
      foldingModel.removeManualRanges([const Range(4, 1, 4, 1)]);
      assertRanges(foldingModel, [r(1, 6), r(2, 5)]);

      // Cursor on line 3 (inside remaining manual range 2-5): should remove only 2-5
      foldingModel.removeManualRanges([const Range(3, 1, 3, 1)]);
      assertRanges(foldingModel, [r(1, 6)]);
    },
  );

  test('removeManualRanges - cursor skips provider ranges to remove nearest manual range', () {
    const lines = [
      /* 1*/ 'class A {',
      /* 2*/ '  void foo() {',
      /* 3*/ '    return;',
      /* 4*/ '  }',
      /* 5*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);
    const ranges = [FoldRange(1, 5, source: .userDefined), FoldRange(2, 4)];
    foldingModel.update(.fromRanges(ranges));

    foldingModel.removeManualRanges([const Range(3, 1, 3, 1)]);
    assertRanges(foldingModel, [r(2, 4)]);
  });

  test(
    'removeManualRanges - cursor not on manual range removes all manual ranges',
    () {
      const lines = [
        /* 1*/ '// header',
        /* 2*/ 'class A {',
        /* 3*/ '  void foo() {',
        /* 4*/ '  }',
        /* 5*/ '}',
        /* 6*/ '// footer',
      ];

      final textModel = createTextModel(lines.join('\n'));
      addTearDown(textModel.dispose);
      final foldingModel = FoldingModel(
        textModel,
        TestDecorationProvider(textModel),
      );
      addTearDown(foldingModel.dispose);

      // Provider range at 2-4, manual range at 3-4
      const ranges = [FoldRange(2, 4), FoldRange(3, 4, source: .userDefined)];
      foldingModel.update(.fromRanges(ranges));
      assertRanges(foldingModel, [r(2, 4), r(3, 4)]);

      // A single-line selection outside manual ranges should preserve them
      foldingModel.removeManualRanges([const Range(6, 1, 6, 2)]);
      assertRanges(foldingModel, [r(2, 4), r(3, 4)]);

      // Cursor on line 6 (not inside any manual range): should remove all manual ranges
      foldingModel.removeManualRanges([const Range(6, 1, 6, 1)]);
      assertRanges(foldingModel, [r(2, 4)]);
    },
  );

  test('removeManualRanges - single-line selection removes all intersecting manual ranges', () {
    const lines = [
      /* 1*/ 'class A {',
      /* 2*/ '  void foo() {',
      /* 3*/ '    if (true) {',
      /* 4*/ '      return;',
      /* 5*/ '    }',
      /* 6*/ '  }',
      /* 7*/ '}',
    ];

    final textModel = createTextModel(lines.join('\n'));
    addTearDown(textModel.dispose);
    final foldingModel = FoldingModel(
      textModel,
      TestDecorationProvider(textModel),
    );
    addTearDown(foldingModel.dispose);
    const ranges = [
      FoldRange(1, 6),
      FoldRange(2, 5, source: .userDefined),
      FoldRange(3, 4, source: .userDefined),
    ];
    foldingModel.update(.fromRanges(ranges));

    foldingModel.removeManualRanges([const Range(4, 1, 4, 2)]);
    assertRanges(foldingModel, [r(1, 6)]);
  });

  test(
    'removeManualRanges - selection range removes intersecting manual ranges',
    () {
      const lines = [
        /* 1*/ 'class A {',
        /* 2*/ '  void foo() {',
        /* 3*/ '  }',
        /* 4*/ '  void bar() {',
        /* 5*/ '  }',
        /* 6*/ '}',
      ];

      final textModel = createTextModel(lines.join('\n'));
      addTearDown(textModel.dispose);
      final foldingModel = FoldingModel(
        textModel,
        TestDecorationProvider(textModel),
      );
      addTearDown(foldingModel.dispose);

      const ranges = [
        FoldRange(1, 5),
        FoldRange(2, 3, source: .userDefined),
        FoldRange(4, 5, source: .userDefined),
      ];
      foldingModel.update(.fromRanges(ranges));
      assertRanges(foldingModel, [r(1, 5), r(2, 3), r(4, 5)]);

      // Selection spanning lines 2-3: removes only the first manual range
      foldingModel.removeManualRanges([const Range(2, 1, 3, 1)]);
      assertRanges(foldingModel, [r(1, 5), r(4, 5)]);
    },
  );
}
