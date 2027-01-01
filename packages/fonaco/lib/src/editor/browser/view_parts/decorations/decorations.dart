import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals, mergeSort, protected;

import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import 'decoration_overlay.dart';
import 'decoration_style.dart';

/// What a decoration has in a line, from the start of the text.
typedef _Box = ({
  double left,

  /// Null if it is as wide as the text can be scrolled.
  double? width,
  DecorationStyle style,
});

/// Paints the boxes of the decorations, behind the text and above what is
/// selected.
class DecorationsOverlay(
  super.context, {

  @override required final DecorationStyle? Function(String className)? styleOf,
}) extends ViewOverlay with DecorationPainter, DecorationOverlay {
  /// The boxes of the lines in view.
  Map<int, List<_Box>> _boxes = const {};

  /// Whether one of them looks different without the focus.
  bool _followsFocus = false;

  @override
  @protected
  bool concerns(ViewEvent event) {
    if (event is ViewFocusChangedEvent) {
      return _followsFocus;
    }
    return super.concerns(event) ||
        switch (event) {
          ViewDecorationsChangedEvent() ||
          // The characters may have other widths and places.
          ViewLinesChangedEvent() ||
          ViewTokensColorsChangedEvent() => true,
          ViewTokensChangedEvent() => _boxes.isNotEmpty && isInView(event),
          _ => false,
        };
  }

  @override
  bool prepareLines(RenderingContext context) {
    final before = _boxes;
    _boxes = _findBoxes(context);
    return !_haveSame(before, _boxes);
  }

  static bool _haveSame(Map<int, List<_Box>> a, Map<int, List<_Box>> b) =>
      a.length == b.length &&
      a.entries.every((it) => listEquals(it.value, b[it.key]));

  Map<int, List<_Box>> _findBoxes(RenderingContext context) {
    final styles = <String, DecorationStyle?>{};
    _followsFocus = false;
    DecorationStyle? styleNow(String className) {
      final style = findStyle(className);
      final withoutFocus = style?.withoutFocus;
      if (withoutFocus == null) return style;
      _followsFocus = true;
      return this.context.viewModel.hasFocus ? style : withoutFocus;
    }

    final decorations = [
      for (final decoration in context.viewport.getDecorationsInViewport())
        if (decoration.options.className case final className?)
          (
            className: className,
            range: decoration.range,
            options: decoration.options,
            // One without a look still keeps those beside it apart.
            style: styles.putIfAbsent(className, () => styleNow(className)),
          ),
    ];
    if (styles.values.nonNulls.isEmpty) {
      return const {};
    }
    // Those with the same look are together, in the order of their places.
    mergeSort(
      decorations,
      compare: (a, b) => switch (a.options.zIndex - b.options.zIndex) {
        0 => switch (a.className.compareTo(b.className)) {
          0 => Range.compareRangesUsingStarts(a.range, b.range),
          final result => result,
        },
        final result => result,
      },
    );

    final boxes = <int, List<_Box>>{};
    // Those of whole lines are behind the others.
    final ViewportData(:startLineNumber, :endLineNumber) = context.viewport;
    for (final (className: _, :range, :options, :style) in decorations) {
      if (options.isWholeLine && style != null) {
        final last = math.min(range.endLineNumber, endLineNumber);
        for (
          var i = math.max(range.startLineNumber, startLineNumber);
          i <= last;
          i++
        ) {
          (boxes[i] ??= []).add((left: 0, width: null, style: style));
        }
      }
    }
    _Merged? merged;
    for (final (:className, :range, :options, :style) in decorations) {
      if (options.isWholeLine) {
        continue;
      }
      final showsIfCollapsed = options.showIfCollapsed;
      final own = showsIfCollapsed && range.endColumn == 1
          ? _withoutLastLine(range)
          : range;
      // Two that touch are one, so that no border is between them.
      if (merged != null &&
          merged.className == className &&
          merged.showsIfCollapsed == showsIfCollapsed &&
          merged.range.isIntersectingOrTouching(own)) {
        merged.range = merged.range.plusRange(own);
        continue;
      }
      if (merged != null) {
        _addBoxes(boxes, merged, context);
      }
      merged = _Merged(
        className,
        own,
        style,
        showsIfCollapsed: showsIfCollapsed,
        fillsLine: options.shouldFillLineOnLineBreak,
      );
    }
    if (merged != null) {
      _addBoxes(boxes, merged, context);
    }
    return boxes;
  }

  /// Ends [range] at the end of the line before, if it has one.
  Range _withoutLastLine(Range range) {
    final Range(:startLineNumber, :startColumn, :endLineNumber) = range;
    return startLineNumber == endLineNumber
        ? range
        : Range(
            startLineNumber,
            startColumn,
            endLineNumber - 1,
            context.viewModel.getLineMaxColumn(endLineNumber - 1),
          );
  }

  void _addBoxes(
    Map<int, List<_Box>> boxes,
    _Merged decoration,
    RenderingContext context,
  ) {
    final _Merged(:className, :range, :style, :showsIfCollapsed, :fillsLine) =
        decoration;
    if (style == null) {
      return;
    }
    final FontInfo(typicalHalfwidthCharacterWidth: cellWidth) = this
        .context
        .configuration
        .options
        .get(.fontInfo);
    for (final LineVisibleRanges(
          :lineNumber,
          :ranges,
          :isOutsideRenderedLine,
          :continuesOnNextLine,
        )
        in context.linesVisibleRangesForRange(
          range,
          includesNewLines: className == 'findMatch',
        )) {
      if (isOutsideRenderedLine) {
        continue;
      }
      final isAlone = ranges.length == 1;
      for (final HorizontalRange(:left, :width) in ranges) {
        final isWidened = showsIfCollapsed && isAlone && width < cellWidth;
        (boxes[lineNumber] ??= []).add((
          left: isWidened
              // The middle stays where it is.
              ? math.max(
                  0,
                  ((left + width / 2).round() - cellWidth / 2).roundToDouble(),
                )
              : left.toDouble(),
          width: fillsLine && continuesOnNextLine && isAlone
              ? null
              : isWidened
              ? cellWidth.roundToDouble()
              : width.toDouble(),
          style: style,
        ));
      }
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final FontInfo(:pixelRatio) = context.configuration.options.get(.fontInfo);
    for (final (:left, :width, :style)
        in _boxes[lineNumber] ?? const <_Box>[]) {
      paintStyle(
        canvas,
        style,
        Rect.fromLTWH(
          box.left + left,
          box.top,
          style.widthOn(width ?? box.width, pixelRatio: pixelRatio),
          box.height,
        ),
      );
    }
  }
}

/// Decorations of one class that touch each other.
class _Merged(
  final String className,
  var Range range,
  final DecorationStyle? style, {
  required final bool showsIfCollapsed,

  /// Taken from the first one.
  required final bool fillsLine,
});
