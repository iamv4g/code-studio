import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/block_decorations/block_decorations.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `blockDecorations.ts`: where the boxes around whole lines are, among zones and
/// wrapped and hidden lines.
class BlockDecorationsScenario extends Scenario {
  const BlockDecorationsScenario();

  @override
  String get name => 'blockDecorations';

  static const _texts = ['a', 'word word word', '\n', '\n', '\n\n\n', '漢'];

  @override
  Object? generate(Rng rng) => {
    'text': [
      for (var i = rng.below(40); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join(),
    'settings': {
      if (rng.below(3) == 0) 'padding': {'top': rng.below(50), 'bottom': 5},
      if (rng.below(3) == 0) ...{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': 1 + rng.below(12),
      },
    },
    'decorations': [
      for (var i = 1 + rng.below(6); i > 0; i--)
        {
          'offsets': [rng.below(1000000), rng.below(3) > 0 ? rng.below(60) : 0],
          'isAfterEnd': rng.below(3) == 0,
          'doesNotCollapse': rng.below(3) == 0,
          'padding': rng.below(2) == 0
              ? [for (var i = 0; i < 4; i++) rng.below(20)]
              : null,
        },
    ],
    'zones': [
      for (var i = rng.below(5); i > 0; i--)
        [rng.below(1000000), rng.below(200)],
    ],
    'hidden': rng.below(4) == 0
        ? [rng.below(1000000), rng.below(1000000)]
        : null,
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(input['text']! as String, configurations);
    final viewModel = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    ).viewModel;
    try {
      Position positionAt(int offset) =>
          model.getPositionAt(offset % (model.getValueLength() + 1));
      model.deltaDecorations([], [
        for (final (i, decoration)
            in (input['decorations']! as List<Object?>)
                .cast<Map<String, Object?>>()
                .indexed)
          if (decoration['offsets'] case [final int offset, final int length])
            ModelDeltaDecoration(
              range: .fromPositions(
                positionAt(offset),
                positionAt(offset + length),
              ),
              options: ModelDecorationOptions(
                description: 'compared',
                blockClassName: 'block$i',
                blockIsAfterEnd: decoration['isAfterEnd']! as bool,
                blockDoesNotCollapse: decoration['doesNotCollapse']! as bool,
                blockPadding: switch (decoration['padding']) {
                  [
                    final num top,
                    final num right,
                    final num bottom,
                    final num left,
                  ] =>
                    (
                      top: top.toDouble(),
                      right: right.toDouble(),
                      bottom: bottom.toDouble(),
                      left: left.toDouble(),
                    ),
                  _ => null,
                },
              ),
            ),
      ]);
      if (input['hidden'] case final List<Object?> hidden) {
        final [from, to] = [
          for (final line in hidden.cast<int>()) 1 + line % model.lineCount,
        ]..sort();
        viewModel.setHiddenAreas([Range(from, 1, to, 1)]);
      }
      viewModel.changeWhitespace((accessor) {
        for (final [line as int, height as int]
            in (input['zones']! as List<Object?>).cast<List<Object?>>()) {
          accessor.insertWhitespace(
            line % (viewModel.lineCount + 1),
            ordinal: 0,
            height: height,
            minWidth: 0,
          );
        }
      });
      final lastLine = viewModel.lineCount;
      return [
        for (final (:className, :left, :beyondRight, :top, :height)
            in viewModel.viewLayout.findBlocks(
              viewModel.getDecorationsInViewport(
                Range(1, 1, lastLine, viewModel.getLineMaxColumn(lastLine)),
              ),
            ))
          [className, left, beyondRight, top, height],
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
