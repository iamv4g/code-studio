import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../view_parts/view_lines/line_text.dart';
import '../view_parts/view_lines/view_line.dart';
import '../view_parts/view_lines/view_lines.dart';

/// What the parts of the view are prepared with: what is in view, and where the
/// characters of its lines are.
class const RenderingContext(
  final ViewLayout viewLayout,
  final ViewportData viewport,
  final ViewLines _lines,
) {
  /// What draws the characters of the lines.
  LineTypesetter get typesetter => _lines.typesetter;

  /// A line in view as it is drawn, or null for one that is not in view.
  ViewLine? getLine(int lineNumber) => _lines.getLine(lineNumber);

  /// Where a cursor stands, or null if its line is not in view.
  HorizontalPosition? visibleRangeForPosition(Position position) =>
      _lines.visibleRangeForPosition(position);

  /// The places of the characters of [range] in the lines in view. With
  /// [includesNewLines] the end of a line of the text counts as a character.
  List<LineVisibleRanges> linesVisibleRangesForRange(
    Range range, {
    required bool includesNewLines,
  }) => _lines.linesVisibleRangesForRange(
    range,
    includesNewLines: includesNewLines,
  );
}

/// From where to where something reaches in a line, in whole pixels.
@immutable
class const HorizontalRange(final int left, final int width) {
  new rounded(double left, double width) : this(left.round(), width.round());

  int get right => left + width;

  @override
  bool operator ==(Object other) =>
      other is HorizontalRange && left == other.left && width == other.width;

  @override
  int get hashCode => Object.hash(left, width);

  @override
  String toString() => '[$left,$width]';
}

/// Where the characters of a range are in one line.
class const LineVisibleRanges(
  final int lineNumber,

  /// Several where the direction changes.
  final List<HorizontalRange> ranges, {

  /// Whether they are behind the end of what is drawn of a line that is too
  /// long.
  required final bool isOutsideRenderedLine,

  /// Whether the range goes on in the next line.
  required final bool continuesOnNextLine,
});

/// Where a cursor stands in a line.
class const HorizontalPosition(
  final double originalLeft, {
  required final bool isOutsideRenderedLine,
}) {
  int get left => originalLeft.round();
}
