import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/view.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers the zoom by the wheel of `mouseHandler.ts`: whether each turn zooms, and
/// how large the text is then.
class WheelZoomScenario extends Scenario {
  const WheelZoomScenario();

  @override
  String get name => 'wheelZoom';

  @override
  Object? generate(Rng rng) => {
    'isOn': rng.below(20) > 0,
    'level': rng.below(3) == 0 ? rng.below(26) - 5 : rng.below(4),
    'turns': [
      for (var i = 1 + rng.below(4); i > 0; i--)
        ...() {
          // A wheel turns in whole notches, a trackpad in parts of them.
          final parts = const [1, 1, 40, 120][rng.below(4)];
          final keys = _keysOf(rng);
          return [
            for (var i = 1 + rng.below(6); i > 0; i--)
              () {
                final x = rng.below(6) == 0 ? rng.below(9) - 4 : 0;
                final y = (rng.below(9) - 4) * (1 + rng.below(3));
                return [
                  const [0, 8, 16, 49, 50, 51, 400][rng.below(7)],
                  x / parts,
                  y / parts,
                  // Upstream makes the text smaller when a wheel turns only to
                  // the side.
                  if (y == 0)
                    ''
                  else if (rng.below(8) == 0)
                    _keysOf(rng)
                  else
                    keys,
                ];
              }(),
          ];
        }(),
    ],
  };

  static String _keysOf(Rng rng) =>
      const ['', 'c', 'c', 'c', 'm', 'cm', 'cs', 'ca'][rng.below(8)];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel('', configurations);
    final context = createViewContext(model, {
      'mouseWheelZoom': input['isOn'],
    }, configurations);
    var now = 1000;
    void Function()? frame;
    final zoom = WheelZoom(
      context,
      scheduleAtNextAnimationFrame: (callback) {
        frame = callback;
        return toDisposable(() {});
      },
      now: () => now,
    );
    editorZoom.level = (input['level']! as num).toDouble();
    try {
      return [
        for (final turn in (input['turns']! as List).cast<List<Object?>>())
          if (turn case [
            final int pause,
            final num x,
            final num y,
            final String keys,
          ])
            () {
              now += pause;
              final act = zoom.turnWheel(x.toDouble(), y.toDouble(), (
                alt: keys.contains('a'),
                ctrl: keys.contains('c'),
                meta: keys.contains('m'),
                shift: keys.contains('s'),
              ));
              act?.call();
              // Upstream changes the text at each turn.
              frame?.call();
              frame = null;
              return [act != null, editorZoom.level];
            }(),
      ];
    } finally {
      editorZoom.level = 0;
      context.viewModel.dispose();
      model.dispose();
    }
  }
}
