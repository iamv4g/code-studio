import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/event.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/scrollable.dart';
import '../config/editor_configuration.dart';
import '../config/editor_options.dart';
import '../editor_common.dart';
import '../view_model.dart';
import '../view_model_event_dispatcher.dart';
import 'line_heights.dart';
import 'lines_layout.dart';

const _kSmoothScrollingTime = 125;

/// The size of the view and of its content.
@immutable
class const _ScrollDimensions({
  required final int width,
  required final int contentWidth,
  required final int height,
  required final int contentHeight,
}) {
  int get scrollWidth => math.max(width, contentWidth);
  int get scrollHeight => math.max(height, contentHeight);

  _ScrollDimensions _with({
    int? width,
    int? contentWidth,
    int? height,
    int? contentHeight,
  }) => _ScrollDimensions(
    width: width ?? this.width,
    contentWidth: contentWidth ?? this.contentWidth,
    height: height ?? this.height,
    contentHeight: contentHeight ?? this.contentHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is _ScrollDimensions &&
      width == other.width &&
      contentWidth == other.contentWidth &&
      height == other.height &&
      contentHeight == other.contentHeight;

  @override
  int get hashCode => Object.hash(width, contentWidth, height, contentHeight);
}

/// Where the lines are, and which of them the view shows.
class ViewLayout(
  final IEditorConfiguration _configuration,
  int lineCount,
  List<CustomLineHeightData> customLineHeights, {

  /// Calls a function before the next picture is drawn, unless the result is
  /// disposed before.
  required IDisposable Function(void Function() callback)
  scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start. Null for that of the system.
  int Function()? now,
}) extends Disposable {
  final LinesLayout _lines;
  final Scrollable _scrollable;
  late _ScrollDimensions _dimensions;
  double _maxLineWidth = 0;

  /// How often [changeLineHeights] has changed something. No event of the view tells of
  /// it, only one of the decorations comes after it.
  int get lineHeightChangeCount => _lineHeightChangeCount;
  int _lineHeightChangeCount = 0;
  double _overlayWidgetsMinWidth = 0;

  late final Emitter<ContentSizeChangedEvent> _onDidContentSizeChange =
      registerDisposable(Emitter());

  this
    : _lines = LinesLayout(
        lineCount,
        defaultLineHeight: _configuration.options.get(.fontInfo).lineHeight,
        paddingTop: _configuration.options.get(.padding).top,
        paddingBottom: _configuration.options.get(.padding).bottom,
        customLineHeights: customLineHeights,
      ),
      _scrollable = Scrollable(
        forceIntegerValues: true,
        smoothScrollDuration: _getSmoothScrollDuration(_configuration.options),
        scheduleAtNextAnimationFrame: scheduleAtNextAnimationFrame,
        now: now,
      ) {
    registerDisposable(_scrollable);
    final layoutInfo = _options.get(.layoutInfo);
    // An editor can be narrower than its margin.
    final width = math.max(0, layoutInfo.contentWidth);
    const contentWidth = 0;
    final height = layoutInfo.height;
    _dimensions = _ScrollDimensions(
      width: width,
      contentWidth: contentWidth,
      height: height,
      contentHeight: _computeContentHeight(
        width: width,
        contentWidth: contentWidth,
        height: height,
      ),
    );
    _setScrollDimensions();
  }

  static int _getSmoothScrollDuration(ComputedEditorOptions options) =>
      options.get(.smoothScrolling) ? _kSmoothScrollingTime : 0;

  ComputedEditorOptions get _options => _configuration.options;

  Event<ScrollEvent> get onDidScroll => _scrollable.onScroll;
  Event<ContentSizeChangedEvent> get onDidContentSizeChange =>
      _onDidContentSizeChange.event;

  /// What a scrollbar moves.
  Scrollable get scrollable => _scrollable;

  void _setDimensions(_ScrollDimensions newDimensions) {
    final dimensions = newDimensions._with(
      width: math.max(0, newDimensions.width),
    );
    if (dimensions == _dimensions) {
      return;
    }
    final old = _dimensions;
    _dimensions = dimensions;
    _setScrollDimensions();
    final event = ContentSizeChangedEvent(
      oldContentWidth: old.contentWidth,
      oldContentHeight: old.contentHeight,
      contentWidth: dimensions.contentWidth,
      contentHeight: dimensions.contentHeight,
    );
    if (event.contentWidthChanged || event.contentHeightChanged) {
      _onDidContentSizeChange.fire(event);
    }
  }

  void _setScrollDimensions() => _scrollable.setScrollDimensions(
    width: _dimensions.width.toDouble(),
    scrollWidth: _dimensions.scrollWidth.toDouble(),
    height: _dimensions.height.toDouble(),
    scrollHeight: _dimensions.scrollHeight.toDouble(),
    useRawScrollPositions: true,
  );

  void onConfigurationChanged(ConfigurationChangedEvent event) {
    if (event.hasChanged(.fontInfo)) {
      _lines.defaultLineHeight = _options.get(.fontInfo).lineHeight;
    }
    if (event.hasChanged(.padding)) {
      final EditorPadding(:top, :bottom) = _options.get(.padding);
      _lines.setPadding(top: top, bottom: bottom);
    }
    if (event.hasChanged(.layoutInfo)) {
      final layoutInfo = _options.get(.layoutInfo);
      final width = layoutInfo.contentWidth;
      final height = layoutInfo.height;
      _setDimensions(
        _dimensions._with(
          width: width,
          height: height,
          contentHeight: _computeContentHeight(
            width: width,
            contentWidth: contentWidth,
            height: height,
          ),
        ),
      );
    } else {
      onHeightMaybeChanged();
    }
    if (event.hasChanged(.smoothScrolling)) {
      _scrollable.smoothScrollDuration = _getSmoothScrollDuration(_options);
    }
  }

  void onFlushed(int lineCount, List<CustomLineHeightData> customLineHeights) =>
      _lines.onFlushed(lineCount, customLineHeights);

  void onLinesDeleted(int fromLineNumber, int toLineNumber) =>
      _lines.onLinesDeleted(fromLineNumber, toLineNumber);

  void onLinesInserted(int fromLineNumber, int toLineNumber) =>
      _lines.onLinesInserted(fromLineNumber, toLineNumber);

  /// Has to be called after the lines have changed.
  void onHeightMaybeChanged() => _setDimensions(
    _dimensions._with(
      contentHeight: _computeContentHeight(
        width: _dimensions.width,
        contentWidth: contentWidth,
        height: _dimensions.height,
      ),
    ),
  );

  int _computeContentHeight({
    required int width,
    required int contentWidth,
    required int height,
  }) {
    final linesHeight = _lines.linesTotalHeight;
    if (_options.get(.scrollBeyondLastLine)) {
      return linesHeight +
          math.max(
            0,
            height -
                _options.get(.fontInfo).lineHeight -
                _options.get(.padding).bottom,
          );
    }
    final scrollbar = _options.get(.scrollbar);
    final hasHorizontalScrollbar =
        scrollbar.horizontal != .hidden && width < contentWidth;
    return hasHorizontalScrollbar &&
            !scrollbar.ignoreHorizontalScrollbarInContentHeight
        ? linesHeight + scrollbar.horizontalScrollbarSize
        : linesHeight;
  }

  // ---- Layouting logic

  /// What the view shows now.
  Viewport get currentViewport => _getViewport(_scrollable.state);

  /// What the view shows at the end of scrolling.
  Viewport get futureViewport => _getViewport(_scrollable.futureState);

  Viewport _getViewport(ScrollState state) => (
    top: state.scrollTop.toInt(),
    left: state.scrollLeft.toInt(),
    width: _dimensions.width,
    height: _dimensions.height,
  );

  double _computeContentWidth() {
    final layoutInfo = _options.get(.layoutInfo);
    final characterWidth = _options
        .get(.fontInfo)
        .typicalHalfwidthCharacterWidth;
    if (layoutInfo.isViewportWrapping) {
      final minimap = _options.get(.minimap);
      // This is a case where viewport wrapping is on, but the line extends above
      // the viewport. We need to accommodate the scrollbar width.
      return _maxLineWidth > layoutInfo.contentWidth + characterWidth &&
              minimap.enabled &&
              minimap.side == .right
          ? _maxLineWidth + layoutInfo.verticalScrollbarWidth
          : _maxLineWidth;
    }
    final extraSpace = _options.get(.scrollBeyondLastColumn) * characterWidth;
    final linesWidth =
        _maxLineWidth + extraSpace + layoutInfo.verticalScrollbarWidth;
    return math.max(
      linesWidth,
      math.max(_lines.whitespaceMinWidth.toDouble(), _overlayWidgetsMinWidth),
    );
  }

  /// The width of the longest line that was measured.
  set maxLineWidth(double value) {
    _maxLineWidth = value;
    _updateContentWidth();
  }

  set overlayWidgetsMinWidth(double value) {
    _overlayWidgetsMinWidth = value;
    _updateContentWidth();
  }

  void _updateContentWidth() {
    final width = _computeContentWidth();
    // A view that measures something else must not stop the layout.
    _setDimensions(
      _dimensions._with(
        contentWidth: width.isFinite ? math.max(0, width.toInt()) : 0,
      ),
    );
    // The height might depend on the fact that there is a horizontal scrollbar
    // or not
    onHeightMaybeChanged();
  }

  // ---- view state

  /// Where the view is or scrolls to, to come back to it later.
  ({int scrollTop, int scrollTopWithoutViewZones, int scrollLeft}) saveState() {
    final (:top, :left, width: _, height: _) = futureViewport;
    final firstLine = _lines.getLineNumberAtOrAfterVerticalOffset(top);
    return (
      scrollTop: top,
      scrollTopWithoutViewZones:
          top -
          _lines.getWhitespaceAccumulatedHeightBeforeLineNumber(firstLine),
      scrollLeft: left,
    );
  }

  // ----

  /// Returns whether something was changed.
  bool changeWhitespace(
    void Function(IWhitespaceChangeAccessor accessor) callback,
  ) {
    final minWidth = _lines.whitespaceMinWidth;
    final hasChanged = _lines.changeWhitespace(callback);
    if (_lines.whitespaceMinWidth != minWidth) {
      _updateContentWidth();
    } else if (hasChanged) {
      onHeightMaybeChanged();
    }
    return hasChanged;
  }

  /// Returns whether something was changed.
  bool changeLineHeights(
    void Function(ILineHeightChangeAccessor accessor) callback,
  ) {
    final hasChanged = _lines.changeLineHeights(callback);
    if (hasChanged) {
      _lineHeightChangeCount++;
      onHeightMaybeChanged();
    }
    return hasChanged;
  }

  /// The top of a line. With [includeViewZones] that of the space before it.
  int getVerticalOffsetForLineNumber(
    int lineNumber, {
    bool includeViewZones = false,
  }) => _lines.getVerticalOffsetForLineNumber(
    lineNumber,
    includeViewZones: includeViewZones,
  );

  /// The bottom of a line. With [includeViewZones] that of the space behind it.
  int getVerticalOffsetAfterLineNumber(
    int lineNumber, {
    bool includeViewZones = false,
  }) => _lines.getVerticalOffsetAfterLineNumber(
    lineNumber,
    includeViewZones: includeViewZones,
  );

  int getLineHeightForLineNumber(int lineNumber) =>
      _lines.getLineHeightForLineNumber(lineNumber);

  /// The lines with a height of their own, in order. The same list is returned
  /// until the heights change.
  List<CustomLineHeight> getCustomLineHeights() =>
      _lines.getCustomLineHeights();

  /// The place of a mouse can have a fraction.
  bool isAfterLines(num verticalOffset) => _lines.isAfterLines(verticalOffset);

  bool isInTopPadding(num verticalOffset) =>
      _lines.isInTopPadding(verticalOffset);

  bool isInBottomPadding(num verticalOffset) =>
      _lines.isInBottomPadding(verticalOffset);

  int getLineNumberAtVerticalOffset(num verticalOffset) =>
      _lines.getLineNumberAtOrAfterVerticalOffset(verticalOffset.toInt());

  ViewWhitespaceViewportData? getWhitespaceAtVerticalOffset(
    num verticalOffset,
  ) => _lines.getWhitespaceAtVerticalOffset(verticalOffset.toInt());

  /// The lines that the view shows now.
  PartialViewLinesViewportData getLinesViewportData() =>
      _getLinesFrom(currentViewport.top);

  /// The lines that the view would show at another place.
  PartialViewLinesViewportData getLinesViewportDataAtScrollTop(num scrollTop) =>
      // do some minimal validations on scrollTop
      _getLinesFrom(
        math
            .max(
              0,
              math.min(
                scrollTop,
                _dimensions.scrollHeight - _dimensions.height,
              ),
            )
            .toInt(),
      );

  PartialViewLinesViewportData _getLinesFrom(int top) =>
      _lines.getLinesViewportData(top, top + _dimensions.height);

  /// The space between the lines that the view shows now.
  List<ViewWhitespaceViewportData> getWhitespaceViewportData() {
    final (:top, left: _, width: _, :height) = currentViewport;
    return _lines.getWhitespaceViewportData(top, top + height);
  }

  List<EditorWhitespace> get whitespaces => _lines.whitespaces;

  /// The top of the one at [index] of [whitespaces].
  int getVerticalOffsetForWhitespaceIndex(int index) =>
      _lines.getVerticalOffsetForWhitespaceIndex(index);

  EditorWhitespace? getWhitespaceById(WhitespaceId id) =>
      _lines.getWhitespaceById(id);

  /// Those behind [count] lines from [fromLineNumber] on.
  Iterable<EditorWhitespace> getWhitespacesBehind(
    int fromLineNumber,
    int count,
  ) => _lines.getWhitespacesBehind(fromLineNumber, count);

  // ----

  int get contentWidth => _dimensions.contentWidth;
  int get scrollWidth => _dimensions.scrollWidth;
  int get contentHeight => _dimensions.contentHeight;
  int get scrollHeight => _dimensions.scrollHeight;

  int get currentScrollLeft => currentViewport.left;
  int get currentScrollTop => currentViewport.top;

  /// The state that a position would give.
  ScrollState validateScrollPosition({double? scrollLeft, double? scrollTop}) =>
      _scrollable.validateScrollPosition(
        scrollLeft: scrollLeft,
        scrollTop: scrollTop,
      );

  void setScrollPosition(
    ScrollType type, {
    double? scrollLeft,
    double? scrollTop,
  }) => switch (type) {
    .immediate => _scrollable.setScrollPositionNow(
      scrollLeft: scrollLeft,
      scrollTop: scrollTop,
    ),
    .smooth => _scrollable.setScrollPositionSmooth(
      scrollLeft: scrollLeft,
      scrollTop: scrollTop,
    ),
  };

  bool get hasPendingScrollAnimation => _scrollable.hasPendingScrollAnimation;

  void deltaScrollNow(double deltaScrollLeft, double deltaScrollTop) {
    final ScrollState(:scrollLeft, :scrollTop) = _scrollable.state;
    _scrollable.setScrollPositionNow(
      scrollLeft: scrollLeft + deltaScrollLeft,
      scrollTop: scrollTop + deltaScrollTop,
    );
  }
}
