import 'package:collection/collection.dart';

import '../coordinates_converter.dart';
import '../core/range.dart';
import '../model.dart';

/// The height that a decoration gives to the lines of the view from
/// [startLineNumber] to [endLineNumber], in pixels.
class const CustomLineHeightData(
  final String decorationId, {
  required final int startLineNumber,
  required final int endLineNumber,
  required final double lineHeight,
}) {
  /// The lines of the view that [decoration] covers. Its height is a multiple of
  /// [defaultLineHeight].
  factory ofDecoration(
    ModelDecoration decoration,
    ICoordinatesConverter converter, {
    required int defaultLineHeight,
  }) {
    final Range(:startLineNumber, :endLineNumber) = converter
        .convertModelRangeToViewRange(decoration.range);
    return CustomLineHeightData(
      decoration.id,
      startLineNumber: startLineNumber,
      endLineNumber: endLineNumber,
      lineHeight: (decoration.options.lineHeight ?? 0) * defaultLineHeight,
    );
  }
}

/// A line with a height of its own, see
/// [LineHeightsManager.getCustomLineHeights].
typedef CustomLineHeight = ({int lineNumber, int height});

/// The heights of the lines of the view, for all lines without a height of
/// their own [defaultLineHeight].
///
/// A line that several decorations give a height has the largest of them. The
/// decorations are kept as ranges, and move at once with the lines. From them
/// the parts of the text with one height are computed when somebody asks, so
/// that a question costs a binary search, however long the ranges are.
class LineHeightsManager(
  int defaultLineHeight,
  List<CustomLineHeightData> customLineHeights,
) {
  int _defaultLineHeight = defaultLineHeight;

  final Map<String, _Range> _ranges = {};

  /// The parts of the text with heights of their own, in order, or null when
  /// they have to be computed again.
  List<_Segment>? _segments;

  List<CustomLineHeight>? _customLineHeights;

  this {
    for (final CustomLineHeightData(
          :decorationId,
          :startLineNumber,
          :endLineNumber,
          :lineHeight,
        )
        in customLineHeights) {
      insertOrChangeCustomLineHeight(
        decorationId,
        startLineNumber: startLineNumber,
        endLineNumber: endLineNumber,
        lineHeight: lineHeight,
      );
    }
  }

  int get defaultLineHeight => _defaultLineHeight;
  set defaultLineHeight(int value) {
    _defaultLineHeight = value;
    _invalidate();
  }

  void _invalidate() {
    _segments = null;
    _customLineHeights = null;
  }

  void insertOrChangeCustomLineHeight(
    String decorationId, {
    required int startLineNumber,
    required int endLineNumber,
    required double lineHeight,
  }) {
    if (endLineNumber < startLineNumber) {
      removeCustomLineHeight(decorationId);
      return;
    }
    _ranges[decorationId] = _Range(
      startLineNumber,
      endLineNumber,
      lineHeight.round(),
    );
    _invalidate();
  }

  void removeCustomLineHeight(String decorationId) {
    if (_ranges.remove(decorationId) != null) {
      _invalidate();
    }
  }

  void onLinesDeleted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    for (final range in _ranges.values) {
      if (range.end < fromLineNumber) {
        continue;
      }
      final startsBefore = range.start < fromLineNumber;
      if (range.start > toLineNumber) {
        range.start -= count;
      } else if (!startsBefore) {
        range.start = fromLineNumber;
      }
      if (range.end > toLineNumber) {
        range.end -= count;
      } else {
        // As in the text, a range whose lines are all gone stays on the line
        // that takes their place.
        range.end = startsBefore ? fromLineNumber - 1 : fromLineNumber;
      }
      _invalidate();
    }
  }

  void onLinesInserted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    for (final range in _ranges.values) {
      if (range.end < fromLineNumber) {
        continue;
      }
      range.end += count;
      if (range.start >= fromLineNumber) {
        range.start += count;
      }
      _invalidate();
    }
  }

  int heightForLineNumber(int lineNumber) {
    final segments = _segments ??= _computeSegments();
    final index = _findSegment(segments, lineNumber);
    return index >= 0 && lineNumber <= segments[index].end
        ? segments[index].height
        : _defaultLineHeight;
  }

  /// The height of all lines up to [lineNumber] and with it.
  int getAccumulatedLineHeightsIncludingLineNumber(int lineNumber) {
    final segments = _segments ??= _computeSegments();
    final index = _findSegment(segments, lineNumber);
    if (index < 0) {
      return _defaultLineHeight * lineNumber;
    }
    final segment = segments[index];
    return lineNumber <= segment.end
        ? segment.top + segment.height * (lineNumber - segment.start + 1)
        : segment.bottom + _defaultLineHeight * (lineNumber - segment.end);
  }

  /// The lines with a height of their own, in order. The same list is returned
  /// until the heights change, so that callers can compare it with the last one
  /// they got.
  List<CustomLineHeight> getCustomLineHeights() =>
      _customLineHeights ??= .unmodifiable([
        for (final _Segment(:start, :end, :height)
            in _segments ??= _computeSegments())
          for (var line = start; line <= end; line++)
            (lineNumber: line, height: height),
      ]);

  /// The last segment that starts at [lineNumber] or before it, or -1.
  static int _findSegment(List<_Segment> segments, int lineNumber) {
    var low = 0;
    var high = segments.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (segments[middle].start <= lineNumber) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low - 1;
  }

  List<_Segment> _computeSegments() {
    if (_ranges.isEmpty) {
      return const [];
    }
    final ranges = _ranges.values.toList()..sort((a, b) => a.start - b.start);
    final result = <_Segment>[];
    // Those that have begun, the highest first
    final active = HeapPriorityQueue<_Range>((a, b) => b.height - a.height);
    var next = 0;
    var line = 0;
    while (true) {
      while (active.isNotEmpty && active.first.end < line) {
        active.removeFirst();
      }
      if (active.isEmpty) {
        if (next == ranges.length) {
          return result;
        }
        line = ranges[next].start;
      }
      while (next < ranges.length && ranges[next].start <= line) {
        active.add(ranges[next++]);
      }
      final _Range(:end, :height) = active.first;
      final segmentEnd = next < ranges.length && ranges[next].start <= end
          ? ranges[next].start - 1
          : end;
      final previous = result.lastOrNull;
      result.add(
        _Segment(
          line,
          segmentEnd,
          height,
          top: previous == null
              ? _defaultLineHeight * (line - 1)
              : previous.bottom +
                    _defaultLineHeight * (line - previous.end - 1),
        ),
      );
      line = segmentEnd + 1;
    }
  }
}

/// The lines to which a decoration gives a height.
class _Range(var int start, var int end, final int height);

/// Lines after one another with the same height.
class const _Segment(
  final int start,
  final int end,
  final int height, {

  /// The height of all lines before it.
  required final int top,
}) {
  int get bottom => top + height * (end - start + 1);
}
