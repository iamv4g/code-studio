import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/view_model/glyph_lanes_model.dart';
import 'package:donaco/src/editor/common/view_model/overview_zone_manager.dart';

import '../scenario.dart';

/// Covers `glyphLanesModel.ts`.
class GlyphLanesScenario extends Scenario {
  const GlyphLanesScenario();

  @override
  String get name => 'glyphLanes';

  @override
  Object? generate(Rng rng) => {
    'maxLine': rng.below(12),
    'operations': [
      for (var i = rng.below(12); i > 0; i--)
        {
          'maxLine': rng.below(5) == 0 ? rng.below(12) : null,
          'lane': rng.below(3),
          'persist': rng.below(8) == 0,
          'from': rng.below(100),
          'length': rng.below(5),
        },
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    var maxLine = input['maxLine']! as int;
    final model = GlyphMarginLanesModel(maxLine);
    Object? describe() => [
      model.requiredLanes,
      for (var line = 0; line <= maxLine; line++)
        [for (final lane in model.getLanesAtLine(line)) lane.index],
    ];
    return [
      describe(),
      for (final operation
          in (input['operations']! as List<Object?>)
              .cast<Map<String, Object?>>())
        () {
          if (operation['maxLine'] case final int value) {
            model.reset(maxLine = value);
          } else {
            // Upstream keeps some lines behind the last one, so none is there.
            final from = (operation['from']! as int) % (maxLine + 1);
            final to = from + (operation['length']! as int);
            model.push(
              GlyphMarginLane.values[operation['lane']! as int],
              Range(from, 1, to < maxLine ? to : maxLine, 1),
              persist: operation['persist']! as bool,
            );
          }
          return describe();
        }(),
    ];
  }
}

/// Covers `overviewZoneManager.ts`.
class OverviewZonesScenario extends Scenario {
  const OverviewZonesScenario();

  @override
  String get name => 'overviewZones';

  /// Sizes that are often equal, and sometimes no whole number.
  static num _size(Rng rng) => switch (rng.below(4)) {
    0 => rng.below(3),
    1 => rng.below(40) + 0.5,
    _ => 10 * rng.below(60),
  };

  @override
  Object? generate(Rng rng) => [
    for (var i = 1 + rng.below(12); i > 0; i--)
      switch (rng.below(7)) {
        0 || 1 => {
          'kind': 'zones',
          'zones': [
            for (var i = rng.below(7); i > 0; i--)
              [
                rng.below(50),
                rng.below(4),
                rng.below(3) == 0 ? rng.below(4) : 0,
                const ['red', 'blue', 'green'][rng.below(3)],
              ],
          ],
        },
        2 => {'kind': 'lineHeight', 'value': rng.below(3) * 9.5},
        3 => {'kind': 'pixelRatio', 'value': 1 + rng.below(5) / 2},
        final kind => {
          'kind': const ['domWidth', 'domHeight', 'outerHeight'][kind - 4],
          'value': _size(rng),
        },
      },
  ];

  @override
  Object? run(Object? input) {
    // The places change without a word, as a zone has to keep its own.
    var step = 0;
    final manager = OverviewZoneManager((line) => 10.0 * line + step);
    return [
      for (final operation
          in (input! as List<Object?>).cast<Map<String, Object?>>())
        () {
          step++;
          final value = (operation['value'] as num?)?.toDouble();
          bool? changed;
          switch (operation['kind']) {
            case 'zones':
              manager.setZones([
                for (final zone
                    in (operation['zones']! as List<Object?>)
                        .cast<List<Object?>>())
                  OverviewRulerZone(
                    zone[0]! as int,
                    (zone[0]! as int) + (zone[1]! as int),
                    zone[2]! as int,
                    zone[3]! as String,
                  ),
              ]);
            case 'lineHeight':
              changed = manager.setLineHeight(value!);
            case 'pixelRatio':
              manager.pixelRatio = value!;
            case 'domWidth':
              changed = manager.setDomWidth(value!);
            case 'domHeight':
              changed = manager.setDomHeight(value!);
            default:
              changed = manager.setOuterHeight(value!);
          }
          return [
            changed,
            for (final ColorZone(:from, :to, :colorId)
                in manager.resolveColorZones())
              [from, to, colorId, manager.getColor(colorId)],
            manager.domWidth,
            manager.domHeight,
            manager.outerHeight,
            manager.canvasWidth,
            manager.canvasHeight,
          ];
        }(),
    ];
  }
}
