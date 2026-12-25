import 'package:donaco/src/editor/common/view_layout/line_heights.dart';
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';

import '../scenario.dart';

/// Covers `linesLayout.ts` and `lineHeights.ts`: where the lines and the space
/// between them are, after edits and other changes.
class LinesLayoutScenario extends Scenario {
  const LinesLayoutScenario();

  @override
  String get name => 'linesLayout';

  @override
  Object? generate(Rng rng) {
    final hasMany = rng.below(8) == 0;
    final initialLineCount = hasMany
        ? 100000 + rng.below(100000)
        : 1 + rng.below(40);
    var lineCount = initialLineCount;
    int line() => lineCount > 1000 && rng.below(2) == 0
        ? lineCount - rng.below(20)
        : 1 + rng.below(lineCount < 40 ? lineCount : 40);
    List<int> range() {
      final start = line();
      return [start, start + rng.below(rng.below(3) == 0 ? 8 : 2)];
    }

    List<Object> height() => [
      'd${rng.below(6)}',
      ...range(),
      const [5, 12.5, 20, 30, 0, 44.4][rng.below(6)],
    ];
    final hasSpaces = rng.below(4) > 0;
    final hasHeights = rng.below(3) > 0;
    final heights = [
      if (hasHeights)
        for (var i = rng.below(4); i > 0; i--) height(),
    ];
    final operations = <List<Object?>>[];
    for (var i = rng.below(8); i > 0; i--) {
      switch (rng.below(8)) {
        case 0:
          final start = line();
          final count = 1 + rng.below(6);
          operations.add(['inserted', start, start + count - 1]);
          lineCount += count;
        case 1 when lineCount > 1:
          final start = line();
          final end = (start + rng.below(8)).clamp(start, lineCount);
          if (end - start + 1 < lineCount) {
            operations.add(['deleted', start, end]);
            lineCount -= end - start + 1;
          }
        case 2 || 3 when hasHeights:
          operations.add([
            'heights',
            [
              for (var i = rng.below(3); i > 0; i--)
                rng.below(3) == 0 ? ['d${rng.below(6)}'] : height(),
            ],
          ]);
        case 4 || 5 || 6 when hasSpaces:
          operations.add([
            'spaces',
            [
              for (var i = rng.below(rng.below(2) == 0 ? 2 : 5); i > 0; i--)
                switch (rng.below(5)) {
                  0 => ['remove', rng.below(6)],
                  1 => ['change', rng.below(6), line(), rng.below(50)],
                  _ => [
                    'insert',
                    rng.below(5) == 0 ? 0 : line(),
                    rng.below(3),
                    rng.below(50),
                    rng.below(300),
                  ],
                },
            ],
          ]);
        case 7:
          operations.add(switch (rng.below(3)) {
            0 => ['padding', rng.below(20), rng.below(20)],
            1 => ['lineHeight', 1 + rng.below(30)],
            _ => [
              'flushed',
              lineCount = 1 + rng.below(40),
              [if (hasHeights) height()],
            ],
          });
      }
    }
    return {
      'lineCount': initialLineCount,
      // Asks for the heights after some of the steps only, as they are computed
      // when somebody asks
      'askEvery': 1 + rng.below(4),
      'lineHeight': 1 + rng.below(30),
      'top': rng.below(2) == 0 ? 0 : rng.below(20),
      'bottom': rng.below(2) == 0 ? 0 : rng.below(20),
      'heights': heights,
      'operations': operations,
      // A part of the whole height, and the height of the view
      'views': [
        for (var i = 0; i < 4; i++) [rng.below(1100), rng.below(800)],
      ],
      'lines': [for (var i = 0; i < 5; i++) line()],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final layout = LinesLayout(
      input['lineCount']! as int,
      defaultLineHeight: input['lineHeight']! as int,
      paddingTop: input['top']! as int,
      paddingBottom: input['bottom']! as int,
      customLineHeights: _toHeights(input['heights']),
    );
    final ids = <WhitespaceId>[];
    final lines = (input['lines']! as List<Object?>).cast<int>();
    final results = <Object?>[];
    final askEvery = input['askEvery']! as int;
    for (final (i, operation)
        in (input['operations']! as List<Object?>)
            .cast<List<Object?>>()
            .indexed) {
      switch (operation) {
        case ['inserted', final int from, final int to]:
          layout.onLinesInserted(from, to);
        case ['deleted', final int from, final int to]:
          layout.onLinesDeleted(from, to);
        case ['heights', final List<Object?> changes]:
          results.add(
            layout.changeLineHeights((accessor) => _change(accessor, changes)),
          );
        case ['spaces', final List<Object?> changes]:
          results.add(
            layout.changeWhitespace(
              (accessor) => _changeSpaces(accessor, changes, ids),
            ),
          );
        case ['padding', final int top, final int bottom]:
          layout.setPadding(top: top, bottom: bottom);
        case ['lineHeight', final int height]:
          layout.defaultLineHeight = height;
        case ['flushed', final int lineCount, final heights]:
          layout.onFlushed(lineCount, _toHeights(heights));
      }
      if (i % askEvery == 0) {
        results.add([
          layout.linesTotalHeight,
          layout.getVerticalOffsetForLineNumber(lines.first),
          layout.whitespaceMinWidth,
        ]);
      }
    }
    return [
      results,
      _describe(layout, ids),
      for (final line in lines) _describeLine(layout, line),
      for (final view in input['views']! as List<Object?>)
        if (view case [final int part, final int height])
          _describeView(
            layout,
            layout.linesTotalHeight * part ~/ 1000,
            height,
            ids,
          ),
    ];
  }

  static List<CustomLineHeightData> _toHeights(Object? heights) => [
    for (final height in heights! as List<Object?>)
      if (height case [
        final String id,
        final int start,
        final int end,
        final num lineHeight,
      ])
        CustomLineHeightData(
          id,
          startLineNumber: start,
          endLineNumber: end,
          lineHeight: lineHeight.toDouble(),
        ),
  ];

  static void _change(
    ILineHeightChangeAccessor accessor,
    List<Object?> changes,
  ) {
    for (final change in changes) {
      switch (change) {
        case [final String id]:
          accessor.removeCustomLineHeight(id);
        case [
          final String id,
          final int start,
          final int end,
          final num lineHeight,
        ]:
          accessor.insertOrChangeCustomLineHeight(
            id,
            startLineNumber: start,
            endLineNumber: end,
            lineHeight: lineHeight.toDouble(),
          );
      }
    }
  }

  static void _changeSpaces(
    IWhitespaceChangeAccessor accessor,
    List<Object?> changes,
    List<WhitespaceId> ids,
  ) {
    // Only those from before, a whitespace is not changed where it is inserted
    final count = ids.length;
    for (final change in changes) {
      switch (change) {
        case ['remove', final int index] when count > 0:
          accessor.removeWhitespace(ids[index % count]);
        case ['change', final int index, final int line, final int height]
            when count > 0:
          accessor.changeOneWhitespace(
            ids[index % count],
            afterLineNumber: line,
            height: height,
          );
        case [
          'insert',
          final int line,
          final int ordinal,
          final int height,
          final int minWidth,
        ]:
          ids.add(
            accessor.insertWhitespace(
              line,
              ordinal: ordinal,
              height: height,
              minWidth: minWidth,
            ),
          );
      }
    }
  }

  static Object? _describe(LinesLayout layout, List<WhitespaceId> ids) => [
    layout.linesTotalHeight,
    layout.whitespacesTotalHeight,
    layout.whitespaceMinWidth,
    layout.whitespacesCount,
    for (final (i, whitespace) in layout.whitespaces.indexed)
      [
        ids.indexOf(whitespace.id),
        whitespace.afterLineNumber,
        whitespace.height,
        layout.getWhitespacesAccumulatedHeight(i),
        layout.getVerticalOffsetForWhitespaceIndex(i),
      ],
    for (final (:lineNumber, :height) in layout.getCustomLineHeights())
      [lineNumber, height],
  ];

  static Object? _describeLine(LinesLayout layout, int line) => [
    layout.getLineHeightForLineNumber(line),
    layout.getWhitespaceAccumulatedHeightBeforeLineNumber(line),
    layout.getFirstWhitespaceIndexAfterLineNumber(line),
    for (final includeViewZones in const [false, true]) ...[
      layout.getVerticalOffsetForLineNumber(
        line,
        includeViewZones: includeViewZones,
      ),
      layout.getVerticalOffsetAfterLineNumber(
        line,
        includeViewZones: includeViewZones,
      ),
    ],
  ];

  static Object? _describeView(
    LinesLayout layout,
    int top,
    int height,
    List<WhitespaceId> ids,
  ) {
    Object? describe(ViewWhitespaceViewportData? data) => data == null
        ? null
        : [
            ids.indexOf(data.id),
            data.afterLineNumber,
            data.verticalOffset,
            data.height,
          ];
    final data = layout.getLinesViewportData(top, top + height);
    return [
      layout.isAfterLines(top),
      layout.isInTopPadding(top),
      layout.isInBottomPadding(top),
      layout.getLineNumberAtOrAfterVerticalOffset(top),
      layout.getWhitespaceIndexAtOrAfterVerticalOffset(top),
      describe(layout.getWhitespaceAtVerticalOffset(top)),
      layout
          .getWhitespaceViewportData(top, top + height)
          .map(describe)
          .toList(),
      data.bigNumbersDelta,
      data.startLineNumber,
      data.endLineNumber,
      data.relativeVerticalOffset,
      data.centeredLineNumber,
      data.completelyVisibleStartLineNumber,
      data.completelyVisibleEndLineNumber,
      data.lineHeight,
    ];
  }
}
