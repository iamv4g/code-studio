import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../common/config/editor_layout_info.dart';
import '../../common/coordinates_converter.dart';
import '../../common/core/cursor_columns.dart';
import '../../common/core/position.dart';
import '../../common/core/range.dart';
import '../../common/cursor/cursor_atomic_move_operations.dart';
import '../../common/model.dart';
import '../../common/view_layout/lines_layout.dart';
import '../../common/view_model/view_context.dart';
import '../view_parts/content_widgets/content_widgets.dart';
import '../view_parts/editor_widgets.dart';
import '../view_parts/overlay_widgets/overlay_widgets.dart';

/// What is under the mouse. All places are those of the view.
sealed class const MouseTarget({
  /// The column under the mouse if the line went on for ever: a line can be
  /// shorter than where the mouse is.
  required final int mouseColumn,
}) {
  /// The place of the text that is meant, if there is one.
  Position? get position;

  /// The characters that are meant, or an empty range at [position].
  Range? get range => switch (position) {
    final position? => .fromPositions(position),
    null => null,
  };

  /// The same with places of the text, which are other ones where lines wrap or
  /// are hidden, or have text that is only shown.
  MouseTarget toModel(ICoordinatesConverter converter) {
    Position convert(Position position) =>
        converter.convertViewPositionToModelPosition(position);
    return switch (this) {
      UnknownTarget() || ContentWidgetTarget() || OverlayWidgetTarget() => this,
      TextTarget(:final position, :final range, :final injectedText) =>
        TextTarget(
          convert(position),
          mouseColumn: mouseColumn,
          range: converter.convertViewRangeToModelRange(range),
          injectedText: injectedText,
        ),
      EmptyTarget(
        :final position,
        :final isOutsideLines,
        :final distanceToText,
      ) =>
        EmptyTarget(
          convert(position),
          mouseColumn: mouseColumn,
          isOutsideLines: isOutsideLines,
          distanceToText: distanceToText,
        ),
      ViewZoneTarget(:final position, :final zone, :final isInMargin) =>
        ViewZoneTarget(
          convert(position),
          mouseColumn: mouseColumn,
          zone: zone.toModel(converter),
          isInMargin: isInMargin,
        ),
      MarginTarget(
        :final part,
        :final range,
        :final isAfterLines,
        :final offset,
        :final lane,
      ) =>
        MarginTarget(
          part,
          mouseColumn: mouseColumn,
          range: converter.convertViewRangeToModelRange(range),
          isAfterLines: isAfterLines,
          offset: offset,
          lane: lane,
        ),
      ScrollbarTarget(:final position) => ScrollbarTarget(
        convert(position),
        mouseColumn: mouseColumn,
      ),
      OutsideTarget(:final position, :final side, :final distance) =>
        OutsideTarget(
          convert(position),
          mouseColumn: mouseColumn,
          side: side,
          distance: distance,
        ),
    };
  }
}

/// Nothing that the editor knows.
class const UnknownTarget({required super.mouseColumn}) extends MouseTarget {
  @override
  Position? get position => null;
}

/// A character, or a cursor.
class const TextTarget(
  @override final Position position, {
  required super.mouseColumn,
  required final Range? _range,

  /// The text under the mouse that is only shown and does not belong to the
  /// model. Then [position] is beside it.
  required final InjectedTextOptions? injectedText,
}) extends MouseTarget {
  @override
  Range get range => _range ?? .fromPositions(position);
}

/// The room beside or below the text.
class const EmptyTarget(
  @override final Position position, {
  required super.mouseColumn,

  /// Whether it is above the first line or below the last one.
  final bool isOutsideLines = false,

  /// How far the text of the line is away, in pixels.
  final double? distanceToText,
}) extends MouseTarget;

/// The room between two lines that belongs to neither.
class const ViewZoneTarget(
  @override final Position position, {
  required super.mouseColumn,
  required final ViewZonePlace zone,

  /// Whether the mouse is in the margin, and not beside it.
  required final bool isInMargin,
}) extends MouseTarget;

/// A widget at a place in the text.
class const ContentWidgetTarget(
  final ContentWidget widget, {
  required super.mouseColumn,
}) extends MouseTarget {
  @override
  Position? get position => null;
}

/// A widget at a place of the editor.
class const OverlayWidgetTarget(
  final OverlayWidget widget, {
  required super.mouseColumn,
}) extends MouseTarget {
  @override
  Position? get position => null;
}

/// The parts of the margin, from the left.
enum MarginPart { glyphMargin, lineNumbers, lineDecorations }

/// The margin, on the left of the text.
class const MarginTarget(
  final MarginPart part, {
  required super.mouseColumn,

  /// The line beside it.
  @override required final Range range,
  required final bool isAfterLines,

  /// How far the mouse is from the left side of the editor.
  required final double offset,

  /// Which of the signs of the line it is, in the glyph margin.
  final GlyphMarginLane? lane,
}) extends MouseTarget {
  @override
  Position get position => range.startPosition;
}

/// A scrollbar. The position is the end of the line beside it.
class const ScrollbarTarget(
  @override final Position position, {
  required super.mouseColumn,
}) extends MouseTarget;

enum EditorSide {
  above,
  below,
  left,
  right;

  bool get isVertical => this == above || this == below;

  /// Whether the start of the text is on this side.
  bool get isBackwards => this == above || this == left;
}

/// A place outside of the text, to which the mouse was dragged.
class const OutsideTarget(
  /// The place at the edge that is nearest.
  @override final Position position, {
  required super.mouseColumn,
  required final EditorSide side,

  /// How far away the text is, in pixels.
  required final double distance,
}) extends MouseTarget;

/// The room between two lines.
class const ViewZonePlace._({
  required final WhitespaceId id,
  required final int afterLineNumber,

  /// The end of the line above it.
  required final Position? positionBefore,

  /// The start of the line below it.
  required final Position? positionAfter,

  /// The nearer one of both.
  required final Position position,
}) {
  ViewZonePlace toModel(ICoordinatesConverter converter) {
    Position convert(Position position) =>
        converter.convertViewPositionToModelPosition(position);
    return ViewZonePlace._(
      id: id,
      afterLineNumber: convert(Position(afterLineNumber, 1)).lineNumber,
      positionBefore: switch (positionBefore) {
        final before? => convert(before),
        null => null,
      },
      positionAfter: switch (positionAfter) {
        final after? => convert(after),
        null => null,
      },
      position: convert(position),
    );
  }

  /// The one of both that is farther from [selectionStart], so that a selection goes
  /// over the room, or null if there is only one.
  Position? awayFrom(Position selectionStart) =>
      switch ((positionBefore, positionAfter)) {
        (final before?, final after?) =>
          before.isBefore(selectionStart) ? before : after,
        _ => null,
      };

  /// The one at a place counted from the start of the first line, if there is
  /// one.
  static ViewZonePlace? at(ViewContext context, double verticalOffset) {
    final ViewContext(:viewLayout, :viewModel) = context;
    final whitespace = viewLayout.getWhitespaceAtVerticalOffset(verticalOffset);
    if (whitespace == null) {
      return null;
    }
    final (:id, :afterLineNumber, verticalOffset: top, :height) = whitespace;
    final before = afterLineNumber > 0
        ? Position(afterLineNumber, viewModel.getLineMaxColumn(afterLineNumber))
        : null;
    final after = afterLineNumber != viewModel.lineCount
        ? Position(afterLineNumber + 1, 1)
        : null;
    final isInUpperHalf = verticalOffset < top + height / 2;
    return ._(
      id: id,
      afterLineNumber: afterLineNumber,
      positionBefore: before,
      positionAfter: after,
      // There is always a line.
      position: (isInUpperHalf ? before ?? after : after ?? before)!,
    );
  }
}

/// A cursor on the screen, in pixels from the start of the text.
typedef PaintedCursor = ({
  Position position,
  double left,
  double top,
  double width,
  double height,
});

/// What [MouseTargetFinder] has to know of what is on the screen.
///
/// Lines that are not in view have no place.
abstract interface class IPaintedText {
  /// From where to where the text of a line reaches.
  ({double left, double right})? getExtentOfLine(int lineNumber);

  /// Where a cursor stands, in whole pixels, or null if nobody can type there, as
  /// behind what is shown of a line that is too long.
  int? getLeftOf(Position position);

  /// The column whose cursor is nearest to a place in a line.
  int? getColumnAt(int lineNumber, double left);

  Iterable<PaintedCursor> get cursors;
}

/// Finds what is under the mouse.
class const MouseTargetFinder(
  final ViewContext _context,
  final IPaintedText _text,
) {
  EditorLayoutInfo get _layoutInfo =>
      _context.configuration.options.get(.layoutInfo);

  /// The column at a place counted from the left side of the editor, as if all
  /// characters were as wide.
  int getMouseColumn(double x) => _mouseColumnAt(_toTextOffset(x));

  double _toTextOffset(double x) =>
      _context.viewLayout.currentScrollLeft + x - _layoutInfo.contentLeft;

  int _mouseColumnAt(double textOffset) {
    final width = _context.configuration.options
        .get(.fontInfo)
        .typicalHalfwidthCharacterWidth;
    return math.max(1, (textOffset / width).round() + 1);
  }

  /// The place at the edge of the text that is nearest to one outside of it, or
  /// null for one inside. [selectionStart] is where the selection began.
  OutsideTarget? findOutside(double x, double y, Position selectionStart) {
    final ViewContext(:viewLayout, :viewModel) = _context;
    final EditorLayoutInfo(
      :width,
      :height,
      :contentLeft,
      :verticalScrollbarWidth,
      minimap: EditorMinimapLayoutInfo(:minimapLeft),
    ) = _layoutInfo;
    OutsideTarget create(EditorSide side, double distance, Position position) =>
        OutsideTarget(
          position,
          mouseColumn: getMouseColumn(x),
          side: side,
          distance: distance,
        );
    final verticalOffset = math.max(0.0, viewLayout.currentScrollTop + y);
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(verticalOffset);
    final start = Position(lineNumber, 1);
    final isAbove = y < 0;
    if (isAbove || y > height) {
      final beside = ViewZonePlace.at(
        _context,
        verticalOffset,
      )?.awayFrom(selectionStart);
      return isAbove
          ? create(.above, -y, beside ?? start)
          : create(.below, y - height, beside ?? _endOf(lineNumber));
    }
    final isRtl = viewModel.getTextDirection(lineNumber) == .rtl;
    if (x <= contentLeft) {
      return create(.left, contentLeft - x, isRtl ? _endOf(lineNumber) : start);
    }
    final right = minimapLeft == 0
        // There is no minimap, or it is on the left side.
        ? width - verticalScrollbarWidth
        : minimapLeft;
    return x < right
        ? null
        : create(.right, x - right, isRtl ? start : _endOf(lineNumber));
  }

  /// What is at a place counted from the corner of the editor.
  ///
  /// The parts that lie above the text say themselves whether they are there:
  /// [isOnScrollbar], [widget] and, for a sign beside the line numbers,
  /// [isOnLineDecoration].
  MouseTarget find(
    double x,
    double y, {
    EditorWidget? widget,
    bool isOnScrollbar = false,
    bool isOnLineDecoration = false,
  }) {
    final ViewContext(:viewLayout, :viewModel) = _context;
    final layoutInfo = _layoutInfo;
    final verticalOffset = math.max(0.0, viewLayout.currentScrollTop + y);
    final textOffset = _toTextOffset(x);
    final mouseColumn = _mouseColumnAt(textOffset);

    switch (widget) {
      case ContentWidget():
        return ContentWidgetTarget(widget, mouseColumn: mouseColumn);
      case OverlayWidget():
        return OverlayWidgetTarget(widget, mouseColumn: mouseColumn);
    }
    if (isOnScrollbar) {
      final position = _endOf(
        viewLayout.getLineNumberAtVerticalOffset(verticalOffset),
      );
      return ScrollbarTarget(position, mouseColumn: mouseColumn);
    }
    final isInMargin =
        layoutInfo.glyphMarginLeft <= x && x < layoutInfo.contentLeft;
    if (ViewZonePlace.at(_context, verticalOffset) case final zone?) {
      return ViewZoneTarget(
        zone.position,
        mouseColumn: mouseColumn,
        zone: zone,
        isInMargin: isInMargin,
      );
    }
    if (isInMargin) {
      return _findInMargin(
        x,
        verticalOffset,
        mouseColumn: mouseColumn,
        isOnLineDecoration: isOnLineDecoration,
      );
    }
    PaintedCursor? endingHere;
    for (final cursor in _text.cursors) {
      if (cursor.left <= textOffset &&
          textOffset <= cursor.left + cursor.width &&
          cursor.top <= verticalOffset &&
          // The next row can belong to a cursor in the line below.
          verticalOffset < cursor.top + cursor.height) {
        if (textOffset < cursor.left + cursor.width) {
          return _createText(cursor.position, null, null, mouseColumn);
        }
        // Another one can begin where this one ends.
        endingHere ??= cursor;
      }
    }
    if (endingHere case PaintedCursor(:final position)) {
      return _createText(position, null, null, mouseColumn);
    }
    if (viewLayout.isInTopPadding(verticalOffset)) {
      return EmptyTarget(
        const Position(1, 1),
        mouseColumn: _columnOf(const Position(1, 1), mouseColumn),
        isOutsideLines: true,
      );
    }
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(verticalOffset);
    if (viewLayout.isAfterLines(verticalOffset) ||
        viewLayout.isInBottomPadding(verticalOffset) ||
        // The row of pixels below the text belongs to the last line, but not if a
        // zone is between them.
        verticalOffset >
            viewLayout.getVerticalOffsetAfterLineNumber(lineNumber)) {
      return EmptyTarget(
        _endOf(viewModel.lineCount),
        mouseColumn: mouseColumn,
        isOutsideLines: true,
      );
    }
    return _findInLine(lineNumber, textOffset, mouseColumn);
  }

  Position _endOf(int lineNumber) =>
      Position(lineNumber, _context.viewModel.getLineMaxColumn(lineNumber));

  /// The visible column of [position] if it is inside of its line, and else
  /// [mouseColumn].
  int _columnOf(Position position, int mouseColumn) {
    final Position(:lineNumber, :column) = position;
    final viewModel = _context.viewModel;
    return column < viewModel.getLineMaxColumn(lineNumber)
        ? visibleColumnFromColumn(
                viewModel.getLineContent(lineNumber),
                column,
                viewModel.model.options.tabSize,
              ) +
              1
        : mouseColumn;
  }

  MouseTarget _findInMargin(
    double x,
    double verticalOffset, {
    required int mouseColumn,
    required bool isOnLineDecoration,
  }) {
    final ViewContext(:viewLayout, :viewModel) = _context;
    final EditorLayoutInfo(
      :glyphMarginLeft,
      :glyphMarginWidth,
      :lineNumbersWidth,
    ) = _layoutInfo;
    final isAfterLines = viewLayout.isAfterLines(verticalOffset);
    final end = _endOf(
      isAfterLines
          ? viewModel.lineCount
          : viewLayout.getLineNumberAtVerticalOffset(verticalOffset),
    );
    final range = isAfterLines
        ? Range.fromPositions(end)
        : Range.fromPositions(Position(end.lineNumber, 1), end);
    MarginTarget create(MarginPart part, [GlyphMarginLane? lane]) =>
        MarginTarget(
          part,
          mouseColumn: _columnOf(range.startPosition, mouseColumn),
          range: range,
          isAfterLines: isAfterLines,
          offset: x,
          lane: lane,
        );

    final offset = x - glyphMarginLeft;
    if (offset <= glyphMarginWidth) {
      final line = viewModel.coordinatesConverter
          .convertViewPositionToModelPosition(range.startPosition)
          .lineNumber;
      final lineHeight = _context.configuration.options.get(.lineHeight);
      return create(
        .glyphMargin,
        viewModel.glyphLanes
            .getLanesAtLine(line)
            .elementAtOrNull(offset ~/ lineHeight),
      );
    }
    if (offset <= glyphMarginWidth + lineNumbersWidth) {
      return create(.lineNumbers);
    }
    if (isAfterLines || isOnLineDecoration) {
      return create(.lineDecorations);
    }
    // As beside the text
    final lineNumber = end.lineNumber;
    final position = viewModel.getTextDirection(lineNumber) == .rtl
        ? end
        : Position(lineNumber, viewModel.getLineMinColumn(lineNumber));
    return EmptyTarget(position, mouseColumn: _columnOf(position, mouseColumn));
  }

  MouseTarget _findInLine(int lineNumber, double textOffset, int mouseColumn) {
    final viewModel = _context.viewModel;
    final end = _endOf(lineNumber);
    final extent = _text.getExtentOfLine(lineNumber);
    if (extent == null) {
      return UnknownTarget(mouseColumn: mouseColumn);
    }
    final (:left, :right) = extent;
    if (end.column == 1 || textOffset < left || right <= textOffset) {
      final isRtl = viewModel.getTextDirection(lineNumber) == .rtl;
      return EmptyTarget(
        // On the right side a line from right to left begins.
        isRtl && right <= textOffset
            ? Position(lineNumber, viewModel.getLineMinColumn(lineNumber))
            : end,
        mouseColumn: mouseColumn,
        distanceToText: math.max(left - textOffset, textOffset - right),
      );
    }

    // Only here, as it is the most work and the mouse is often beside the text.
    final column = _text.getColumnAt(lineNumber, textOffset);
    if (column == null) {
      return UnknownTarget(mouseColumn: mouseColumn);
    }
    final hit = Position(
      lineNumber,
      // The indentation of a wrapped line has no places.
      math.max(column, viewModel.getLineMinColumn(lineNumber)),
    );
    final injectedText = viewModel.getInjectedTextAt(hit);
    final beside = viewModel.normalizePosition(hit, .none);
    // An injected text that wraps can belong to the end of the line above, where
    // the mouse is not.
    final (position, range) = beside.lineNumber == lineNumber
        ? _findNearest(beside, end.column, textOffset)
        : (beside, null);
    return _createText(position, range, injectedText, mouseColumn);
  }

  /// The one of the places around [position] that is nearest to the mouse, and
  /// the character under it.
  (Position, Range?) _findNearest(
    Position position,
    int maxColumn,
    double textOffset,
  ) {
    final Position(:lineNumber, :column) = position;
    final left = _text.getLeftOf(position);
    if (left == null || (textOffset - left).abs() < 1) {
      return (position, null);
    }
    final places = [
      (column: column, left: left),
      for (final other in [column - 1, column + 1])
        if (1 <= other && other <= maxColumn)
          if (_text.getLeftOf(Position(lineNumber, other)) case final left?)
            (column: other, left: left),
    ];
    // Two of them can be at one place, as on both sides of an accent.
    mergeSort(places, compare: (a, b) => a.left.compareTo(b.left));
    for (final (i, next) in places.indexed.skip(1)) {
      final previous = places[i - 1];
      if (previous.left <= textOffset && textOffset <= next.left) {
        final isNearPrevious =
            textOffset - previous.left < next.left - textOffset;
        return (
          Position(lineNumber, isNearPrevious ? previous.column : next.column),
          Range(lineNumber, previous.column, lineNumber, next.column),
        );
      }
    }
    return (position, null);
  }

  TextTarget _createText(
    Position position,
    Range? range,
    InjectedTextOptions? injectedText,
    int mouseColumn,
  ) {
    var place = position;
    if (_context.configuration.options.get(.stickyTabStops)) {
      place = _snapToSoftTab(position);
      range = Range.fromPositions(place)
          .plusRange(range ?? Range.fromPositions(position));
    }
    return TextTarget(
      place,
      mouseColumn: _columnOf(place, mouseColumn),
      range: range,
      injectedText: injectedText,
    );
  }

  /// In the spaces before a line the cursor only stands where a tab would end.
  Position _snapToSoftTab(Position position) {
    final Position(:lineNumber, :column) = position;
    final viewModel = _context.viewModel;
    final offset = atomicTabPosition(
      viewModel.getLineContent(lineNumber),
      column - 1,
      viewModel.model.options.tabSize,
      .nearest,
    );
    return offset == null ? position : Position(lineNumber, offset + 1);
  }
}
