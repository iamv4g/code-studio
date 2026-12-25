// Upstream: src/vs/editor/test/common/view/overviewZoneManager.test.ts
import 'package:donaco/src/editor/common/view_model/overview_zone_manager.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';

const _kLineCount = 50;
const _kLineHeight = 20.0;

OverviewZoneManager _createManager({
  required double pixelRatio,
  required double domHeight,
}) => OverviewZoneManager((lineNumber) => _kLineHeight * lineNumber)
  ..setDomWidth(30)
  ..setDomHeight(domHeight)
  ..setOuterHeight(_kLineCount * _kLineHeight)
  ..setLineHeight(_kLineHeight)
  ..pixelRatio = pixelRatio;

void main() {
  group('Editor View - OverviewZoneManager', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    List<OverviewRulerZone> zones() => [
      OverviewRulerZone(1, 1, 0, '1'),
      OverviewRulerZone(10, 10, 0, '2'),
      OverviewRulerZone(30, 31, 0, '3'),
      OverviewRulerZone(50, 50, 0, '4'),
    ];

    test('pixel ratio 1, dom height 600', () {
      final manager = _createManager(pixelRatio: 1, domHeight: 600)
        ..setZones(zones());
      // one line = 12, but cap is at 6
      expect(manager.resolveColorZones(), const [
        ColorZone(12, 24, 1), //
        ColorZone(120, 132, 2), // 120 -> 132
        ColorZone(360, 384, 3), // 360 -> 372 [360 -> 384]
        ColorZone(588, 600, 4), // 588 -> 600
      ]);
    });

    test('pixel ratio 1, dom height 300', () {
      final manager = _createManager(pixelRatio: 1, domHeight: 300)
        ..setZones(zones());
      // one line = 6, cap is at 6
      expect(manager.resolveColorZones(), const [
        ColorZone(6, 12, 1), //
        ColorZone(60, 66, 2), // 60 -> 66
        ColorZone(180, 192, 3), // 180 -> 192
        ColorZone(294, 300, 4), // 294 -> 300
      ]);
    });

    test('pixel ratio 2, dom height 300', () {
      final manager = _createManager(pixelRatio: 2, domHeight: 300)
        ..setZones(zones());
      // one line = 6, cap is at 12
      expect(manager.resolveColorZones(), const [
        ColorZone(12, 24, 1), //
        ColorZone(120, 132, 2), // 120 -> 132
        ColorZone(360, 384, 3), // 360 -> 384
        ColorZone(588, 600, 4), // 588 -> 600
      ]);
    });
  });

  group('not in upstream', () {
    test('the zones are sorted by their color, which keeps its id', () {
      final manager = _createManager(pixelRatio: 1, domHeight: 1000)
        ..setZones([
          OverviewRulerZone(30, 30, 0, 'b'),
          OverviewRulerZone(20, 20, 2, 'a'),
          OverviewRulerZone(20, 22, 0, 'a'),
          OverviewRulerZone(20, 21, 0, 'a'),
          OverviewRulerZone(10, 10, 1, 'a'),
        ]);
      expect(manager.resolveColorZones(), const [
        ColorZone(200, 220, 1),
        ColorZone(400, 440, 1),
        ColorZone(400, 440, 1),
        ColorZone(400, 460, 1),
        ColorZone(600, 620, 2),
      ]);
      manager.setZones([
        OverviewRulerZone(1, 1, 0, 'c'),
        OverviewRulerZone(1, 1, 0, 'b'),
      ]);
      expect(manager.resolveColorZones(), const [
        ColorZone(20, 40, 2),
        ColorZone(20, 40, 3),
      ]);
      expect([1, 2, 3].map(manager.getColor), ['a', 'b', 'c']);
    });

    test('a small zone gets the minimum height and stays inside', () {
      final manager = _createManager(pixelRatio: 3, domHeight: 10)
        ..setZones([
          OverviewRulerZone(0, 0, 0, 'a'),
          OverviewRulerZone(20, 20, 0, 'a'),
          OverviewRulerZone(50, 50, 0, 'a'),
        ]);
      expect(manager.resolveColorZones(), const [
        ColorZone(0, 12, 1),
        ColorZone(6, 18, 1),
        ColorZone(18, 30, 1),
      ]);
    });

    test('a zone that another manager has drawn gets a place of its own', () {
      final zones = [OverviewRulerZone(1, 1, 0, 'a')];
      final first = _createManager(pixelRatio: 1, domHeight: 1000)
        ..setZones(zones);
      expect(first.resolveColorZones(), const [ColorZone(20, 40, 1)]);
      // Without a size all places are 0.
      final second = OverviewZoneManager((_) => 0)..setZones(zones);
      expect(second.resolveColorZones(), const [ColorZone(0, 0, 1)]);
    });

    test('setZones leaves the list of the caller as it is', () {
      final zones = [
        OverviewRulerZone(20, 20, 0, 'a'),
        OverviewRulerZone(10, 10, 0, 'a'),
      ];
      final [last, first] = zones;
      _createManager(pixelRatio: 1, domHeight: 100)
        ..setZones(zones)
        ..resolveColorZones();
      expect(zones, [same(last), same(first)]);
    });

    test('a zone keeps its place until a size changes', () {
      var offset = 0.0;
      final zone = OverviewRulerZone(1, 1, 0, 'a');
      final manager = OverviewZoneManager((_) => offset)
        ..setOuterHeight(100)
        ..setDomHeight(100)
        ..setLineHeight(10)
        ..setZones([zone]);
      expect(manager.resolveColorZones(), const [ColorZone(0, 10, 1)]);
      final changes = [
        () => manager.setLineHeight(20),
        () => manager.setDomWidth(5),
        () => manager.setDomHeight(200),
        () => manager.setOuterHeight(200),
      ];
      const expected = [
        ColorZone(10, 30, 1),
        ColorZone(20, 40, 1),
        ColorZone(60, 100, 1),
        ColorZone(40, 60, 1),
        ColorZone(50, 70, 1),
      ];
      var before = const ColorZone(0, 10, 1);
      for (final (index, change) in changes.indexed) {
        offset += 10;
        expect(manager.resolveColorZones(), [before]);
        expect(change(), isTrue);
        expect(change(), isFalse);
        expect(manager.resolveColorZones(), [before = expected[index]]);
      }
      offset += 10;
      expect(manager.pixelRatio, 1);
      manager.pixelRatio = 1;
      expect(manager.resolveColorZones(), [expected.last]);
    });

    test('without any size all zones are at 0', () {
      final manager = OverviewZoneManager((line) => line * 10)
        ..setZones([
          OverviewRulerZone(0, 0, 0, 'a'),
          OverviewRulerZone(1, 1, 0, 'a'),
        ]);
      expect(manager.resolveColorZones(), const [
        ColorZone(0, 0, 1),
        ColorZone(0, 0, 1),
      ]);
      manager.setDomHeight(100);
      expect(manager.resolveColorZones(), const [
        ColorZone(0, 0, 1),
        ColorZone(0, 0, 1),
      ]);
    });

    test('the size of the canvas follows the pixel ratio', () {
      final manager = _createManager(pixelRatio: 1.5, domHeight: 300);
      expect(
        (manager.domWidth, manager.domHeight, manager.outerHeight),
        (30, 300, 1000),
      );
      expect((manager.canvasWidth, manager.canvasHeight), (45, 450));
      expect(manager.lineHeight, 20);
    });
  });
}
