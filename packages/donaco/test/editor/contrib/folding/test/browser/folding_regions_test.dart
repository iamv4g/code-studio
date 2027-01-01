import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:test/test.dart';

void main() {
  FoldingRegions create(
    List<(int, int)> lines, {
    List<FoldingRangeKind?>? kinds,
  }) => FoldingRegions(
    .fromList([for (final (start, _) in lines) start]),
    .fromList([for (final (_, end) in lines) end]),
    kinds: kinds,
  );

  test('of two regions from the same line the second is in the first', () {
    final regions = create([(1, 5), (1, 3), (4, 5)]);
    expect([for (var i = 0; i < 3; i++) regions.getParentIndex(i)], [-1, 0, 0]);
  });

  test('a range is open if nothing else is said', () {
    expect(const FoldRange(1, 2).isCollapsed, false);
    expect('${FoldingRegions.fromRanges(const [FoldRange(1, 2)])}', '[ -] 1/2');
  });

  test('there can be no regions', () {
    final empty = FoldingRegions.empty();
    expect((empty.length, '$empty'), (0, ''));
  });

  test('a folded region with another end stays folded without a cursor', () {
    final regions = create([(1, 4)]);
    FoldingRegions merge([bool Function(int, int)? hasCursor]) =>
        regions.mergeWith(
          .fromRanges(const [FoldRange(1, 3, isCollapsed: true)]),
          lineCount: 4,
          hasCursor: hasCursor,
        );
    expect('${merge()}', '[ +] 1/4');
    expect('${merge((_, _) => false)}', '[ +] 1/4');
    expect('${merge((_, _) => true)}', '[ -] 1/4');
  });

  test('a region hides its lines but the first', () {
    final region = create([(1, 2), (4, 6)]).toRegion(1);
    expect([3, 4, 5, 6, 7].map(region.hidesLine), [
      false,
      false,
      true,
      true,
      false,
    ]);
  });

  test('a region knows what is in it', () {
    final regions = create([(1, 5), (1, 3), (4, 5), (7, 8)]);
    final inside = [
      for (var i = 0; i < 4; i++)
        for (var j = 0; j < 4; j++)
          if (regions.toRegion(i).isInside(regions.toRegion(j))) (i, j),
    ];
    expect(inside, [(0, 0), (1, 0), (1, 1), (2, 0), (2, 2), (3, 3)]);
  });

  test('all regions of one kind are folded', () {
    final regions = create(
      [(1, 2), (3, 4), (5, 6)],
      kinds: [.comment, .imports, null],
    );
    List<bool> folded() => [for (var i = 0; i < 3; i++) regions.isCollapsed(i)];
    expect(regions.setCollapsedAllOfKind(.region, isCollapsed: true), false);
    expect(folded(), [false, false, false]);
    expect(regions.setCollapsedAllOfKind(.imports, isCollapsed: true), true);
    expect(folded(), [false, true, false]);
    expect(regions.setCollapsedAllOfKind(.imports, isCollapsed: false), true);
    expect(folded(), [false, false, false]);
    expect(
      create([(1, 2)]).setCollapsedAllOfKind(.imports, isCollapsed: true),
      false,
    );
  });

  test('regions without a kind have none after they were merged', () {
    FoldingRegions merge(FoldingRegions regions) => regions.mergeWith(
      .fromRanges(const [
        FoldRange(7, 8, isCollapsed: true, source: .userDefined),
      ]),
      lineCount: 9,
    );
    expect(merge(create([(1, 2)])).hasKinds, false);
    expect(merge(create([(1, 2)], kinds: [.comment])).hasKinds, true);
  });
}
