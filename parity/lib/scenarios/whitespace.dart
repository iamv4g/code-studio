import 'package:donaco/donaco.dart';
import 'package:donaco/src/base/common/char_code.dart';
import 'package:donaco/src/editor/browser/view_parts/whitespace/whitespace.dart';
import 'package:donaco/src/editor/common/view_layout/view_line_renderer.dart';
import 'package:donaco/src/editor/common/view_layout/view_lines_viewport_data.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `whitespace.ts`: which spaces and tabs of the lines in view have a sign,
/// among wrapped lines, injected texts and selections.
class WhitespaceScenario extends Scenario {
  const WhitespaceScenario();

  @override
  String get name => 'whitespace';

  static const _texts = [
    ...['a', 'bc', 'def', 'word', ' ', ' ', ' ', '  ', '\t', '\t', ' \t'],
    ...['\u00a0', '\u3000', '漢', '😀', '\n', '\n', '\n  ', '\n\t', '\n\n'],
  ];

  static const Map<String, List<Object>> _settings = {
    'renderWhitespace': ['none', 'boundary', 'selection', 'trailing', 'all'],
    'wordWrap': ['off', 'wordWrapColumn', 'wordWrapColumn'],
    'wordWrapColumn': [3, 5, 8, 12],
    'wrappingIndent': ['none', 'same', 'indent', 'deepIndent'],
    'stopRenderingLineAfter': [-1, 1, 2, 4, 9],
  };

  @override
  Object? generate(Rng rng) {
    final text = [
      for (var i = rng.below(60); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join();
    // Not between the two halves of a character, where the port wraps in another way,
    // see port/notes/view_model.md.
    int placeForInjected() {
      final offset = rng.below(text.length + 1);
      final isInside =
          offset > 0 &&
          offset < text.length &&
          text.codeUnitAt(offset - 1) & 0xFC00 == 0xD800;
      return isInside ? offset - 1 : offset;
    }

    return {
      'text': text,
      'tabSize': 1 + rng.below(8),
      'settings': {
        for (final MapEntry(:key, value: values) in _settings.entries)
          if (key == 'renderWhitespace' || rng.below(2) == 0)
            key: values[rng.below(values.length)],
      },
      'injected': [
        for (var i = rng.below(4); i > 0; i--)
          [
            placeForInjected(),
            const [' ', ': int', '\t', 'x ', '  '][rng.below(5)],
          ],
      ],
      // They do not overlap here, as upstream then misses some, and none has the order
      // of the text.
      'selections': [for (var i = rng.below(5); i > 0; i--) rng.below(1000000)],
      'isReversed': rng.below(2) == 0,
      'scrollTop': rng.below(3) == 0 ? rng.below(300) : 0,
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final ViewContext(:configuration, :viewModel) = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    );
    try {
      model.deltaDecorations([], [
        for (final [offset as int, content as String]
            in (input['injected']! as List<Object?>).cast<List<Object?>>())
          ModelDeltaDecoration(
            range: .fromPositions(
              model.getPositionAt(offset % (model.getValueLength() + 1)),
            ),
            options: ModelDecorationOptions(
              description: 'compared',
              showIfCollapsed: true,
              after: InjectedTextOptions(content: content),
            ),
          ),
      ]);
      final layout = viewModel.viewLayout
        ..setScrollPosition(
          .immediate,
          scrollTop: (input['scrollTop']! as int).toDouble(),
        );
      final places = [
        for (final offset
            in (input['selections']! as List<Object?>).cast<int>())
          viewModel.coordinatesConverter.convertModelPositionToViewPosition(
            model.getPositionAt(offset % (model.getValueLength() + 1)),
          ),
      ]..sort((a, b) => a.compareTo(b));
      final selections = [
        for (var i = 0; i + 1 < places.length; i += 2)
          Selection.fromPositions(places[i], places[i + 1]),
      ];
      final viewport = ViewportData(
        selections: input['isReversed']! as bool
            ? selections.reversed.toList()
            : selections,
        lines: layout.getLinesViewportData(),
        whitespaces: layout.getWhitespaceViewportData(),
        viewModel: viewModel,
      );
      final options = configuration.options;
      final selected = viewport.findSelectedParts();
      return [
        viewport.startLineNumber,
        for (var i = viewport.startLineNumber; i <= viewport.endLineNumber; i++)
          if (viewport.getViewLineRenderingData(i).line case final line)
            [
              for (final offset
                  in RenderLineInput(
                    useMonospaceOptimizations: true,
                    canUseHalfwidthRightwardsArrow: true,
                    lineContent: line.content,
                    continuesWithWrappedLine: line.continuesWithWrappedLine,
                    isBasicAscii: false,
                    containsRtl: false,
                    fauxIndentLength: line.minColumn - 1,
                    lineTokens: line.tokens,
                    lineDecorations: const [],
                    tabSize: 4,
                    startVisibleColumn: 0,
                    spaceWidth: 7,
                    middotWidth: 7,
                    wsmiddotWidth: 7,
                    stopRenderingLineAfter: options.get(
                      .stopRenderingLineAfter,
                    ),
                    renderWhitespace: .none,
                    renderControlCharacters: false,
                    fontLigatures: false,
                    selectionsOnLine: null,
                    textDirection: null,
                    verticalScrollbarSize: 14,
                  ).findWhitespace(
                    options.get(.renderWhitespace),
                    selected: selected[i] ?? const [],
                  ))
                [offset + 1, line.content.codeUnitAt(offset) == CharCode.tab],
            ],
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }
}
