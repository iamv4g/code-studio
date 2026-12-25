import 'dart:math' as math;

import 'package:donaco/src/editor/common/config/editor_layout_info.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';

import '../scenario.dart';

/// Reads the options that the layout of the editor needs from settings, also
/// from wrong ones, and computes the layout for one environment after another.
class EditorLayoutScenario extends Scenario {
  const EditorLayoutScenario();

  @override
  String get name => 'editorLayout';

  @override
  Object? generate(Rng rng) => _generate(rng);

  @override
  Object? run(Object? input) => _run(input! as Map<String, Object?>);
}

/// What a user can write in place of a value.
const _wrong = <Object?>[
  null,
  '',
  'x',
  'false',
  '3px',
  ' 12',
  '1.5ch',
  '2ch',
  '-1ch',
  -1,
  0,
  1.5,
  1e9,
  4294967297,
  true,
  false,
  <Object?>[],
  <String, Object?>{},
];

typedef _Kind = Object? Function(Rng rng);

_Kind _oneOf(List<Object?> values) =>
    (rng) => values[rng.below(values.length)];

final _Kind _boolean = _oneOf([true, false]);

/// Mostly small, sometimes at the border or beyond it
_Kind _number(int usual, int maximum) =>
    (rng) => switch (rng.below(8)) {
      0 => maximum,
      1 => maximum + 1,
      2 => 0,
      _ => rng.below(usual),
    };

_Kind _object(Map<String, _Kind> parts) =>
    (rng) => {
      for (final MapEntry(key: name, value: kind) in parts.entries)
        if (rng.below(3) > 0) name: _valueOf(kind, rng),
    };

Object? _valueOf(_Kind kind, Rng rng) =>
    rng.below(15) == 0 ? _wrong[rng.below(_wrong.length)] : kind(rng);

final _options = <EditorOption<Object>, _Kind>{
  .accessibilitySupport: _oneOf(['auto', 'on', 'on', 'off']),
  .folding: _boolean,
  .glyphMargin: _boolean,
  .lineDecorationsWidth: (rng) =>
      rng.below(2) == 0 ? _number(30, 1000)(rng) : '${rng.below(9) / 4}ch',
  .lineNumbers: _oneOf(['on', 'off', 'relative', 'interval']),
  .lineNumbersMinChars: _number(8, 300),
  .minimap: _object({
    'enabled': (rng) => rng.below(8) > 0,
    'side': _oneOf(['left', 'right']),
    'size': _oneOf(['proportional', 'fill', 'fill', 'fit', 'fit']),
    'showSlider': _oneOf(['always', 'mouseover']),
    'renderCharacters': _boolean,
    'maxColumn': _number(200, 10000),
    'scale': _number(4, 3),
  }),
  .padding: _object({'top': _number(80, 1000), 'bottom': _number(80, 1000)}),
  .scrollbar: _object({
    'arrowSize': _number(20, 1000),
    'verticalHasArrows': _boolean,
    'horizontalScrollbarSize': _number(20, 1000),
    'verticalScrollbarSize': _number(20, 1000),
  }),
  .scrollBeyondLastLine: _boolean,
  .showFoldingControls: _oneOf(['always', 'never', 'mouseover']),
  .wordWrap: _oneOf(['off', 'on', 'on', 'wordWrapColumn', 'bounded']),
  .wordWrapColumn: _number(100, 1 << 30),
  .wordWrapIndicator: _boolean,
  .wordWrapOverride1: _oneOf(['off', 'on', 'inherit', 'inherit', 'inherit']),
  .wordWrapOverride2: _oneOf(['off', 'on', 'inherit', 'inherit', 'inherit']),
};

/// Gives a value to [share] of three options.
Map<String, Object?> _settings(Rng rng, int share) => {
  for (final MapEntry(key: option, value: kind) in _options.entries)
    if (rng.below(3) < share) option.name: _valueOf(kind, rng),
};

Map<String, Object?> _generate(Rng rng) {
  var width = rng.below(8) == 0 ? rng.below(60) : 200 + rng.below(1500);
  var height = rng.below(8) == 0 ? rng.below(20) : 100 + rng.below(900);
  var lines = _lineCount(rng);
  final pixelRatio = const [1, 1, 1.25, 1.5, 1.96, 2, 2, 3][rng.below(8)];
  final lineHeight = 8 + rng.below(24);
  // A font that was not measured yet has no width.
  final typicalWidth = rng.below(20) == 0 ? 0 : (20 + rng.below(60)) / 4;
  final maxDigitWidth = (20 + rng.below(60)) / 4;
  // The memory only matters when the lines wrap at the viewport beside a minimap
  // that shows all of them, and only their number changes.
  final isTyping = rng.below(4) == 0;
  if (isTyping) {
    lines = height ~/ 2 + rng.below(height + 1);
  }
  return {
    'settings': {
      ..._settings(rng, 2),
      if (isTyping) ...{
        'wordWrap': 'on',
        'wordWrapOverride1': 'inherit',
        'wordWrapOverride2': 'inherit',
        'minimap': {
          'size': const ['fill', 'fit'][rng.below(2)],
          'scale': 1 + rng.below(3),
        },
      },
    },
    // What `updateOptions` gets
    'update': !isTyping && rng.below(3) == 0 ? _settings(rng, 1) : null,
    'hasMemory': rng.below(4) > 0,
    'environments': [
      for (var i = 1 + rng.below(4); i > 0; i--)
        () {
          // As when somebody types, or changes the size of the window.
          switch (isTyping ? 6 : rng.below(6)) {
            case 6:
              lines = math.max(1, lines + rng.below(400) - 200);
            case 0:
              width = 200 + rng.below(1500);
            case 1:
              height = 100 + rng.below(900);
            case 2:
              lines = _lineCount(rng);
            default:
              lines += rng.below(20);
          }
          return {
            'width': width + rng.below(4) / 4,
            'height': height + rng.below(4) / 4,
            'pixelRatio': rng.below(20) == 0 ? 1 : pixelRatio,
            'lineHeight': rng.below(20) == 0 ? 20 : lineHeight,
            'typicalWidth': typicalWidth,
            'maxDigitWidth': maxDigitWidth,
            'support': rng.below(3),
            'longLines': rng.below(2) == 0,
            'lines': lines,
            'digits': '$lines'.length,
            'lanes': 1 + rng.below(3),
          };
        }(),
    ],
  };
}

/// In a minimap that shows all lines, few lines are enlarged and many are left
/// out.
int _lineCount(Rng rng) =>
    1 + rng.below(const [20, 200, 1000, 100000][rng.below(4)]);

Object? _run(Map<String, Object?> input) {
  var settings = EditorOptions.fromJson(
    input['settings']! as Map<String, Object?>,
  );
  if (input['update'] case final Map<String, Object?> update) {
    settings = settings.updatedWith(.fromJson(update));
  }
  final options = settings.validate();
  final memory = input['hasMemory']! as bool ? ComputeOptionsMemory() : null;
  return [
    for (final environment
        in (input['environments']! as List).cast<Map<String, Object?>>())
      _describe(options.compute(_readEnvironment(environment, memory))),
  ];
}

EnvironmentalOptions _readEnvironment(
  Map<String, Object?> input,
  ComputeOptionsMemory? memory,
) {
  double number(String name) => (input[name]! as num).toDouble();
  return EnvironmentalOptions(
    outerWidth: number('width'),
    outerHeight: number('height'),
    fontInfo: FontInfo(
      pixelRatio: 1,
      fontFamily: '',
      fontWeight: '',
      fontSize: 14,
      fontFeatureSettings: '',
      fontVariationSettings: '',
      lineHeight: input['lineHeight']! as int,
      letterSpacing: 0,
      isMonospace: true,
      typicalHalfwidthCharacterWidth: number('typicalWidth'),
      typicalFullwidthCharacterWidth: 2 * number('typicalWidth'),
      canUseHalfwidthRightwardsArrow: true,
      spaceWidth: number('typicalWidth'),
      middotWidth: number('typicalWidth'),
      wsmiddotWidth: number('typicalWidth'),
      maxDigitWidth: number('maxDigitWidth'),
      isTrusted: true,
    ),
    emptySelectionClipboard: true,
    pixelRatio: number('pixelRatio'),
    accessibilitySupport: .values[input['support']! as int],
    isDominatedByLongLines: input['longLines']! as bool,
    viewLineCount: input['lines']! as int,
    lineNumbersDigitCount: input['digits']! as int,
    glyphMarginDecorationLaneCount: input['lanes']! as int,
    memory: memory,
  );
}

/// With a font without a width all columns fit, and upstream has `Infinity`.
Object _column(int value) => value < (1 << 30) - 1 ? value : 'all';

Object? _describe(ComputedEditorOptions options) {
  final EditorMinimapOptions minimap = options.get(.minimap);
  final EditorPadding padding = options.get(.padding);
  final EditorScrollbarOptions scrollbar = options.get(.scrollbar);
  final EditorLayoutInfo layout = options.get(.layoutInfo);
  final EditorMinimapLayoutInfo inMinimap = layout.minimap;
  final OverviewRulerPosition ruler = layout.overviewRuler;
  return [
    [
      options.get(.accessibilitySupport).index,
      options.get(.folding),
      options.get(.glyphMargin),
      options.get(.lineDecorationsWidth).toPixels(options.get(.fontInfo)),
      options.get(.lineNumbers) == .off,
      options.get(.lineNumbers) == .on,
      options.get(.lineNumbers) == .relative,
      options.get(.lineNumbersMinChars),
      options.get(.scrollBeyondLastLine),
      options.get(.showFoldingControls).name,
      options.get(.wordWrap).name,
      options.get(.wordWrapColumn),
      options.get(.wordWrapIndicator),
      options.get(.wordWrapOverride1).name,
      options.get(.wordWrapOverride2).name,
      padding.top,
      padding.bottom,
    ],
    [
      minimap.enabled,
      minimap.side.name,
      minimap.size.name,
      minimap.showSlider.name,
      minimap.renderCharacters,
      minimap.maxColumn,
      minimap.scale,
      scrollbar.arrowSize,
      scrollbar.verticalHasArrows,
      scrollbar.horizontalScrollbarSize,
      scrollbar.verticalScrollbarSize,
    ],
    [
      layout.width,
      layout.height,
      layout.glyphMarginLeft,
      layout.glyphMarginWidth,
      layout.glyphMarginDecorationLaneCount,
      layout.lineNumbersLeft,
      layout.lineNumbersWidth,
      layout.decorationsLeft,
      layout.decorationsWidth,
      layout.contentLeft,
      layout.contentWidth,
      _column(layout.viewportColumn),
      layout.isWordWrapMinified,
      layout.isViewportWrapping,
      _column(layout.wrappingColumn),
      layout.verticalScrollbarWidth,
      layout.horizontalScrollbarHeight,
      ruler.top,
      ruler.width,
      ruler.height,
      ruler.right,
    ],
    [
      inMinimap.renderMinimap.index,
      inMinimap.minimapLeft,
      inMinimap.minimapWidth,
      inMinimap.minimapHeightIsEditorHeight,
      inMinimap.minimapIsSampling,
      inMinimap.minimapScale,
      inMinimap.minimapLineHeight,
      inMinimap.minimapCanvasInnerWidth,
      inMinimap.minimapCanvasInnerHeight,
      inMinimap.minimapCanvasOuterWidth,
      inMinimap.minimapCanvasOuterHeight,
    ],
  ];
}
