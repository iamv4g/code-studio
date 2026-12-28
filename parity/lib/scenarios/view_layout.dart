import 'package:donaco/src/base/common/event.dart';
import 'package:donaco/src/base/common/lifecycle.dart';
import 'package:donaco/src/base/common/scrollable.dart';
import 'package:donaco/src/editor/common/config/editor_configuration.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:donaco/src/editor/common/view_layout/line_heights.dart';
import 'package:donaco/src/editor/common/view_layout/lines_layout.dart';
import 'package:donaco/src/editor/common/view_layout/view_layout.dart';
import 'package:donaco/src/editor/common/view_model.dart';

import '../scenario.dart';

/// Covers `viewLayout.ts` and `scrollable.ts`: the size of the content and the
/// place of the view, after edits, other options and scrolling, also in steps.
class ViewLayoutScenario extends Scenario {
  const ViewLayoutScenario();

  @override
  String get name => 'viewLayout';

  @override
  Object? generate(Rng rng) => _generate(rng);

  @override
  Object? run(Object? input) => _run(input! as Map<String, Object?>);
}

Map<String, Object?> _generateSettings(Rng rng) => {
  for (final (name, value) in <(String, Object?)>[
    ('padding', {'top': rng.below(30), 'bottom': rng.below(200)}),
    ('scrollBeyondLastColumn', rng.below(12)),
    ('scrollBeyondLastLine', rng.below(2) == 0),
    ('smoothScrolling', rng.below(3) > 0),
    ('wordWrap', const ['off', 'on', 'wordWrapColumn'][rng.below(3)]),
    (
      'scrollbar',
      {
        'horizontal': const ['auto', 'hidden', 'visible'][rng.below(3)],
        'horizontalScrollbarSize': rng.below(20),
        'verticalScrollbarSize': rng.below(20),
        'ignoreHorizontalScrollbarInContentHeight': rng.below(3) == 0,
      },
    ),
    (
      'minimap',
      {
        'enabled': rng.below(3) > 0,
        'side': const ['left', 'right', 'right'][rng.below(3)],
      },
    ),
  ])
    if (rng.below(3) > 0) name: value,
};

Map<String, Object?> _generate(Rng rng) {
  var lineCount = 1 + rng.below(rng.below(2) == 0 ? 8 : 300);
  final initialLineCount = lineCount;
  final width = rng.below(10) == 0 ? rng.below(100) : 100 + rng.below(700);
  final height = rng.below(10) == 0 ? 0 : 40 + rng.below(600);
  final lineHeight = 8 + rng.below(24);
  // Upstream gets some changes of the heights wrong: when lines are deleted, when
  // one is removed, and when one is added to two others. These are left to the
  // scenario linesLayout, which corrects them.
  final hasHeights = rng.below(4) == 0;
  var heights = 0;
  var heightsNow = 0;
  List<Object> customHeight() {
    final start = 1 + rng.below(lineCount);
    heightsNow++;
    return ['d${heights++}', start, start + rng.below(3), 5 + rng.below(60)];
  }

  double position() => (rng.below(4000) - 200) / 2;
  int line() => 1 + rng.below(lineCount);

  List<Object?> operation() {
    switch (rng.below(17)) {
      case 0:
        return [
          'options',
          _generateSettings(rng),
          rng.below(3) == 0 ? rng.below(800) : width,
          rng.below(3) == 0 ? rng.below(600) : height,
          !hasHeights && rng.below(4) == 0 ? 8 + rng.below(24) : lineHeight,
        ];
      case 1:
        final start = 1 + rng.below(lineCount + 1);
        final count = 1 + rng.below(rng.below(4) == 0 ? 100 : 3);
        lineCount += count;
        return ['inserted', start, start + count - 1];
      case 2 when !hasHeights && lineCount > 1:
        final start = line();
        final end = (start + rng.below(100)).clamp(start, lineCount);
        if (end - start + 1 == lineCount) {
          return ['height'];
        }
        lineCount -= end - start + 1;
        return ['deleted', start, end];
      case 3:
        lineCount = 1 + rng.below(100);
        heightsNow = 0;
        return [
          'flushed',
          lineCount,
          [if (hasHeights) customHeight()],
        ];
      case 4 when hasHeights && heightsNow < 2:
        return [
          'heights',
          [for (var i = rng.below(3); i > 0; i--) customHeight()],
        ];
      case 5:
        return [
          'spaces',
          [
            for (var i = rng.below(3); i > 0; i--)
              [rng.below(lineCount + 1), rng.below(100), rng.below(1500)],
          ],
        ];
      case 6:
        // Of the spaces that are there by then. Without a height it goes away.
        return [
          'space',
          rng.below(100),
          rng.below(lineCount + 1),
          rng.below(3) == 0 ? null : rng.below(100),
        ];
      case 7 || 8:
        return ['maxLineWidth', rng.below(4000) / 4];
      case 9:
        return ['overlayWidth', rng.below(4000) / 4];
      case 10:
        return ['delta', position() / 10, position() / 10];
      case 11 || 12 || 13:
        return [
          'scroll',
          rng.below(3) == 0 ? 1 : 0,
          rng.below(3) == 0 ? null : position(),
          rng.below(4) == 0 ? null : position(),
        ];
      default:
        return ['wait', rng.below(60)];
    }
  }

  return {
    'lineCount': initialLineCount,
    'heights': [
      if (hasHeights)
        for (var i = rng.below(3); i > 0; i--) customHeight(),
    ],
    'settings': _generateSettings(rng),
    'width': width,
    'height': height,
    'lineHeight': lineHeight,
    'typicalWidth': (20 + rng.below(40)) / 4,
    'operations': [for (var i = 1 + rng.below(15); i > 0; i--) operation()],
    'offsets': [for (var i = 0; i < 3; i++) (rng.below(12000) - 400) / 2],
    'line': line(),
  };
}

class _Configuration(var ComputedEditorOptions _options)
    implements IEditorConfiguration {
  @override
  ComputedEditorOptions get options => _options;

  /// Sets the options and returns what is new, or null.
  ConfigurationChangedEvent? change(ComputedEditorOptions options) {
    final event = options.changesFrom(_options);
    _options = options;
    return event;
  }

  @override
  Event<ConfigurationChangedEvent> get onDidChange => .none;

  @override
  Event<ConfigurationChangedEvent> get onDidChangeFast => .none;

  @override
  set modelLineCount(int value) {}

  @override
  set viewLineCount(int value) {}
  @override
  set glyphMarginDecorationLaneCount(int value) {}

  @override
  void dispose() {}
}

List<CustomLineHeightData> _toHeights(Object? heights) => [
  for (final height in heights! as List<Object?>)
    if (height case [
      final String id,
      final int start,
      final int end,
      final int lineHeight,
    ])
      CustomLineHeightData(
        id,
        startLineNumber: start,
        endLineNumber: end,
        lineHeight: lineHeight.toDouble(),
      ),
];

Object? _run(Map<String, Object?> input) {
  final typicalWidth = (input['typicalWidth']! as num).toDouble();
  ComputedEditorOptions compute(
    Object? settings,
    int width,
    int height,
    int lineHeight,
  ) =>
      EditorOptions.fromJson(settings! as Map<String, Object?>)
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
                lineHeight: lineHeight,
                letterSpacing: 0,
                isMonospace: true,
                typicalHalfwidthCharacterWidth: typicalWidth,
                typicalFullwidthCharacterWidth: 2 * typicalWidth,
                canUseHalfwidthRightwardsArrow: true,
                spaceWidth: typicalWidth,
                middotWidth: typicalWidth,
                wsmiddotWidth: typicalWidth,
                maxDigitWidth: typicalWidth,
                isTrusted: true,
              ),
              emptySelectionClipboard: true,
            ),
          );

  final configuration = _Configuration(
    compute(
      input['settings'],
      input['width']! as int,
      input['height']! as int,
      input['lineHeight']! as int,
    ),
  );
  var now = 1000;
  final frames = <void Function()>[];
  final layout = ViewLayout(
    configuration,
    input['lineCount']! as int,
    _toHeights(input['heights']),
    scheduleAtNextAnimationFrame: (callback) {
      frames.add(callback);
      return toDisposable(() => frames.remove(callback));
    },
    now: () => now,
  );

  final spaceIds = <WhitespaceId>[];
  final results = <Object?>[_describe(layout)];
  final store = DisposableStore()
    ..add(layout)
    ..add(
      layout.onDidScroll.listen(
        (event) => results.add([
          'scrolled',
          ..._describeState(event.oldState),
          ..._describeState(event.state),
          event.widthChanged,
          event.scrollWidthChanged,
          event.scrollLeftChanged,
          event.heightChanged,
          event.scrollHeightChanged,
          event.scrollTopChanged,
          event.inSmoothScrolling,
        ]),
      ),
    )
    ..add(
      layout.onDidContentSizeChange.listen(
        (event) => results.add([
          'size',
          event.contentWidth,
          event.contentHeight,
          event.contentWidthChanged,
          event.contentHeightChanged,
        ]),
      ),
    );

  for (final operation in input['operations']! as List<Object?>) {
    switch (operation) {
      case [
        'options',
        final settings,
        final int width,
        final int height,
        final int lineHeight,
      ]:
        final options = compute(settings, width, height, lineHeight);
        if (configuration.change(options) case final event?) {
          layout.onConfigurationChanged(event);
        }
      case ['height']:
        layout.onHeightMaybeChanged();
      case ['inserted', final int from, final int to]:
        layout
          ..onLinesInserted(from, to)
          ..onHeightMaybeChanged();
      case ['deleted', final int from, final int to]:
        layout
          ..onLinesDeleted(from, to)
          ..onHeightMaybeChanged();
      case ['flushed', final int lineCount, final heights]:
        layout
          ..onFlushed(lineCount, _toHeights(heights))
          ..onHeightMaybeChanged();
      case ['heights', final heights]:
        results.add(
          layout.changeLineHeights((accessor) {
            for (final height in _toHeights(heights)) {
              accessor.insertOrChangeCustomLineHeight(
                height.decorationId,
                startLineNumber: height.startLineNumber,
                endLineNumber: height.endLineNumber,
                lineHeight: height.lineHeight,
              );
            }
          }),
        );
      case ['spaces', final List<Object?> spaces]:
        results.add(
          layout.changeWhitespace((accessor) {
            for (final space in spaces) {
              if (space case [
                final int line,
                final int height,
                final int minWidth,
              ]) {
                spaceIds.add(
                  accessor.insertWhitespace(
                    line,
                    ordinal: 0,
                    height: height,
                    minWidth: minWidth,
                  ),
                );
              }
            }
          }),
        );
      case ['space', final int index, final int line, final int? height]
          when spaceIds.isNotEmpty:
        final id = spaceIds[index % spaceIds.length];
        results.add(
          layout.changeWhitespace((accessor) {
            if (height == null) {
              spaceIds.remove(id);
              accessor.removeWhitespace(id);
            } else {
              accessor.changeOneWhitespace(
                id,
                afterLineNumber: line,
                height: height,
              );
            }
          }),
        );
      case ['maxLineWidth', final num width]:
        layout.maxLineWidth = width.toDouble();
      case ['overlayWidth', final num width]:
        layout.overlayWidgetsMinWidth = width.toDouble();
      case ['delta', final num left, final num top]:
        layout.deltaScrollNow(left.toDouble(), top.toDouble());
      case ['scroll', final int type, final num? left, final num? top]:
        final scrollLeft = left?.toDouble();
        final scrollTop = top?.toDouble();
        results.add(
          _describeState(
            layout.validateScrollPosition(
              scrollLeft: scrollLeft,
              scrollTop: scrollTop,
            ),
          ).sublist(4),
        );
        layout.setScrollPosition(
          .values[type],
          scrollLeft: scrollLeft,
          scrollTop: scrollTop,
        );
      case ['wait', final int time]:
        now += time;
        final callbacks = frames.toList();
        frames.clear();
        for (final callback in callbacks) {
          callback();
        }
    }
    results.add(_describe(layout));
  }

  final offsets = (input['offsets']! as List<Object?>).cast<num>();
  final line = input['line']! as int;
  results.addAll([
    for (final offset in offsets)
      [
        layout.isAfterLines(offset),
        layout.isInTopPadding(offset),
        layout.isInBottomPadding(offset),
        layout.getLineNumberAtVerticalOffset(offset),
        _describeSpace(layout.getWhitespaceAtVerticalOffset(offset)),
        _describeLines(layout.getLinesViewportDataAtScrollTop(offset)),
      ],
    _describeLines(layout.getLinesViewportData()),
    layout.getWhitespaceViewportData().map(_describeSpace).toList(),
    layout.whitespaces.length,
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
    layout.getLineHeightForLineNumber(line),
    for (final (:lineNumber, :height) in layout.getCustomLineHeights())
      [lineNumber, height],
  ]);
  store.dispose();
  return results;
}

/// The size and then the position.
List<Object?> _describeState(ScrollState state) => [
  state.width,
  state.scrollWidth,
  state.height,
  state.scrollHeight,
  state.scrollLeft,
  state.scrollTop,
];

Object? _describe(ViewLayout layout) {
  List<int> describe(Viewport viewport) => [
    viewport.top,
    viewport.left,
    viewport.width,
    viewport.height,
  ];
  final state = layout.saveState();
  return [
    layout.contentWidth,
    layout.scrollWidth,
    layout.contentHeight,
    layout.scrollHeight,
    layout.currentScrollLeft,
    layout.currentScrollTop,
    layout.hasPendingScrollAnimation,
    describe(layout.currentViewport),
    describe(layout.futureViewport),
    [state.scrollTop, state.scrollTopWithoutViewZones, state.scrollLeft],
  ];
}

Object? _describeSpace(ViewWhitespaceViewportData? data) => data == null
    ? null
    : [data.afterLineNumber, data.verticalOffset, data.height];

Object? _describeLines(PartialViewLinesViewportData data) => [
  data.startLineNumber,
  data.endLineNumber,
  data.relativeVerticalOffset,
  data.centeredLineNumber,
  data.completelyVisibleStartLineNumber,
  data.completelyVisibleEndLineNumber,
];
