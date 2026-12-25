import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/js_number.dart';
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
/// that a question costs a binary search, however long the ranges are. These
/// segments move with the lines too, where an edit changes no height.
class LineHeightsManager(
  int defaultLineHeight,
  List<CustomLineHeightData> customLineHeights,
) {
  int _defaultLineHeight = defaultLineHeight;

  final Map<String, _Range> _ranges = {};

  /// All of [_ranges] but [_newRanges], by their start, which an edit of the
  /// lines leaves in order. Has removed ones until the segments are computed.
  List<_Range> _orderedRanges = [];
  final List<_Range> _newRanges = [];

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
    final height = lineHeight.round();
    if (_ranges[decorationId] case final range?) {
      if (range.start == startLineNumber &&
          range.end == endLineNumber &&
          range.height == height) {
        return;
      }
      range.isRemoved = true;
    }
    final range = _Range(startLineNumber, endLineNumber, height);
    _ranges[decorationId] = range;
    _newRanges.add(range);
    _invalidate();
  }

  void removeCustomLineHeight(String decorationId) {
    if (_ranges.remove(decorationId) case final range?) {
      range.isRemoved = true;
      _invalidate();
    }
  }

  void onLinesDeleted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    void move(_Range range) {
      if (range.end < fromLineNumber) {
        return;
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
    }

    _orderedRanges.forEach(move);
    _newRanges.forEach(move);
    if (_segments case final segments?) {
      final index = _findSegment(segments, toLineNumber);
      final segment = index < 0 ? null : segments[index];
      if (segment == null || segment.end < fromLineNumber) {
        // Only lines without a height of their own
        _moveSegments(segments, index + 1, -count, _defaultLineHeight);
      } else if (toLineNumber < segment.end &&
          _findSegment(segments, fromLineNumber) == index) {
        // A lower range whose lines are all gone is still inside of it.
        segment.end -= count;
        _moveSegments(segments, index + 1, -count, segment.height);
      } else {
        _invalidate();
      }
    }
  }

  void onLinesInserted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    // The height that the new lines have because they are inside of a range
    int? height;
    void move(_Range range) {
      if (range.end < fromLineNumber) {
        return;
      }
      range.end += count;
      if (range.start >= fromLineNumber) {
        range.start += count;
      } else {
        height = math.max(height ?? range.height, range.height);
      }
    }

    _orderedRanges.forEach(move);
    _newRanges.forEach(move);
    if (_segments case final segments?) {
      final index = _findSegment(segments, fromLineNumber - 1);
      if (height == null) {
        _moveSegments(segments, index + 1, count, _defaultLineHeight);
      } else if (segments[index].height == height) {
        segments[index].end += count;
        _moveSegments(segments, index + 1, count, height!);
      } else {
        // A higher range ends before the new lines.
        _invalidate();
      }
    }
  }

  /// Moves the segments from [index] on by [count] lines, which are [height]
  /// pixels high.
  void _moveSegments(
    List<_Segment> segments,
    int index,
    int count,
    int height,
  ) {
    for (var i = index; i < segments.length; i++) {
      segments[i]
        ..start += count
        ..end += count
        ..top += count * height;
    }
    _customLineHeights = null;
  }

  int heightForLineNumber(int lineNumber) {
    final segments = _segments ??= _computeSegments();
    final index = _findSegment(segments, lineNumber);
    return index >= 0 && lineNumber <= segments[index].end
        ? segments[index].height
        : _defaultLineHeight;
  }

  /// The heights of [lineNumber] and of the lines behind it.
  LineHeightRuns heightsFrom(int lineNumber) {
    final segments = _segments ??= _computeSegments();
    final index = _findSegment(segments, lineNumber);
    return LineHeightRuns._(
      segments,
      _defaultLineHeight,
      index >= 0 && lineNumber <= segments[index].end ? index : index + 1,
    )..moveTo(lineNumber);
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

  /// Brings [_newRanges] into [_orderedRanges] and leaves out what was removed.
  List<_Range> _orderRanges() {
    _newRanges.sort((a, b) => a.start - b.start);
    final result = <_Range>[];
    var next = 0;
    void addNew(int end) {
      while (next < _newRanges.length && _newRanges[next].start < end) {
        final range = _newRanges[next++];
        if (!range.isRemoved) {
          result.add(range);
        }
      }
    }

    for (final range in _orderedRanges) {
      if (!range.isRemoved) {
        addNew(range.start);
        result.add(range);
      }
    }
    addNew(kMaxSafeInteger);
    _newRanges.clear();
    return _orderedRanges = result;
  }

  List<_Segment> _computeSegments() {
    final ranges = _orderRanges();
    final result = <_Segment>[];
    // Those that have begun, the highest first
    final active = HeapPriorityQueue<_Range>((a, b) => b.height - a.height);
    var next = 0;
    // The first one is that of the first range.
    late int line;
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
class _Range(var int start, var int end, final int height) {
  bool isRemoved = false;
}

/// The heights of lines that follow each other, in runs of the same height.
///
/// It looks for the first line only, and must not be used after a change of the
/// heights.
final class LineHeightRuns._(
  final List<_Segment> _segments,
  final int _defaultLineHeight,

  /// The first segment that does not end before the current run
  var int _next,
) {
  /// The height of the lines up to [end].
  int height = 0;

  /// The last line of the run, or null if nothing ends it.
  int? end;

  /// Goes to the run that begins with [lineNumber], the line after [end].
  void moveTo(int lineNumber) {
    final segment = _next < _segments.length ? _segments[_next] : null;
    if (segment != null && segment.start <= lineNumber) {
      height = segment.height;
      end = segment.end;
      _next++;
    } else {
      height = _defaultLineHeight;
      end = segment == null ? null : segment.start - 1;
    }
  }
}

/// Lines after one another with the same height.
class _Segment(
  var int start,
  var int end,
  final int height, {

  /// The height of all lines before it.
  required var int top,
}) {
  int get bottom => top + height * (end - start + 1);
}
