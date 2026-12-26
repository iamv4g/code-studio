import 'dart:math' as math;

import '../../../common/config/editor_options.dart';
import '../../../common/core/range.dart';
import '../../../common/editor_common.dart';
import '../../../common/view_events.dart';
import '../../../common/view_model.dart';

/// The first and the last line of [ranges].
({int first, int last}) linesOfRanges(List<Range> ranges) {
  var Range(startLineNumber: first, endLineNumber: last) = ranges.first;
  for (final Range(:startLineNumber, :endLineNumber) in ranges.skip(1)) {
    first = math.min(first, startLineNumber);
    last = math.max(last, endLineNumber);
  }
  return (first: first, last: last);
}

/// Where the view has to scroll to show the lines of [event], or null if they do
/// not fit into it. [viewport] is what it shows, or will show when it scrolls
/// already.
double? computeScrollTopToReveal(
  ViewRevealEvent event,
  Viewport viewport,
  ComputedEditorOptions options, {
  required int Function(int lineNumber) topOfLine,
}) {
  final (:top, left: _, width: _, :height) = viewport;
  final bottom = top + height;
  final lineHeight = options.get(.lineHeight);
  final (:first, :last) = switch (event) {
    ViewRevealRangeRequestEvent(:final range) => linesOfRanges([range]),
    ViewRevealSelectionsRequestEvent(:final selections) => linesOfRanges(
      selections,
    ),
  };
  var boxTop = topOfLine(first).toDouble();
  var boxBottom = topOfLine(last) + lineHeight;

  if ((event.source == kMouseSource || event.isMinimal) &&
      options.get(.cursorSurroundingLinesStyle) == .exceptMouse) {
    if (!event.isMinimal) {
      // Reveal one more line above (this case is hit when dragging)
      boxTop -= lineHeight;
    }
  } else {
    final stickyScroll = options.get(.stickyScroll);
    final context = math.min(
      height / lineHeight / 2,
      math.max(
        options.get(.cursorSurroundingLines),
        stickyScroll.enabled ? stickyScroll.maxLineCount : 0,
      ),
    );
    boxTop -= context * lineHeight;
    boxBottom += math.max(0, context - 1) * lineHeight;
  }
  final type = event.verticalType;
  if (!event.isMinimal && (type == .simple || type == .bottom)) {
    // Reveal one line more when the last line would be covered by the scrollbar
    // - arrow down case or revealing a line explicitly at bottom
    boxBottom += lineHeight;
  }

  if (boxBottom - boxTop > height) {
    // Do not reveal multiple cursors if there are more than fit the viewport.
    return event is ViewRevealSelectionsRequestEvent ? null : boxTop;
  }
  final isVisible = top <= boxTop && boxBottom <= bottom;
  return switch (type) {
    .nearTopIfOutsideViewport ||
    .centerIfOutsideViewport when isVisible => top.toDouble(),
    .nearTop || .nearTopIfOutsideViewport => math.max(
      boxBottom - height,
      // We want a gap that is 20% of the viewport, but with a minimum of 5 lines
      boxTop - math.max(5 * lineHeight, height * 0.2),
    ),
    .center ||
    .centerIfOutsideViewport => math.max(0, (boxTop + boxBottom - height) / 2),
    .simple || .top || .bottom => _computeMinimumScrolling(
      top,
      bottom,
      boxTop.toInt(),
      boxBottom.toInt(),
      type,
    ).toDouble(),
  };
}

/// Where the view has to scroll sideways to show the characters of [event],
/// which are in [boxes], and how far to the right that reaches. It is null if
/// they do not fit into it.
///
/// Give no boxes when one of the ranges has several lines or its line is not in
/// view. The text has to be made as wide as the result says before the view
/// scrolls, unless one of the lines goes from right to left.
({int scrollLeft, int right})? computeScrollLeftToReveal(
  ViewRevealEvent event,
  List<({int left, int right})> boxes,
  Viewport viewport,
  ComputedEditorOptions options,
) {
  if (boxes.isEmpty) {
    return null;
  }
  final (top: _, left: viewLeft, :width, height: _) = viewport;
  var (:left, :right) = boxes.first;
  for (final box in boxes.skip(1)) {
    left = math.min(left, box.left);
    right = math.max(right, box.right);
  }
  // A box from right to left can begin before the text.
  right = math.max(0, right);
  if (!event.isMinimal) {
    // No-one wants to type near the edge of the viewport.
    left = math.max(0, left - 30);
    right += options.get(.revealHorizontalRightPadding);
  }
  if (event is ViewRevealSelectionsRequestEvent && right - left > width) {
    return null;
  }
  return (
    scrollLeft: _computeMinimumScrolling(
      viewLeft,
      viewLeft + width - options.get(.layoutInfo).verticalScrollbarWidth,
      left,
      right,
      .simple,
    ),
    right: right,
  );
}

int _computeMinimumScrolling(
  int viewStart,
  int viewEnd,
  int boxStart,
  int boxEnd,
  VerticalRevealType type,
) {
  final viewLength = viewEnd - viewStart;
  final atEnd = math.max(0, boxEnd - viewLength);
  return switch (type) {
    // What does not fit is shown from its start.
    _ when boxEnd - boxStart >= viewLength => boxStart,
    .top => boxStart,
    .bottom => atEnd,
    _ when boxStart < viewStart => boxStart,
    _ when boxEnd > viewEnd => atEnd,
    _ => viewStart,
  };
}
