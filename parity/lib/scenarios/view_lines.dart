import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../scenario.dart';

/// Covers what `viewLines.ts` and `viewLayer.ts` do without a page: where the
/// view scrolls to show a place, and which lines it keeps after a change of the
/// text.
class ViewLinesScenario extends Scenario {
  const ViewLinesScenario();

  @override
  String get name => 'viewLines';

  @override
  Object? generate(Rng rng) {
    final isRange = rng.below(2) == 0;
    // Most of what has to be seen is near what is in view.
    final lineHeight = 8 + rng.below(30);
    final top = rng.below(4) == 0 ? 0 : rng.below(6000);
    final height = 20 + rng.below(rng.below(4) == 0 ? 60 : 900);
    int line() =>
        (top ~/ lineHeight + rng.below(2 * height ~/ lineHeight + 9) - 9).clamp(
          1,
          2000,
        );
    final left = rng.below(3) == 0 ? 0 : rng.below(900);
    final width = 60 + rng.below(700);
    final first = line();
    return {
      'settings': {
        'cursorSurroundingLines': rng.below(3) == 0 ? rng.below(30) : 0,
        if (rng.below(3) == 0) 'cursorSurroundingLinesStyle': 'all',
        'stickyScroll': {
          'enabled': rng.below(2) == 0,
          'maxLineCount': 1 + rng.below(20),
        },
        if (rng.below(2) == 0) 'revealHorizontalRightPadding': rng.below(90),
        if (rng.below(2) == 0)
          'scrollbar': {'verticalScrollbarSize': rng.below(30)},
      },
      'lineHeight': lineHeight,
      'viewport': [top, left, width, height],
      'source': const ['mouse', 'keyboard', 'api'][rng.below(3)],
      'minimal': rng.below(3) == 0,
      'type': rng.below(VerticalRevealType.values.length),
      'boxes': [
        for (var i = isRange ? 1 : 1 + rng.below(3); i > 0; i--)
          () {
            final start = (left + rng.below(2 * width) - width ~/ 2).clamp(
              0,
              5000,
            );
            return [start, start + rng.below(rng.below(3) == 0 ? width : 40)];
          }(),
      ],
      'ranges': [
        for (var i = isRange ? 1 : 1 + rng.below(3); i > 0; i--)
          () {
            final start = rng.below(3) == 0 ? line() : first;
            return [start, 1, start + rng.below(4) * rng.below(4), 1];
          }(),
      ],
      'isRange': isRange,
      'operations': [
        ['show', 20, 20 + rng.below(20)],
        for (var i = 1 + rng.below(8); i > 0; i--)
          () {
            final start = 10 + rng.below(40);
            return [
              const ['show', 'deleted', 'inserted', 'changed', 'tokens'][rng
                  .below(5)],
              start,
              start + rng.below(rng.below(3) == 0 ? 25 : 4),
            ];
          }(),
      ],
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    return [
      _reveal(input),
      _keepLines((input['operations']! as List).cast<List<Object?>>()),
    ];
  }

  static Object? _reveal(Map<String, Object?> input) {
    final [top, left, width, height] = (input['viewport']! as List).cast<int>();
    final options =
        EditorOptions.fromJson(input['settings']! as Map<String, Object?>)
            .validate()
            .compute(
              EnvironmentalOptions(
                outerWidth: width.toDouble(),
                outerHeight: height.toDouble(),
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
                  typicalHalfwidthCharacterWidth: 8,
                  typicalFullwidthCharacterWidth: 16,
                  canUseHalfwidthRightwardsArrow: true,
                  spaceWidth: 8,
                  middotWidth: 8,
                  wsmiddotWidth: 8,
                  maxDigitWidth: 8,
                  isTrusted: true,
                ),
                emptySelectionClipboard: true,
              ),
            );
    final viewport = (top: top, left: left, width: width, height: height);
    final source = input['source']! as String;
    final isMinimal = input['minimal']! as bool;
    final type = VerticalRevealType.values[input['type']! as int];
    final selections = [
      for (final range in input['ranges']! as List)
        if ((range as List).cast<int>() case [
          final startLine,
          final startColumn,
          final endLine,
          final endColumn,
        ])
          Selection(startLine, startColumn, endLine, endColumn),
    ];
    final event = input['isRange']! as bool
        ? ViewRevealRangeRequestEvent(
            selections.single,
            source: source,
            isMinimal: isMinimal,
            verticalType: type,
            revealsHorizontally: true,
            scrollType: .immediate,
          )
        : ViewRevealSelectionsRequestEvent(
            selections,
            source: source,
            isMinimal: isMinimal,
            verticalType: type,
            revealsHorizontally: true,
            scrollType: .immediate,
          );
    final target = computeScrollLeftToReveal(
      event,
      [
        for (final box in input['boxes']! as List)
          if ((box as List).cast<int>() case [final left, final right])
            (left: left, right: right),
      ],
      viewport,
      options,
    );
    return [
      switch (computeScrollTopToReveal(
        event,
        viewport,
        options,
        topOfLine: (line) => (line - 1) * (input['lineHeight']! as int),
      )) {
        // Upstream says with this number that nothing has to be done.
        -1 => null,
        final top => top,
      },
      if (target case (:final scrollLeft, :final right))
        [scrollLeft, right]
      else
        null,
    ];
  }

  static Object? _keepLines(List<List<Object?>> operations) {
    var next = 0;
    var removed = <int>[];
    final changed = <int>{};
    final lines = VisibleLines(
      () => _Line(next++, changed.add, (id) => removed.add(id)),
    );
    return [
      for (final operation in operations)
        if (operation case [final String name, final int from, final int to])
          () {
            removed = [];
            var result = false;
            switch (name) {
              case 'show':
                lines.show(from, to);
              case 'deleted':
                lines.deleteLines(from, to);
              case 'inserted':
                lines.insertLines(from, to);
              default:
                result = lines.invalidateLines(from, to);
            }
            return [
              result,
              lines.startLineNumber,
              [for (final line in lines.lines) line.id],
              removed..sort(),
              changed.toList()..sort(),
            ];
          }(),
    ];
  }
}

class _Line(
  final int id,
  final void Function(int id) _onInvalidated,
  final void Function(int id) _onDisposed,
) implements IVisibleLine {
  @override
  void invalidate() => _onInvalidated(id);

  @override
  void dispose() => _onDisposed(id);
}
