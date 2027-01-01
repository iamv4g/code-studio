import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/folding/browser/folding_ranges.dart';
import 'package:donaco/src/editor/contrib/folding/browser/region_provider.dart';
import 'package:test/test.dart';

void main() {
  (FoldingLimit, List<(int, int?)>) createLimit(int Function() most) {
    final limit = FoldingLimit(most);
    addTearDown(limit.dispose);
    final heard = <(int, int?)>[];
    limit.onDidChange.listen((_) => heard.add((limit.computed, limit.limited)));
    return (limit, heard);
  }

  test('the limit tells only what is new', () {
    var most = 2;
    final (limit, heard) = createLimit(() => most);
    expect((limit.limit, limit.computed, limit.limited), (2, 0, null));
    limit.report(0);
    expect(heard, isEmpty);
    limit
      ..report(1)
      ..report(1)
      ..report(2)
      ..report(3)
      ..report(3);
    expect(heard, [(1, null), (2, null), (3, 2)]);
    most = 3;
    limit.report(3);
    expect(heard.last, (3, null));
    expect(heard, hasLength(4));
  });

  test('the regions stay in their order if nothing else is said', () {
    final collector = RegionCollector(FoldingLimit(() => 5), levels: 30)
      ..add(1, 2, level: 1)
      ..add(3, 4, level: 1);
    expect('${collector.finish()}', '[ -] 1/2, [ -] 3/4');
  });

  RegionCollector collector(int most, {bool isReversed = false}) =>
      RegionCollector(
        createLimit(() => most).$1,
        levels: 3,
        isReversed: isReversed,
      );

  List<(int, int)> linesOf(FoldingRegions regions) => [
    for (var i = 0; i < regions.length; i++)
      (regions.getStartLineNumber(i), regions.getEndLineNumber(i)),
  ];

  test('the collector keeps the order, or turns it round', () {
    final inOrder = collector(5)
      ..add(1, 9, level: 0)
      ..add(2, 3, level: 1);
    expect(linesOf(inOrder.finish()), [(1, 9), (2, 3)]);
    final reversed = collector(5, isReversed: true)
      ..add(2, 3, level: 1)
      ..add(1, 9, level: 0);
    expect(linesOf(reversed.finish()), [(1, 9), (2, 3)]);
  });

  test('the collector knows kinds if a region has one', () {
    final without = (collector(5)..add(1, 2, level: 0)).finish();
    expect(without.hasKinds, false);
    expect(without.getKind(0), null);
    final some = collector(5)
      ..add(1, 2, level: 0)
      ..add(3, 4, level: 0, kind: .imports);
    final regions = some.finish();
    expect(regions.hasKinds, true);
    expect(regions.getKind(0), null);
    expect(regions.getKind(1), FoldingRangeKind.imports);
  });

  test('the collector leaves out the highest levels first', () {
    List<(int, int)> keep(int most) {
      final regions = collector(most)
        ..add(1, 20, level: 0)
        ..add(2, 10, level: 1)
        ..add(3, 9, level: 3)
        ..add(4, 8, level: 3)
        ..add(11, 19, level: 1)
        ..add(12, 18, level: 4);
      expect(regions.length, 6);
      return linesOf(regions.finish());
    }

    expect(keep(0), isEmpty);
    expect(keep(1), [(1, 20)]);
    expect(keep(2), [(1, 20), (2, 10)]);
    expect(keep(3), [(1, 20), (2, 10), (11, 19)]);
    expect(keep(4), [(1, 20), (2, 10), (3, 9), (11, 19)]);
    // The last one is above all levels.
    expect(keep(5), [(1, 20), (2, 10), (3, 9), (4, 8), (11, 19)]);
    expect(keep(6), hasLength(6));
  });
}
