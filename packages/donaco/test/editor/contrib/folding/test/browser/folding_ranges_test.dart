// Upstream: src/vs/editor/contrib/folding/test/browser/foldingRanges.test.ts
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/indent_range_provider.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:test/test.dart';

import '../../../../test/common/test_text_model.dart';

final markers = FoldingMarkers(
  start: RegExp(r'^#region$'),
  end: RegExp(r'^#endregion$'),
);

/// More make upstream throw.
const kMaxFoldingRegions = 0xFFFF;

void main() {
  FoldRange foldRange(
    int from,
    int to, {
    bool isCollapsed = false,
    FoldSource source = .provider,
    FoldingRangeKind? kind,
  }) =>
      FoldRange(from, to, kind: kind, isCollapsed: isCollapsed, source: source);

  test('test max folding regions', () {
    final lines = <String>[];
    final nRegions = kMaxFoldingRegions;
    final collector = RegionCollector(
      FoldingLimit(() => kMaxFoldingRegions),
      levels: 1000,
      isReversed: true,
    );
    for (var i = 0; i < nRegions; i++) {
      final startLineNumber = lines.length;
      lines.add('#region');
      final endLineNumber = lines.length;
      lines.add('#endregion');
      collector.add(startLineNumber, endLineNumber, level: 0);
    }
    final model = createTextModel(lines.join('\n'));
    final actual = collector.finish();
    expect(actual.length, nRegions, reason: 'len');
    model.dispose();
  });

  test('findRange', () {
    const lines = [
      /* 1*/ '#region',
      /* 2*/ '#endregion',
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
    final actual = computeRanges(textModel, offSide: false, markers: markers);
    // let r0 = r(1, 2);
    // let r1 = r(3, 12);
    // let r2 = r(4, 11);
    // let r3 = r(5, 6);
    // let r4 = r(9, 10);

    expect(actual.findRange(1), 0, reason: '1');
    expect(actual.findRange(2), 0, reason: '2');
    expect(actual.findRange(3), 1, reason: '3');
    expect(actual.findRange(4), 2, reason: '4');
    expect(actual.findRange(5), 3, reason: '5');
    expect(actual.findRange(6), 3, reason: '6');
    expect(actual.findRange(7), 2, reason: '7');
    expect(actual.findRange(8), 2, reason: '8');
    expect(actual.findRange(9), 4, reason: '9');
    expect(actual.findRange(10), 4, reason: '10');
    expect(actual.findRange(11), 2, reason: '11');
    expect(actual.findRange(12), 1, reason: '12');
    expect(actual.findRange(13), -1, reason: '13');
  });

  test('setCollapsed', () {
    final lines = <String>[];
    final nRegions = 500;
    for (var i = 0; i < nRegions; i++) {
      lines.add('#region');
    }
    for (var i = 0; i < nRegions; i++) {
      lines.add('#endregion');
    }
    final model = createTextModel(lines.join('\n'));
    final actual = computeRanges(model, offSide: false, markers: markers);
    expect(actual.length, nRegions, reason: 'len');
    for (var i = 0; i < nRegions; i++) {
      actual.setCollapsed(i, isCollapsed: i % 3 == 0);
    }
    for (var i = 0; i < nRegions; i++) {
      expect(actual.isCollapsed(i), i % 3 == 0, reason: 'line$i');
    }
    model.dispose();
  });

  test('sanitizeAndMerge1', () {
    final regionSet1 = [
      foldRange(0, 100), // invalid, should be removed
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('A'),
      ), // valid
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('Z'),
      ), // invalid, duplicate start
      foldRange(10, 10, isCollapsed: false), // invalid, should be removed
      foldRange(
        20,
        80,
        isCollapsed: false,
        source: .provider,
        kind: const .new('C1'),
      ), // valid inside 'B'
      foldRange(
        22,
        80,
        isCollapsed: true,
        source: .provider,
        kind: const .new('D1'),
      ), // valid inside 'C1'
      foldRange(90, 101), // invalid, should be removed
    ];
    final regionSet2 = [
      foldRange(20, 80, isCollapsed: true), // should merge with C1
      foldRange(18, 80, isCollapsed: true), // invalid, out of order
      foldRange(
        21,
        81,
        isCollapsed: true,
        source: .provider,
        kind: const .new('Z'),
      ), // invalid, overlapping
      foldRange(
        22,
        80,
        isCollapsed: true,
        source: .provider,
        kind: const .new('D2'),
      ), // should merge with D1
    ];
    final result = FoldingRegions.fromRanges(regionSet1)
        .mergeWith(.fromRanges(regionSet2), lineCount: 100);
    expect(result.length, 3, reason: 'result length1');
    expect(
      result.toFoldRange(0),
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('A'),
      ),
      reason: 'A1',
    );
    expect(
      result.toFoldRange(1),
      foldRange(
        20,
        80,
        isCollapsed: true,
        source: .provider,
        kind: const .new('C1'),
      ),
      reason: 'C1',
    );
    expect(
      result.toFoldRange(2),
      foldRange(
        22,
        80,
        isCollapsed: true,
        source: .provider,
        kind: const .new('D1'),
      ),
      reason: 'D1',
    );
  });

  test('sanitizeAndMerge2', () {
    final regionSet1 = [
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ), // valid
      foldRange(
        2,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a2'),
      ), // valid
      foldRange(
        3,
        19,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a3'),
      ), // valid
      foldRange(
        20,
        71,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a4'),
      ), // overlaps b3
      foldRange(
        21,
        29,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a5'),
      ), // valid
      foldRange(
        81,
        91,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a6'),
      ), // overlaps b4
    ];
    final regionSet2 = [
      foldRange(
        30,
        39,
        isCollapsed: true,
        source: .provider,
        kind: const .new('b1'),
      ), // valid, will be recovered
      foldRange(
        40,
        49,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b2'),
      ), // valid
      foldRange(
        50,
        100,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b3'),
      ), // overlaps a4
      foldRange(
        80,
        90,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b4'),
      ), // overlaps a6
      foldRange(
        92,
        100,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b5'),
      ), // valid
    ];
    final result = FoldingRegions.fromRanges(regionSet1)
        .mergeWith(.fromRanges(regionSet2), lineCount: 100);
    expect(result.length, 9, reason: 'result length1');
    expect(
      result.toFoldRange(0),
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ),
      reason: 'P1',
    );
    expect(
      result.toFoldRange(1),
      foldRange(
        2,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a2'),
      ),
      reason: 'P2',
    );
    expect(
      result.toFoldRange(2),
      foldRange(
        3,
        19,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a3'),
      ),
      reason: 'P3',
    );
    expect(
      result.toFoldRange(3),
      foldRange(
        21,
        29,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a5'),
      ),
      reason: 'P4',
    );
    expect(
      result.toFoldRange(4),
      foldRange(
        30,
        39,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b1'),
      ),
      reason: 'P5',
    );
    expect(
      result.toFoldRange(5),
      foldRange(
        40,
        49,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b2'),
      ),
      reason: 'P6',
    );
    expect(
      result.toFoldRange(6),
      foldRange(
        50,
        100,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b3'),
      ),
      reason: 'P7',
    );
    expect(
      result.toFoldRange(7),
      foldRange(
        80,
        90,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b4'),
      ),
      reason: 'P8',
    );
    expect(
      result.toFoldRange(8),
      foldRange(
        92,
        100,
        isCollapsed: true,
        source: .userDefined,
        kind: const .new('b5'),
      ),
      reason: 'P9',
    );
  });

  test('sanitizeAndMerge3', () {
    final regionSet1 = [
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ), // valid
      foldRange(
        10,
        29,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a2'),
      ), // matches manual hidden
      foldRange(
        35,
        39,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('a3'),
      ), // valid
    ];
    final regionSet2 = [
      foldRange(
        10,
        29,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b1'),
      ), // matches a
      foldRange(
        20,
        28,
        isCollapsed: true,
        source: .provider,
        kind: const .new('b2'),
      ), // should remain
      foldRange(
        30,
        39,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b3'),
      ), // should remain
    ];
    final result = FoldingRegions.fromRanges(regionSet1)
        .mergeWith(.fromRanges(regionSet2), lineCount: 100);
    expect(result.length, 5, reason: 'result length3');
    expect(
      result.toFoldRange(0),
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ),
      reason: 'R1',
    );
    expect(
      result.toFoldRange(1),
      foldRange(
        10,
        29,
        isCollapsed: true,
        source: .provider,
        kind: const .new('a2'),
      ),
      reason: 'R2',
    );
    expect(
      result.toFoldRange(2),
      foldRange(
        20,
        28,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b2'),
      ),
      reason: 'R3',
    );
    expect(
      result.toFoldRange(3),
      foldRange(
        30,
        39,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b3'),
      ),
      reason: 'R3',
    );
    expect(
      result.toFoldRange(4),
      foldRange(
        35,
        39,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('a3'),
      ),
      reason: 'R4',
    );
  });

  test('sanitizeAndMerge4', () {
    final regionSet1 = [
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ), // valid
    ];
    final regionSet2 = [
      foldRange(
        20,
        28,
        isCollapsed: true,
        source: .provider,
        kind: const .new('b1'),
      ), // hidden
      foldRange(
        30,
        38,
        isCollapsed: true,
        source: .provider,
        kind: const .new('b2'),
      ), // hidden
    ];
    final result = FoldingRegions.fromRanges(regionSet1)
        .mergeWith(.fromRanges(regionSet2), lineCount: 100);
    expect(result.length, 3, reason: 'result length4');
    expect(
      result.toFoldRange(0),
      foldRange(
        1,
        100,
        isCollapsed: false,
        source: .provider,
        kind: const .new('a1'),
      ),
      reason: 'R1',
    );
    expect(
      result.toFoldRange(1),
      foldRange(
        20,
        28,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b1'),
      ),
      reason: 'R2',
    );
    expect(
      result.toFoldRange(2),
      foldRange(
        30,
        38,
        isCollapsed: true,
        source: .recovered,
        kind: const .new('b2'),
      ),
      reason: 'R3',
    );
  });
}
