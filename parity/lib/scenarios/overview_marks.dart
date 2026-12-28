import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/overview_ruler/decorations_overview_ruler.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `decorationsOverviewRuler.ts`: where the marks of decorations and cursors
/// are beside the text, among zones and wrapped and hidden lines.
class OverviewMarksScenario extends Scenario {
  const OverviewMarksScenario();

  @override
  String get name => 'overviewMarks';

  static const _texts = ['a', 'word word word', '\n', '\n', '\n\n\n', '漢'];

  /// Those of the cursors, and others for the decorations.
  static const _colors = {
    'editorCursor.foreground': ['#ff0000', '#ff000080'],
    'editorMultiCursor.primary.foreground': ['#ff0000', '#00ff00'],
    'editorMultiCursor.secondary.foreground': ['#ff0000', '#0000ff'],
  };

  @override
  Object? generate(Rng rng) => {
    'text': [
      for (var i = rng.below(rng.below(3) == 0 ? 400 : 40); i > 0; i--)
        _texts[rng.below(_texts.length)],
    ].join(),
    'settings': {
      if (rng.below(2) == 0) 'overviewRulerLanes': rng.below(5),
      if (rng.below(3) == 0) 'hideCursorInOverviewRuler': rng.below(2) == 0,
      if (rng.below(3) == 0) 'scrollBeyondLastLine': false,
      if (rng.below(3) == 0) 'padding': {'top': rng.below(50), 'bottom': 5},
      if (rng.below(3) == 0) ...{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': 1 + rng.below(12),
      },
    },
    'width': 1 + rng.below(20),
    'height': 1 + rng.below(rng.below(4) == 0 ? 20 : 900),
    'pixelRatio': const [1, 1.25, 1.5, 2, 3][rng.below(5)],
    'colors': {
      for (final MapEntry(:key, value: values) in _colors.entries)
        if (rng.below(5) > 0) key: values[rng.below(values.length)],
      for (var i = 0; i < 4; i++)
        'color$i': const ['#112233', '#11223344', '#aabbcc', '#ffffff'][i],
    },
    'decorations': [
      for (var i = rng.below(rng.below(4) == 0 ? 200 : 12); i > 0; i--)
        {
          'offsets': [
            rng.below(1000000),
            rng.below(3) == 0 ? rng.below(400) : 0,
          ],
          'color': 'color${rng.below(4)}',
          'lane': const [1, 2, 2, 4, 7][rng.below(5)],
          'zIndex': rng.below(3),
        },
    ],
    'zones': [
      for (var i = rng.below(3); i > 0; i--)
        [rng.below(1000000), rng.below(200)],
    ],
    'hidden': rng.below(4) == 0
        ? [rng.below(1000000), rng.below(1000000)]
        : null,
    'cursors': [
      for (var i = 1 + (rng.below(2) == 0 ? rng.below(30) : 0); i > 0; i--)
        rng.below(1000000),
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(input['text']! as String, configurations);
    final ViewContext(:configuration, :viewModel) = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    );
    try {
      Position positionAt(int offset) =>
          model.getPositionAt(offset % (model.getValueLength() + 1));
      model.deltaDecorations([], [
        for (final decoration
            in (input['decorations']! as List<Object?>)
                .cast<Map<String, Object?>>())
          if (decoration['offsets'] case [final int offset, final int length])
            ModelDeltaDecoration(
              range: .fromPositions(
                positionAt(offset),
                positionAt(offset + length),
              ),
              options: ModelDecorationOptions(
                description: 'compared',
                zIndex: decoration['zIndex']! as int,
                overviewRuler: ModelDecorationOverviewRulerOptions(
                  color: ThemeDecorationColor(
                    ThemeColor(decoration['color']! as String),
                  ),
                  position: switch (decoration['lane']) {
                    1 => .left,
                    2 => .center,
                    4 => .right,
                    _ => .full,
                  },
                ),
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
      final ComputedEditorOptions(:get) = configuration.options;
      final pixelRatio = (input['pixelRatio']! as num).toDouble();
      final layout = OverviewRulerLayout(
        viewModel.viewLayout,
        width: ((input['width']! as int) * pixelRatio).toInt(),
        height: ((input['height']! as int) * pixelRatio).toInt(),
        laneCount: get(.overviewRulerLanes),
        lineHeight: get(.fontInfo).lineHeight,
        pixelRatio: pixelRatio,
      );
      final theme = _Theme((input['colors']! as Map<String, Object?>).cast());
      EditorColor? colorOf(ColorContribution color) =>
          theme.getColor(color)?.fade(0.7);
      return [
        for (final mark in [
          ...layout.findMarks(
            viewModel.getAllOverviewRulerDecorations(theme)..sort(),
          ),
          if (!get(.hideCursorInOverviewRuler))
            ...layout.findCursorMarks(
              [
                for (final offset
                    in (input['cursors']! as List<Object?>).cast<int>())
                  Selection.fromPositions(
                    viewModel.coordinatesConverter
                        .convertModelPositionToViewPosition(positionAt(offset)),
                  ),
              ],
              single: colorOf(kEditorCursorForeground),
              primary: colorOf(kEditorMultiCursorPrimaryForeground),
              secondary: colorOf(kEditorMultiCursorSecondaryForeground),
            ),
        ])
          ['${mark.color}', mark.left, mark.top, mark.width, mark.height],
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}

class const _Theme(final Map<String, String> _colors) implements IColorTheme {
  @override
  EditorColorScheme get type => .dark;

  @override
  EditorColor? getColor(ThemeColor color, {bool useDefault = true}) =>
      switch (_colors[color.id]) {
        final value? => EditorColor.fromHex(value),
        null => null,
      };

  @override
  bool defines(ThemeColor color) => _colors.containsKey(color.id);
}
