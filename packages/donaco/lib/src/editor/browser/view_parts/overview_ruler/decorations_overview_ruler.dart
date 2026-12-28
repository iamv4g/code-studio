import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/color.dart';
import '../../../common/core/selection.dart';
import '../../../common/model.dart';
import '../../../common/view_layout/view_layout.dart';
import '../../../common/view_model.dart';

/// Where something is painted in the overview ruler, in whole pixels of the screen
/// from its corner.
typedef OverviewMark = ({
  EditorColor color,
  int left,
  int top,
  int width,
  int height,
});

/// The overview ruler, which stands for the whole height of the text, and where the
/// marks are in it.
class const OverviewRulerLayout(
  final ViewLayout _layout, {

  /// The size of the ruler in whole pixels of the screen.
  required final int width,
  required final int height,

  /// How many marks have room beside each other: 1 to 3.
  required final int laneCount,
  required final int lineHeight,
  required final double pixelRatio,
}) {
  /// The marks of [groups] in their order. A group without a color has none.
  ///
  /// Marks that follow each other in one lane and touch are one, so that those of
  /// one color and lane are not many more than the ruler has pixels.
  List<OverviewMark> findMarks(Iterable<OverviewRulerDecorationsGroup> groups) {
    if (_isEmpty) {
      return const [];
    }
    // A mark that is less high than this cannot be seen well.
    final half = (6 * pixelRatio).toInt() ~/ 2;
    final marks = <OverviewMark>[];
    for (final OverviewRulerDecorationsGroup(:color, :lines) in groups) {
      if (color == null) {
        continue;
      }
      OverviewRulerLane? openLane;
      var openTop = 0, openBottom = 0;
      for (final (:lane, :from, :to) in lines) {
        var top = _placeOf(_layout.getVerticalOffsetForLineNumber(from));
        var bottom = _placeOf(
          _layout.getVerticalOffsetForLineNumber(to) + lineHeight,
        );
        if (bottom - top < 2 * half) {
          final middle = _keepInside((top + bottom) ~/ 2, half);
          top = middle - half;
          bottom = middle + half;
        }
        if (lane == openLane && top <= openBottom + 1) {
          openBottom = math.max(openBottom, bottom);
          continue;
        }
        if (openLane != null) {
          marks.add(_mark(color, openLane, openTop, openBottom));
        }
        openLane = lane;
        openTop = top;
        openBottom = bottom;
      }
      if (openLane != null) {
        marks.add(_mark(color, openLane, openTop, openBottom));
      }
    }
    return marks;
  }

  /// The marks of the cursors at the ends of [selections], which are in the lines of
  /// the view. Without a color they have none.
  ///
  /// One alone has the color [single]. Of several the first one is [primary].
  List<OverviewMark> findCursorMarks(
    List<Selection> selections, {
    required EditorColor? single,
    required EditorColor? primary,
    required EditorColor? secondary,
  }) {
    if (_isEmpty) {
      return const [];
    }
    final cursors = [
      for (final (i, selection) in selections.indexed)
        if (switch (i) {
              _ when selections.length == 1 => single,
              0 => primary,
              _ => secondary,
            }
            case final color?)
          (color: color, position: selection.position),
    ];
    mergeSort(cursors, compare: (a, b) => a.position.compareTo(b.position));
    final markHeight = (2 * pixelRatio).toInt();
    final half = markHeight ~/ 2;
    final marks = <OverviewMark>[];
    for (final (:color, :position) in cursors) {
      final middle = _keepInside(
        _placeOf(_layout.getVerticalOffsetForLineNumber(position.lineNumber)),
        half,
      );
      final top = middle - half;
      if (marks.lastOrNull case final last?
          when last.color == color && top <= last.top + last.height + 1) {
        marks.last = _mark(color, .full, last.top, top + markHeight);
      } else {
        marks.add(_mark(color, .full, top, top + markHeight));
      }
    }
    return marks;
  }

  bool get _isEmpty => width <= 0 || height <= 0 || laneCount <= 0;

  /// Which pixel stands for a place in the text.
  int _placeOf(int offset) =>
      (offset * (height / _layout.scrollHeight)).toInt();

  /// The place nearest to [middle] that has room for [half] a mark on both sides.
  int _keepInside(int middle, int half) => middle < half
      ? half
      : middle + half > height
      ? height - half
      : middle;

  OverviewMark _mark(
    EditorColor color,
    OverviewRulerLane lane,
    int top,
    int bottom,
  ) {
    final (left, right) = _sidesOf(lane);
    return (
      color: color,
      left: left,
      top: top,
      width: right - left,
      height: bottom - top,
    );
  }

  /// Where [lane] begins and ends. The first pixel belongs to the border.
  (int left, int right) _sidesOf(OverviewRulerLane lane) {
    final room = width - 1;
    final half = room ~/ 2;
    final third = room ~/ 3;
    final (from, to) = switch ((laneCount, lane)) {
      (1, _) || (_, .full) => (0, room),
      (2, .right) => (half, room),
      // The one in the center has the room of the left one.
      (2, _) => (0, half),
      (_, .left) => (0, third),
      (_, .center) => (third, room - third),
      _ => (room - third, room),
    };
    return (1 + from, 1 + to);
  }
}
