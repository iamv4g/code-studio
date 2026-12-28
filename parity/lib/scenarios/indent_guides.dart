import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/view_parts/indent_guides/indent_guides.dart';
import 'package:donaco/src/editor/common/text_model_guides.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Covers `indentGuides.ts`: the guides of the indentation and of the pairs of
/// brackets in the lines in view, among wrapped and hidden lines, and which of them
/// are those of the cursor.
class IndentGuidesScenario extends Scenario {
  const IndentGuidesScenario();

  @override
  String get name => 'indentGuides';

  static const _texts = [
    ...['a', 'bcd', 'word word', ' ', '{', '}', '(', ')', '{}', '{ a }'],
    ...['\n', '\n\n', '\n  ', '\n    ', '\n      ', '\n        ', '\n\t'],
    ...['\n\t\t', '\n  \t', '\n}', '\n  }', '\n    }', '\n  a}', '\n    )'],
    ...['{\n  ', '{\n    ', '(\n\t', '漢'],
  ];

  static const Map<String, List<Object>> _guides = {
    'bracketPairs': [true, false, 'active', true],
    'bracketPairsHorizontal': [true, false, 'active'],
    'highlightActiveBracketPair': [true, false],
    'indentation': [true, true, true, false],
    'highlightActiveIndentation': [true, false, 'always'],
  };

  @override
  Object? generate(Rng rng) => {
    'text': [
      for (var i = rng.below(60); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join(),
    'tabSize': 1 + rng.below(8),
    'indentSize': 1 + rng.below(8),
    'offSide': rng.below(3) == 0,
    'settings': {
      'guides': {
        for (final MapEntry(:key, value: values) in _guides.entries)
          if (rng.below(3) > 0) key: values[rng.below(values.length)],
      },
      if (rng.below(3) == 0) ...{
        'wordWrap': 'wordWrapColumn',
        'wordWrapColumn': const [3, 5, 8, 12][rng.below(4)],
        'wrappingIndent': const [
          'none',
          'same',
          'indent',
          'deepIndent',
        ][rng.below(4)],
      },
    },
    'hidden': rng.below(3) == 0
        ? [1 + rng.below(1000), 1 + rng.below(1000)]
        : null,
    'cursors': [for (var i = 1 + rng.below(4); i > 0; i--) rng.below(1000000)],
    'scrollTop': rng.below(3) == 0 ? rng.below(400) : 0,
  };

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(
      LanguageConfiguration(
        brackets: const [(open: '{', close: '}'), (open: '(', close: ')')],
        folding: FoldingRules(offSide: input['offSide']! as bool),
      ),
    );
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
      indentSize: input['indentSize']! as int,
    );
    final ViewContext(:configuration, :viewModel) = createViewContext(
      model,
      input['settings']! as Map<String, Object?>,
      configurations,
    );
    try {
      if (input['hidden'] case final List<Object?> hidden) {
        final [from, to] = [
          for (final line in hidden.cast<int>()) 1 + line % model.lineCount,
        ]..sort();
        viewModel.setHiddenAreas([Range(from, 1, to, 1)]);
      }
      final layout = viewModel.viewLayout
        ..setScrollPosition(
          .immediate,
          scrollTop: (input['scrollTop']! as int).toDouble(),
        );
      final options = configuration.options;
      final spaceWidth = options.get(.fontInfo).spaceWidth;
      return [
        for (final offset in (input['cursors']! as List<Object?>).cast<int>())
          if (layout.getLinesViewportData() case final lines)
            [
              lines.startLineNumber,
              for (final guides in viewModel.getGuides(
                lines.startLineNumber,
                lines.endLineNumber,
                cursor: viewModel.coordinatesConverter
                    .convertModelPositionToViewPosition(
                      model.getPositionAt(
                        offset % (model.getValueLength() + 1),
                      ),
                    ),
                options: options.get(.guides),
              ))
                [for (final guide in guides) _describe(guide, spaceWidth)],
            ],
      ];
    } finally {
      viewModel.dispose();
      model.dispose();
    }
  }

  static List<Object?> _describe(IndentGuide guide, double spaceWidth) {
    final left = switch (guide.column) {
      final column? => 1000.0 * column,
      null => 1000 + (guide.visibleColumn! - 1) * spaceWidth,
    };
    final line = guide.horizontalLine;
    return [
      '${guide.className} ${switch (line?.top) {
        null => 'vertical',
        true => 'horizontal-top',
        false => 'horizontal-bottom',
      }}',
      left,
      line == null ? spaceWidth : 1000 * line.endColumn - left,
    ];
  }
}
