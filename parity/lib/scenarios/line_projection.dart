import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';
import 'package:donaco/src/editor/common/view_model/model_line_projection.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'view_decorations.dart';

/// Covers `modelLineProjection.ts`: the lines of the view that a line of the
/// text becomes.
class LineProjectionScenario extends Scenario {
  const LineProjectionScenario();

  static const _texts = [
    ...['a', 'b', 'cd', ' ', '\t', 'ế', '😀', '漢', '#', '#', '"', '"'],
  ];

  static const _contents = ['', 'x', 'yz', '😀', ': số'];

  @override
  String get name => 'lineProjection';

  @override
  Object? generate(Rng rng) {
    final text = [
      for (var i = rng.below(16); i > 0; i--) _texts[rng.below(_texts.length)],
    ].join();
    final injections = [
      if (rng.below(2) == 0)
        for (var i = 1 + rng.below(4); i > 0; i--)
          {
            'offset': rng.below(text.length + 1),
            'content': _contents[rng.below(_contents.length)],
            'className': rng.below(3) == 0 ? null : 'c$i',
          },
    ]..sort((a, b) => (a['offset']! as int) - (b['offset']! as int));
    final length = injections.fold(
      text.length,
      (length, injection) => length + (injection['content']! as String).length,
    );
    return {
      'text': text,
      'injections': injections,
      // Without any the line is shown as it is.
      'breakOffsets': injections.isEmpty && rng.below(3) == 0
          ? null
          : [
              for (
                var offset = 1 + rng.below(8);
                offset < length;
                offset += 1 + rng.below(8)
              )
                offset,
              length,
            ],
      'indent': rng.below(4),
      'tokenized': rng.below(4) > 0,
      'from': rng.below(100),
      'count': rng.below(100),
      'baseViewLineNumber': 1 + rng.below(5),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final registration = tokenizationRegistry.register(
      'plaintext',
      const CommentTokenizer(),
    );
    final model = createModel(
      'before\n${input['text']}\nafter',
      Configurations(const LanguageConfiguration()),
    );
    try {
      if (input['tokenized']! as bool) {
        model.tokenization.forceTokenization(2);
      }
      return _run(model, input);
    } finally {
      model.dispose();
      registration.dispose();
    }
  }

  static Object? _run(TextModel model, Map<String, Object?> input) {
    final breakOffsets = (input['breakOffsets'] as List<Object?>?)?.cast<int>();
    final line = ModelLineProjection.create(
      breakOffsets == null
          ? null
          : ModelLineProjectionData(
              injections: [
                for (final injection
                    in (input['injections']! as List<Object?>)
                        .cast<Map<String, Object?>>())
                  LineInjection(
                    injection['offset']! as int,
                    InjectedTextOptions(
                      content: injection['content']! as String,
                      inlineClassName: injection['className'] as String?,
                    ),
                  ),
              ],
              breakOffsets: breakOffsets,
              breakOffsetsVisibleColumn: [
                for (final offset in breakOffsets) offset + 0.5,
              ],
              wrappedTextIndentLength: input['indent']! as int,
            ),
    );
    final hidden = line.copyWith(isVisible: false);
    final shown = hidden.copyWith(isVisible: true) as VisibleLineProjection;
    final base = input['baseViewLineNumber']! as int;
    final from = (input['from']! as int) % shown.viewLineCount;
    final count = 1 + (input['count']! as int) % (shown.viewLineCount - from);
    return [
      [line.isVisible, line.viewLineCount],
      [hidden.isVisible, hidden.viewLineCount],
      [shown.isVisible, shown.viewLineCount, shown.projectionData != null],
      for (var i = 0; i < shown.viewLineCount; i++)
        [
          shown.getViewLineContent(model, 2, outputLineIndex: i),
          shown.getViewLineLength(model, 2, outputLineIndex: i),
          shown.getViewLineMinColumn(i),
          shown.getViewLineMaxColumn(model, 2, outputLineIndex: i),
          shown.getViewLineContinuesWithWrappedLine(i),
          for (
            var column = shown.getViewLineMinColumn(i);
            column <= shown.getViewLineMaxColumn(model, 2, outputLineIndex: i);
            column++
          )
            [
              shown.getModelColumnOfViewPosition(i, column),
              shown.getInjectedTextAt(i, column)?.content,
              for (final affinity in PositionAffinity.values)
                '${shown.normalizePosition(i, Position(base + i, column), affinity)}',
            ],
        ],
      for (var column = 1; column <= model.getLineMaxColumn(2); column++)
        [
          shown.getViewLineNumberOfModelPosition(base, column),
          '${shown.getViewPositionOfModelPosition(base, column)}',
          for (final affinity in PositionAffinity.values)
            '${shown.getViewPositionOfModelPosition(base, column, affinity)}',
        ],
      shown
          .getViewLinesData(
            model,
            2,
            outputLineIndex: from,
            count: count,
            baseViewLineNumber: base,
          )
          .map(describeViewLine)
          .toList(),
    ];
  }
}

Object? describeViewLine(ViewLineData line) => [
  line.content,
  line.continuesWithWrappedLine,
  line.minColumn,
  line.maxColumn,
  line.startVisibleColumn,
  line.tokens.lineContent,
  for (var i = 0; i < line.tokens.count; i++)
    [line.tokens.getEndOffset(i), line.tokens.getMetadata(i) as int],
  for (final InlineDecoration(:range, :inlineClassName, :type)
      in line.inlineDecorations)
    ['$range', inlineClassName, type.index],
];
