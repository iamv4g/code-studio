import 'dart:math' as math;

import 'package:collection/collection.dart';

import 'line_heights.dart';

/// Names a whitespace. No two are equal, also not in two editors.
extension type const WhitespaceId(int value);

/// Space between two lines of the view that belongs to no line, such as that of
/// a view zone.
class EditorWhitespace(
  final WhitespaceId id,
  var int _afterLineNumber,
  var int _ordinal,
  var int _height,
  var int _minWidth,
) {
  /// The line in front of it, 0 at the start of the text.
  int get afterLineNumber => _afterLineNumber;

  /// The order among those behind the same line.
  int get ordinal => _ordinal;

  int get height => _height;

  /// The height of all whitespaces up to this one and with it, when
  /// [LinesLayout] has computed it.
  int _accumulatedHeight = 0;
}

/// A whitespace with its place from the top of the text, in pixels.
typedef ViewWhitespaceViewportData = ({
  WhitespaceId id,
  int afterLineNumber,
  int verticalOffset,
  int height,
});

/// The lines that a view shows, and where they are.
class const PartialViewLinesViewportData({
  /// What is taken off from all of [relativeVerticalOffset], so that they stay
  /// below 1000000. Browsers cannot place an element much further down.
  required final int bigNumbersDelta,

  /// The first line of which something is visible.
  required final int startLineNumber,

  /// The last line of which something is visible.
  required final int endLineNumber,

  /// The top of each line from [startLineNumber] to [endLineNumber].
  required final List<int> relativeVerticalOffset,

  /// The line in the middle of the view.
  required final int centeredLineNumber,

  /// The first line that is completely visible.
  required final int completelyVisibleStartLineNumber,

  /// The last line that is completely visible.
  required final int completelyVisibleEndLineNumber,

  /// The height of a line that has none of its own.
  required final int lineHeight,
});

/// Changes many whitespaces together.
abstract interface class IWhitespaceChangeAccessor {
  WhitespaceId insertWhitespace(
    int afterLineNumber, {
    required int ordinal,
    required int height,
    required int minWidth,
  });

  /// The order among those behind the same line and the least width stay as they
  /// are without [ordinal] and [minWidth].
  void changeOneWhitespace(
    WhitespaceId id, {
    required int afterLineNumber,
    required int height,
    int? ordinal,
    int? minWidth,
  });

  void removeWhitespace(WhitespaceId id);
}

/// Changes the heights of many lines together.
abstract interface class ILineHeightChangeAccessor {
  void insertOrChangeCustomLineHeight(
    String decorationId, {
    required int startLineNumber,
    required int endLineNumber,
    required double lineHeight,
  });

  void removeCustomLineHeight(String decorationId);
}

/// Layouting of objects that take vertical space (by having a height) and push
/// down other objects.
///
/// These objects are basically either text (lines) or spaces between those lines
/// (whitespaces). This provides commodity operations for working with lines that
/// contain whitespace that pushes lines lower (vertically).
class LinesLayout(
  var int _lineCount, {
  required int defaultLineHeight,
  required var int _paddingTop,
  required var int _paddingBottom,
  List<CustomLineHeightData> customLineHeights = const [],
}) {
  static int _lastWhitespaceId = 0;

  LineHeightsManager _lineHeights = LineHeightsManager(
    defaultLineHeight,
    customLineHeights,
  );

  /// Ordered by the line in front, and then by the ordinal.
  List<EditorWhitespace> _whitespaces = [];

  /// The same ones, to find one without a search.
  final Map<WhitespaceId, EditorWhitespace> _whitespaceById = {};

  /// How many of [_whitespaces] know their accumulated height.
  int _accumulatedCount = 0;

  int? _whitespaceMinWidth;

  /// What [getLinesViewportData] gave last, or null if something has changed
  /// since.
  PartialViewLinesViewportData? _lastViewport;

  int _lastTop = 0;
  int _lastBottom = 0;

  /// Find the insertion index for a new value inside a sorted array of values.
  /// If the value is already present in the sorted array, the insertion index
  /// will be after the already existing value.
  static int findInsertionIndex(
    List<EditorWhitespace> whitespaces, {
    required int afterLineNumber,
    required int ordinal,
  }) {
    var low = 0;
    var high = whitespaces.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      final whitespace = whitespaces[middle];
      if (whitespace._afterLineNumber < afterLineNumber ||
          whitespace._afterLineNumber == afterLineNumber &&
              whitespace._ordinal <= ordinal) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  set defaultLineHeight(int value) {
    _lastViewport = null;
    _lineHeights.defaultLineHeight = value;
  }

  void setPadding({required int top, required int bottom}) {
    _lastViewport = null;
    _paddingTop = top;
    _paddingBottom = bottom;
  }

  /// Takes a new number of lines, whose heights are [customLineHeights]. The
  /// whitespaces stay.
  void onFlushed(int lineCount, List<CustomLineHeightData> customLineHeights) {
    _lastViewport = null;
    _lineCount = lineCount;
    _lineHeights = LineHeightsManager(
      _lineHeights.defaultLineHeight,
      customLineHeights,
    );
  }

  /// Returns whether [callback] changed anything.
  bool changeLineHeights(
    void Function(ILineHeightChangeAccessor accessor) callback,
  ) {
    final accessor = _LineHeightChanges(this);
    callback(accessor);
    return accessor.hasChanges;
  }

  /// Returns whether [callback] changed anything. The changes are made when it
  /// ends, also when it throws.
  bool changeWhitespace(
    void Function(IWhitespaceChangeAccessor accessor) callback,
  ) {
    final accessor = _WhitespaceChanges();
    try {
      callback(accessor);
    } finally {
      _commit(accessor);
    }
    return accessor.count > 0;
  }

  void _commit(_WhitespaceChanges changes) {
    final _WhitespaceChanges(:inserts, changes: moves, :removes, :count) =
        changes;
    if (count == 0) {
      return;
    }
    _lastViewport = null;
    if (inserts.isNotEmpty ||
        removes.isNotEmpty ||
        moves.values.any((it) => it.minWidth != null)) {
      _whitespaceMinWidth = null;
    }
    for (final whitespace in inserts) {
      _whitespaceById[whitespace.id] = whitespace;
    }
    removes.forEach(_whitespaceById.remove);
    if (count == 1) {
      for (final whitespace in inserts) {
        _insertWhitespace(whitespace);
      }
      for (final MapEntry(key: id, :value) in moves.entries) {
        _changeOneWhitespace(id, value);
      }
      removes.forEach(_removeWhitespace);
      return;
    }

    final whitespaces = [
      for (final whitespace in _whitespaces.followedBy(inserts))
        if (!removes.contains(whitespace.id)) whitespace,
    ];
    if (moves.isNotEmpty) {
      for (final whitespace in whitespaces) {
        if (moves[whitespace.id] case final change?) {
          whitespace
            .._afterLineNumber = change.afterLineNumber
            .._height = change.height
            .._ordinal = change.ordinal ?? whitespace._ordinal
            .._minWidth = change.minWidth ?? whitespace._minWidth;
        }
      }
    }
    // Keeps the order of equal ones
    mergeSort(
      whitespaces,
      compare: (a, b) => a._afterLineNumber == b._afterLineNumber
          ? a._ordinal - b._ordinal
          : a._afterLineNumber - b._afterLineNumber,
    );
    _whitespaces = whitespaces;
    _accumulatedCount = 0;
  }

  void _insertWhitespace(EditorWhitespace whitespace) {
    final index = findInsertionIndex(
      _whitespaces,
      afterLineNumber: whitespace._afterLineNumber,
      ordinal: whitespace._ordinal,
    );
    _whitespaces.insert(index, whitespace);
    _accumulatedCount = math.min(_accumulatedCount, index);
  }

  void _changeOneWhitespace(WhitespaceId id, _WhitespaceChange change) {
    final index = _findWhitespaceIndex(id);
    if (index == -1) {
      return;
    }
    final whitespace = _whitespaces[index];
    final ordinal = change.ordinal ?? whitespace._ordinal;
    whitespace
      .._height = change.height
      .._minWidth = change.minWidth ?? whitespace._minWidth;
    _accumulatedCount = math.min(_accumulatedCount, index);
    if (whitespace._afterLineNumber != change.afterLineNumber ||
        whitespace._ordinal != ordinal) {
      _whitespaces.removeAt(index);
      whitespace
        .._afterLineNumber = change.afterLineNumber
        .._ordinal = ordinal;
      _insertWhitespace(whitespace);
    }
  }

  void _removeWhitespace(WhitespaceId id) {
    final index = _findWhitespaceIndex(id);
    if (index != -1) {
      _whitespaces.removeAt(index);
      _accumulatedCount = math.min(_accumulatedCount, index);
    }
  }

  int _findWhitespaceIndex(WhitespaceId id) =>
      _whitespaces.indexWhere((whitespace) => whitespace.id == id);

  /// Notify the layouter that lines have been deleted (a continuous zone of
  /// lines).
  void onLinesDeleted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    _lastViewport = null;
    _lineCount -= count;
    for (
      var i = _findFirstWhitespaceFrom(fromLineNumber);
      i < _whitespaces.length;
      i++
    ) {
      final whitespace = _whitespaces[i];
      // If the line in front of it is gone, it moves in front of the first
      // deleted line.
      whitespace._afterLineNumber = math.max(
        fromLineNumber - 1,
        whitespace._afterLineNumber - count,
      );
    }
    _sortWhitespacesBehind(fromLineNumber - 1);
    _lineHeights.onLinesDeleted(fromLineNumber, toLineNumber);
  }

  /// Puts those behind the line [lineNumber] into their order, which can have come
  /// there from several lines.
  void _sortWhitespacesBehind(int lineNumber) {
    final start = _findFirstWhitespaceFrom(lineNumber);
    final end = _findFirstWhitespaceFrom(lineNumber + 1);
    if (end - start > 1) {
      mergeSort(
        _whitespaces,
        start: start,
        end: end,
        compare: (a, b) => a._ordinal - b._ordinal,
      );
      _accumulatedCount = math.min(_accumulatedCount, start);
    }
  }

  /// Notify the layouter that lines have been inserted (a continuous zone of
  /// lines).
  void onLinesInserted(int fromLineNumber, int toLineNumber) {
    final count = toLineNumber - fromLineNumber + 1;
    _lastViewport = null;
    _lineCount += count;
    for (
      var i = _findFirstWhitespaceFrom(fromLineNumber);
      i < _whitespaces.length;
      i++
    ) {
      _whitespaces[i]._afterLineNumber += count;
    }
    _lineHeights.onLinesInserted(fromLineNumber, toLineNumber);
  }

  /// The first whitespace behind the line [lineNumber] or a later one, or the
  /// number of all if there is none.
  int _findFirstWhitespaceFrom(int lineNumber) {
    var low = 0;
    var high = _whitespaces.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_whitespaces[middle]._afterLineNumber < lineNumber) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  List<EditorWhitespace> get whitespaces => _whitespaces.toList();

  EditorWhitespace? getWhitespaceById(WhitespaceId id) => _whitespaceById[id];

  /// Those behind [count] lines from [fromLineNumber] on.
  Iterable<EditorWhitespace> getWhitespacesBehind(
    int fromLineNumber,
    int count,
  ) => _whitespaces.getRange(
    _findFirstWhitespaceFrom(fromLineNumber),
    _findFirstWhitespaceFrom(fromLineNumber + count),
  );

  int get whitespacesCount => _whitespaces.length;

  EditorWhitespace getWhitespace(int index) => _whitespaces[index];

  /// The height of all whitespaces.
  int get whitespacesTotalHeight => _getHeightOfFirst(_whitespaces.length);

  /// The height of the whitespaces up to that at [index] and with it.
  int getWhitespacesAccumulatedHeight(int index) =>
      _getHeightOfFirst(index + 1);

  /// The height of the first [count] whitespaces.
  int _getHeightOfFirst(int count) {
    if (count == 0) {
      return 0;
    }
    if (_accumulatedCount < count) {
      var height = _accumulatedCount == 0
          ? 0
          : _whitespaces[_accumulatedCount - 1]._accumulatedHeight;
      for (var i = _accumulatedCount; i < count; i++) {
        final whitespace = _whitespaces[i];
        whitespace._accumulatedHeight = height += whitespace._height;
      }
      _accumulatedCount = count;
    }
    return _whitespaces[count - 1]._accumulatedHeight;
  }

  /// The width of the widest whitespace.
  int get whitespaceMinWidth => _whitespaceMinWidth ??= _whitespaces.fold<int>(
    0,
    (width, whitespace) => math.max(width, whitespace._minWidth),
  );

  /// The height of all lines and whitespaces, with the padding.
  int get linesTotalHeight =>
      _lineHeights.getAccumulatedLineHeightsIncludingLineNumber(_lineCount) +
      whitespacesTotalHeight +
      _paddingTop +
      _paddingBottom;

  /// The height of the whitespaces before the line [lineNumber].
  int getWhitespaceAccumulatedHeightBeforeLineNumber(int lineNumber) =>
      _getHeightOfFirst(_findFirstWhitespaceFrom(lineNumber));

  /// The index of the first whitespace behind the line [lineNumber] or a later
  /// one, or -1.
  int getFirstWhitespaceIndexAfterLineNumber(int lineNumber) {
    final index = _findFirstWhitespaceFrom(lineNumber);
    return index < _whitespaces.length ? index : -1;
  }

  /// The top of a line. With [includeViewZones] that of the whitespaces directly
  /// before it.
  int getVerticalOffsetForLineNumber(
    int lineNumber, {
    bool includeViewZones = false,
  }) =>
      (lineNumber > 1
          ? _lineHeights.getAccumulatedLineHeightsIncludingLineNumber(
              lineNumber - 1,
            )
          : 0) +
      getWhitespaceAccumulatedHeightBeforeLineNumber(
        lineNumber - (includeViewZones ? 1 : 0),
      ) +
      _paddingTop;

  /// The bottom of a line. With [includeViewZones] that of the whitespaces
  /// directly behind it.
  int getVerticalOffsetAfterLineNumber(
    int lineNumber, {
    bool includeViewZones = false,
  }) =>
      _lineHeights.getAccumulatedLineHeightsIncludingLineNumber(lineNumber) +
      getWhitespaceAccumulatedHeightBeforeLineNumber(
        lineNumber + (includeViewZones ? 1 : 0),
      ) +
      _paddingTop;

  int getLineHeightForLineNumber(int lineNumber) =>
      _lineHeights.heightForLineNumber(lineNumber);

  /// The lines with a height of their own, in order. The same list is returned
  /// until the heights change.
  List<CustomLineHeight> getCustomLineHeights() =>
      _lineHeights.getCustomLineHeights();

  /// Whether [verticalOffset] is below all lines.
  bool isAfterLines(num verticalOffset) => verticalOffset > linesTotalHeight;

  bool isInTopPadding(num verticalOffset) =>
      _paddingTop != 0 && verticalOffset < _paddingTop;

  bool isInBottomPadding(num verticalOffset) =>
      _paddingBottom != 0 &&
      verticalOffset >= linesTotalHeight - _paddingBottom;

  /// The first line that ends below [verticalOffset], or the last one.
  int getLineNumberAtOrAfterVerticalOffset(int verticalOffset) {
    var low = 1;
    var high = _lineCount;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (verticalOffset >= getVerticalOffsetAfterLineNumber(middle)) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// The lines that are visible between two vertical offsets.
  PartialViewLinesViewportData getLinesViewportData(int top, int bottom) {
    // Who scrolls and draws asks for the same several times.
    if (_lastViewport case final last?
        when top == _lastTop && bottom == _lastBottom) {
      return last;
    }
    _lastTop = top;
    _lastBottom = bottom;
    return _lastViewport = _computeLinesViewportData(top, bottom);
  }

  PartialViewLinesViewportData _computeLinesViewportData(int top, int bottom) {
    final defaultLineHeight = _lineHeights.defaultLineHeight;
    final startLineNumber = getLineNumberAtOrAfterVerticalOffset(top);
    final startOffset = getVerticalOffsetForLineNumber(startLineNumber);
    // Lines stay at multiples of their height.
    final bigNumbersDelta = defaultLineHeight == 0
        ? 0
        : startOffset ~/
              500000 *
              500000 ~/
              defaultLineHeight *
              defaultLineHeight;

    var whitespaceIndex = _findFirstWhitespaceFrom(startLineNumber);
    var endLineNumber = _lineCount;
    var centeredLineNumber = -1;
    var lastOffset = startOffset;
    var offset = startOffset;
    final offsets = <int>[];
    final heights = _lineHeights.heightsFrom(startLineNumber);
    var heightEnd = heights.end ?? _lineCount;
    for (var line = startLineNumber; line <= _lineCount; line++) {
      lastOffset = offset;
      offsets.add(offset - bigNumbersDelta);
      if (line > heightEnd) {
        heights.moveTo(line);
        heightEnd = heights.end ?? _lineCount;
      }
      offset += heights.height;
      // The middle, or the first line behind it if that is in a whitespace
      if (centeredLineNumber == -1 && top + bottom < 2 * offset) {
        centeredLineNumber = line;
      }
      for (
        ;
        whitespaceIndex < _whitespaces.length &&
            _whitespaces[whitespaceIndex]._afterLineNumber == line;
        whitespaceIndex++
      ) {
        offset += _whitespaces[whitespaceIndex]._height;
      }
      if (offset >= bottom) {
        endLineNumber = line;
        break;
      }
    }
    if (centeredLineNumber == -1) {
      centeredLineNumber = endLineNumber;
    }

    var completelyVisibleStart = startLineNumber;
    var completelyVisibleEnd = endLineNumber;
    if (completelyVisibleStart < completelyVisibleEnd && startOffset < top) {
      completelyVisibleStart++;
    }
    if (completelyVisibleStart < completelyVisibleEnd &&
        lastOffset + heights.height > bottom) {
      completelyVisibleEnd--;
    }
    return PartialViewLinesViewportData(
      bigNumbersDelta: bigNumbersDelta,
      startLineNumber: startLineNumber,
      endLineNumber: endLineNumber,
      relativeVerticalOffset: offsets,
      centeredLineNumber: centeredLineNumber,
      completelyVisibleStartLineNumber: completelyVisibleStart,
      completelyVisibleEndLineNumber: completelyVisibleEnd,
      lineHeight: defaultLineHeight,
    );
  }

  /// The top of the whitespace at [index].
  int getVerticalOffsetForWhitespaceIndex(int index) =>
      _lineHeights.getAccumulatedLineHeightsIncludingLineNumber(
        _whitespaces[index]._afterLineNumber,
      ) +
      _getHeightOfFirst(index) +
      _paddingTop;

  /// The first whitespace that ends below [verticalOffset], or -1.
  int getWhitespaceIndexAtOrAfterVerticalOffset(int verticalOffset) {
    var low = 0;
    var high = _whitespaces.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (verticalOffset >=
          getVerticalOffsetForWhitespaceIndex(middle) +
              _whitespaces[middle]._height) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low < _whitespaces.length ? low : -1;
  }

  /// The whitespace at [verticalOffset], or null.
  ViewWhitespaceViewportData? getWhitespaceAtVerticalOffset(
    int verticalOffset,
  ) {
    final index = getWhitespaceIndexAtOrAfterVerticalOffset(verticalOffset);
    if (index == -1) {
      return null;
    }
    final data = _getWhitespaceData(index);
    return data.verticalOffset <= verticalOffset ? data : null;
  }

  /// The whitespaces of which something is visible between two vertical offsets.
  List<ViewWhitespaceViewportData> getWhitespaceViewportData(
    int top,
    int bottom,
  ) {
    final start = getWhitespaceIndexAtOrAfterVerticalOffset(top);
    if (start == -1) {
      return const [];
    }
    final result = <ViewWhitespaceViewportData>[];
    for (var i = start; i < _whitespaces.length; i++) {
      final data = _getWhitespaceData(i);
      if (data.verticalOffset >= bottom) {
        break;
      }
      result.add(data);
    }
    return result;
  }

  ViewWhitespaceViewportData _getWhitespaceData(int index) {
    final EditorWhitespace(:id, :afterLineNumber, :height) =
        _whitespaces[index];
    return (
      id: id,
      afterLineNumber: afterLineNumber,
      verticalOffset: getVerticalOffsetForWhitespaceIndex(index),
      height: height,
    );
  }
}

typedef _WhitespaceChange = ({
  int afterLineNumber,
  int height,
  int? ordinal,
  int? minWidth,
});

/// The changes of whitespaces that wait for their end.
class _WhitespaceChanges() implements IWhitespaceChangeAccessor {
  final List<EditorWhitespace> inserts = [];
  final Map<WhitespaceId, _WhitespaceChange> changes = {};
  final Set<WhitespaceId> removes = {};

  /// How often something was asked for, also twice for one whitespace.
  int count = 0;

  @override
  WhitespaceId insertWhitespace(
    int afterLineNumber, {
    required int ordinal,
    required int height,
    required int minWidth,
  }) {
    count++;
    final id = WhitespaceId(++LinesLayout._lastWhitespaceId);
    inserts.add(
      EditorWhitespace(id, afterLineNumber, ordinal, height, minWidth),
    );
    return id;
  }

  @override
  void changeOneWhitespace(
    WhitespaceId id, {
    required int afterLineNumber,
    required int height,
    int? ordinal,
    int? minWidth,
  }) {
    count++;
    changes[id] = (
      afterLineNumber: afterLineNumber,
      height: height,
      ordinal: ordinal,
      minWidth: minWidth,
    );
  }

  @override
  void removeWhitespace(WhitespaceId id) {
    count++;
    removes.add(id);
  }
}

class _LineHeightChanges(final LinesLayout _layout)
    implements ILineHeightChangeAccessor {
  bool hasChanges = false;

  @override
  void insertOrChangeCustomLineHeight(
    String decorationId, {
    required int startLineNumber,
    required int endLineNumber,
    required double lineHeight,
  }) {
    hasChanges = true;
    _layout
      .._lastViewport = null
      .._lineHeights.insertOrChangeCustomLineHeight(
        decorationId,
        startLineNumber: startLineNumber,
        endLineNumber: endLineNumber,
        lineHeight: lineHeight,
      );
  }

  @override
  void removeCustomLineHeight(String decorationId) {
    hasChanges = true;
    _layout
      .._lastViewport = null
      .._lineHeights.removeCustomLineHeight(decorationId);
  }
}
