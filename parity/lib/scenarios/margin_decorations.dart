import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/glyph_margin/glyph_margin.dart';
import 'package:donaco/src/editor/browser/view_parts/margin_decorations/margin_classes.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_layout/view_lines_viewport_data.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'view_model.dart' show ChangingConfiguration;

/// Covers `marginDecorations.ts`, `linesDecorations.ts` and `glyphMargin.ts`:
/// which classes each line in view has in the margin, and which lanes are there for
/// the signs and the widgets, among edits, other wrapping, folded lines and scrolls.
class MarginDecorationsScenario extends Scenario {
  const MarginDecorationsScenario();

  @override
  String get name => 'marginDecorations';

  static const _texts = [
    ...['a', 'bc ', 'def', ' ', '\t', '😀', '漢', 'abcdefgh'],
    ...['\n', '\n', '\n', '\n\t', '\n  ', '\n\n'],
  ];

  static const _kinds = [
    'widgets',
    'widgets',
    ...['decorate', 'decorate', 'decorate', 'edit', 'edit', 'edit', 'undo'],
    ...['hide', 'configure', 'scroll', 'scroll', 'value'],
  ];

  /// The order of capitals, a name of two classes and an empty one matter.
  static const _classNames = ['b', 'b', 'a', 'B', 'a-c', 'b a', 'é', ''];

  static String _text(Rng rng, int length) => [
    for (var i = rng.below(length); i > 0; i--)
      _texts[rng.below(_texts.length)],
  ].join();

  static Map<String, Object?> _settings(Rng rng) => {
    for (final MapEntry(:key, value: values) in const <String, List<Object>>{
      'wordWrap': ['off', 'wordWrapColumn', 'wordWrapColumn'],
      'wordWrapColumn': [3, 5, 8],
      'wrappingIndent': ['none', 'same', 'indent'],
      'glyphMargin': [true, true, true, false],
    }.entries)
      if (rng.below(2) == 0) key: values[rng.below(values.length)],
  };

  static Map<String, Object?> _decoration(Rng rng) {
    final from = rng.below(1000000);
    return {
      'from': from,
      // Many of one line, and some of many
      'to': rng.below(3) == 0 ? rng.below(1000000) : from + rng.below(5),
      'options': {
        for (final name in const [
          'marginClassName',
          'linesDecorationsClassName',
          'firstLineDecorationClassName',
          'glyphMarginClassName',
        ])
          if (rng.below(2) == 0)
            name: _classNames[rng.below(_classNames.length)],
        if (rng.below(2) == 0)
          'glyphMargin': {
            'position': 1 + rng.below(3),
            if (rng.below(6) == 0) 'persistLane': rng.below(4) > 0,
          },
        if (rng.below(4) == 0) 'isWholeLine': true,
        if (rng.below(3) == 0) 'zIndex': rng.below(5),
        if (rng.below(3) == 0) 'stickiness': rng.below(4),
      },
    };
  }

  static Map<String, Object?> _step(Rng rng, String kind) => {
    'kind': kind,
    'numbers': [for (var i = 0; i < 3; i++) rng.below(1000000)],
    'text': _text(rng, kind == 'value' ? 40 : 6),
    'settings': _settings(rng),
    'decorations': [
      if (kind == 'decorate')
        for (var i = rng.below(8); i > 0; i--) _decoration(rng),
    ],
    'widgets': [
      if (kind == 'widgets')
        for (var i = rng.below(5); i > 0; i--)
          {
            'from': rng.below(1000000),
            'lineCount': rng.below(3) == 0 ? 1 + rng.below(6) : 1,
            'lane': 1 + rng.below(3),
            'zIndex': rng.below(5),
          },
    ],
  };

  @override
  Object? generate(Rng rng) => {
    'text': _text(rng, 60),
    'tabSize': 1 + rng.below(4),
    'settings': _settings(rng),
    'steps': [
      _step(rng, 'decorate'),
      if (rng.below(2) == 0) _step(rng, 'widgets'),
      for (var i = 1 + rng.below(8); i > 0; i--)
        _step(rng, _kinds[rng.below(_kinds.length)]),
    ],
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final configuration = ChangingConfiguration(
      input['settings']! as Map<String, Object?>,
      (_) {},
    );
    final viewModel = createViewContextWith(
      model,
      configuration,
      configurations,
    ).viewModel;
    final editor = _Editor(model, viewModel, configuration);
    final previous = errorHandler.unexpectedErrorHandler;
    errorHandler.unexpectedErrorHandler = (_, _) {};
    try {
      return [
        for (final step
            in (input['steps']! as List<Object?>).cast<Map<String, Object?>>())
          (editor..perform(step)).describe(),
      ];
    } finally {
      editor.dispose();
      viewModel.dispose();
      configuration.dispose();
      model.dispose();
      errorHandler.unexpectedErrorHandler = previous;
    }
  }
}

class _Editor(
  final TextModel _model,
  final ViewModel _viewModel,
  final ChangingConfiguration _configuration,
) {
  List<String> _decorations = [];
  late final GlyphMarginWidgets _widgets = GlyphMarginWidgets()
    ..attachTo(_viewModel);
  late final GlyphLanes _lanes = GlyphLanes(_viewModel, _widgets);

  void dispose() => _widgets.dispose();

  Position _positionAt(int number) =>
      _model.getPositionAt(number % (_model.getValueLength() + 1));

  void perform(Map<String, Object?> step) {
    final [first, second, third] = (step['numbers']! as List<Object?>)
        .cast<int>();
    final text = step['text']! as String;
    switch (step['kind']) {
      case 'decorate':
        _decorations = _model.deltaDecorations(_decorations, [
          for (final it
              in (step['decorations']! as List<Object?>)
                  .cast<Map<String, Object?>>())
            ModelDeltaDecoration(
              range: .fromPositions(
                _positionAt(it['from']! as int),
                _positionAt(it['to']! as int),
              ),
              options: _optionsOf(it['options']! as Map<String, Object?>),
            ),
        ]);
      case 'widgets':
        _widgets.all.toList().forEach(_widgets.remove);
        for (final (i, it)
            in (step['widgets']! as List<Object?>)
                .cast<Map<String, Object?>>()
                .indexed) {
          final line = 1 + (it['from']! as int) % _model.lineCount;
          _widgets.add(
            GlyphMarginWidget(
              lineNumber: line,
              endLineNumber: switch (it['lineCount']! as int) {
                1 => null,
                final count => line + count - 1,
              },
              lane: .values[(it['lane']! as int) - 1],
              zIndex: it['zIndex']! as int,
              content: 'widget $i',
            ),
          );
        }
      case 'edit':
        final range = Range.fromPositions(
          _positionAt(first),
          _positionAt(second),
        );
        _model.pushEditOperations(null, [
          SingleEditOperation(
            range: third.isEven ? range : .fromPositions(range.startPosition),
            text: text,
          ),
        ], (_) => null);
      case 'undo':
        _model.undo();
      case 'hide':
        final from = 1 + first % _model.lineCount;
        _viewModel.setHiddenAreas([
          if (third % 3 != 0) Range(from, 1, from + second % 4, 1),
        ]);
      case 'configure':
        _viewModel.setHiddenAreas(_viewModel.hiddenAreas);
        _configuration.update(
          step['settings']! as Map<String, Object?>,
          40 + first % 200,
          second.isEven ? 10 + third % 20 : 19,
        );
      case 'scroll':
        _viewModel.viewLayout.setScrollPosition(
          .immediate,
          scrollTop: first % 400,
        );
      case 'value':
        _model.setValue(text);
    }
  }

  static ModelDecorationOptions _optionsOf(Map<String, Object?> options) =>
      ModelDecorationOptions(
        description: 'compared',
        marginClassName: options['marginClassName'] as String?,
        linesDecorationsClassName:
            options['linesDecorationsClassName'] as String?,
        firstLineDecorationClassName:
            options['firstLineDecorationClassName'] as String?,
        glyphMarginClassName: options['glyphMarginClassName'] as String?,
        glyphMargin: switch (options['glyphMargin']) {
          {'position': final int position} && final Map<String, Object?> it =>
            ModelDecorationGlyphMarginOptions(
              position: .values[position - 1],
              persistLane: it['persistLane'] as bool? ?? false,
            ),
          _ => const ModelDecorationGlyphMarginOptions(),
        },
        isWholeLine: options['isWholeLine'] as bool? ?? false,
        zIndex: options['zIndex'] as int? ?? 0,
        stickiness:
            TrackedRangeStickiness.values[options['stickiness'] as int? ?? 0],
      );

  Object? describe() {
    final requiredLanes = _lanes.update();
    final layout = _viewModel.viewLayout;
    final viewport = ViewportData(
      selections: const [],
      lines: layout.getLinesViewportData(),
      whitespaces: layout.getWhitespaceViewportData(),
      viewModel: _viewModel,
    );
    final ofMargin = viewport.findMarginClasses();
    final ofLines = viewport.findLineDecorationClasses();
    final (signs: glyphs, :widgets) = _configuration.options.get(.glyphMargin)
        ? viewport.findGlyphs(_viewModel, _widgets)
        : const (signs: <int, List<Glyph>>{}, widgets: <GlyphWidgetInView>[]);
    return [
      [
        requiredLanes,
        [
          for (var i = 1; i <= _model.lineCount; i++)
            [
              for (final it in _viewModel.glyphLanes.getLanesAtLine(i))
                it.index + 1,
            ],
        ],
      ],
      [
        for (final widget in _widgets.all)
          for (final it in widgets)
            if (it.widget == widget)
              [it.lineNumber, it.laneIndex, widget.content],
      ],
      viewport.startLineNumber,
      for (var i = viewport.startLineNumber; i <= viewport.endLineNumber; i++)
        [
          ofMargin[i] ?? const <String>[],
          ofLines[i] ?? const <String>[],
          [
            for (final Glyph(:laneIndex, :className) in glyphs[i] ?? const [])
              [laneIndex, className],
          ],
        ],
    ];
  }
}
