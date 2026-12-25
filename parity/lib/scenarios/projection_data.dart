import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model_line_projection_data.dart';
import 'package:donaco/src/editor/common/view_model/inline_decorations.dart';

import '../scenario.dart';

/// Covers `modelLineProjectionData.ts`, and `inlineDecorations.ts` for injected
/// text.
class ProjectionDataScenario extends Scenario {
  const ProjectionDataScenario();

  @override
  String get name => 'projectionData';

  @override
  Object? generate(Rng rng) {
    final length = rng.below(13);
    final injections = [
      for (var i = rng.below(5); i > 0; i--)
        {
          'offset': rng.below(length + 1),
          'length': rng.below(4),
          'className': rng.below(4) == 0 ? null : 'c$i',
          'affectsLetterSpacing': rng.below(2) == 0,
          'widthInEm': rng.below(2) == 0 ? null : 1,
          // null as the last one, which is the default
          'cursorStops': rng.below(5) < 4 ? rng.below(4) : null,
        },
    ]..sort((a, b) => (a['offset']! as int) - (b['offset']! as int));
    final total = [
      length,
      for (final injection in injections) injection['length']! as int,
    ].reduce((a, b) => a + b);
    return {
      'injections': injections,
      'breakOffsets': [
        for (
          var offset = 1 + rng.below(6);
          offset < total;
          offset += 1 + rng.below(6)
        )
          offset,
        total,
      ],
      'indent': rng.below(4),
      'baseViewLineNumber': 1 + rng.below(5),
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final data = ModelLineProjectionData(
      injections: [
        for (final injection
            in (input['injections']! as List<Object?>)
                .cast<Map<String, Object?>>())
          LineInjection(
            injection['offset']! as int,
            InjectedTextOptions(
              content: 'x' * (injection['length']! as int),
              inlineClassName: injection['className'] as String?,
              inlineClassNameAffectsLetterSpacing:
                  injection['affectsLetterSpacing']! as bool,
              widthInEm: (injection['widthInEm'] as int?)?.toDouble(),
              cursorStops: switch (injection['cursorStops']) {
                final int index => InjectedTextCursorStops.values[index],
                _ => .both,
              },
            ),
          ),
      ],
      breakOffsets: (input['breakOffsets']! as List<Object?>).cast(),
      breakOffsetsVisibleColumn: const [],
      wrappedTextIndentLength: input['indent']! as int,
    );
    final base = input['baseViewLineNumber']! as int;
    return [
      data.outputLineCount,
      for (var line = 0; line < data.outputLineCount; line++)
        [
          data.getMinOutputOffset(line),
          data.getMaxOutputOffset(line),
          data.getLineLength(line),
          for (
            var offset = 0;
            offset <= data.getMaxOutputOffset(line) + 1;
            offset++
          )
            [
              data.translateToInputOffset(line, offset),
              for (final affinity in PositionAffinity.values)
                '${data.normalizeOutputPosition(line, offset, affinity)}',
              switch (data.getInjectedText(line, offset)) {
                final options? => [options.content, options.inlineClassName],
                null => null,
              },
            ],
        ],
      for (var offset = 0; offset <= 14; offset++)
        [
          '${data.translateToOutputPosition(offset)}',
          for (final affinity in PositionAffinity.values)
            '${data.translateToOutputPosition(offset, affinity).toPosition(base)}',
        ],
      [
        for (final line in data.getInlineDecorations(base))
          [
            for (final InlineDecoration(:range, :inlineClassName, :type)
                in line)
              ['$range', inlineClassName, type.index],
          ],
      ],
    ];
  }
}
