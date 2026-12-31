import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart'
    show mustCallSuper, nonVirtual, protected;

import 'rendering_context.dart';
import 'view_part.dart';

/// A part of the view that has something for each line in view, behind the text
/// or beside it.
///
/// It keeps what it has for a line and paints it where the line is.
abstract class ViewOverlay(super.context) extends ViewPart {
  ViewportData? _viewport;

  /// Whether the text of the editor has the focus.
  @protected
  bool get isFocused => _isFocused;
  bool _isFocused = false;

  /// Whether something came that lets it look different although it has the same
  /// for each line, or its last try to find that has failed.
  bool _hasMoved = true;

  /// Whether something came that can change what it has for a line.
  bool _isStale = true;

  /// Many events could change something in view, as each letter brings some, and
  /// seldom does one.
  @override
  bool get hasChanged => _hasChanged;
  late bool _hasChanged;

  @override
  @nonVirtual
  bool handleEvent(ViewEvent event) {
    if (event case ViewScrollChangedEvent(:final source)
        when !source.scrollTopChanged &&
            !(scrollsSideways && source.scrollWidthChanged) &&
            !(isCutAtSides && source.scrollLeftChanged)) {
      // The lines have the same, at another place.
      return scrollsSideways && source.scrollLeftChanged && (_hasMoved = true);
    }
    final isConcerned = concerns(event);
    _isStale = _isStale || isConcerned;
    return isConcerned;
  }

  @override
  void forceShouldRender() {
    super.forceShouldRender();
    _isStale = true;
  }

  /// Whether [event] can change what it has for a line, or how that looks.
  ///
  /// Says yes to all that moves the lines or changes the colors, for which each
  /// overlay is painted again. The view sees by itself when a decoration makes a
  /// line higher.
  @protected
  @mustCallSuper
  bool concerns(ViewEvent event) {
    switch (event) {
      case ViewFocusChangedEvent(:final isFocused):
        _isFocused = isFocused;
        return _hasMoved = true;
      case ViewConfigurationChangedEvent() ||
          ViewFlushedEvent() ||
          ViewLinesDeletedEvent() ||
          ViewLinesInsertedEvent() ||
          ViewScrollChangedEvent() ||
          ViewThemeChangedEvent() ||
          ViewZonesChangedEvent():
        return _hasMoved = true;
      default:
        return false;
    }
  }

  /// Whether one of the lines is in view. Only for an overlay that has something
  /// for a line, and so has been prepared.
  @protected
  bool isInView(ViewTokensChangedEvent event) {
    final ViewportData(:startLineNumber, :endLineNumber) = _viewport!;
    return event.ranges.any(
      (range) =>
          range.fromLineNumber <= endLineNumber &&
          startLineNumber <= range.toLineNumber,
    );
  }

  @override
  void prepareRender(RenderingContext context) {
    final hasMoved = _hasMoved;
    // Until the end, as it may fail
    _hasMoved = true;
    _viewport = context.viewport;
    _hasChanged = _isStale && prepareLines(context) || hasMoved;
    _hasMoved = _isStale = false;
  }

  /// Finds out what it has for each line in view. Returns whether that is
  /// different from what it had before.
  @protected
  bool prepareLines(RenderingContext context);

  /// Where the room of a line begins, and how wide it is: as wide as the text can
  /// be scrolled.
  @protected
  (double left, double width) get room {
    final layout = context.viewLayout;
    final EditorLayoutInfo(:contentLeft, :contentWidth) = context
        .configuration
        .options
        .get(.layoutInfo);
    return (
      (contentLeft - layout.currentScrollLeft).toDouble(),
      math.max(layout.scrollWidth, contentWidth).toDouble(),
    );
  }

  /// Whether it goes with the text when that is scrolled sideways.
  @protected
  bool get scrollsSideways => true;

  /// Whether it has left something out of a line because it is beside the view.
  @protected
  bool get isCutAtSides => false;

  /// Paints what it has for each line.
  @override
  void paint(Canvas canvas, Size size) {
    final viewport = _viewport;
    if (viewport == null) {
      return;
    }
    final ViewportData(:startLineNumber, :endLineNumber) = viewport;
    final (left, width) = room;
    for (var i = startLineNumber; i <= endLineNumber; i++) {
      final (:top, :height) = exactPlaceOf(i);
      paintLine(canvas, i, snap(Rect.fromLTWH(left, top, width, height)));
    }
  }

  /// Where a line in view begins and how high it is, not in whole pixels of the
  /// screen as the box that [paintLine] gets. A text needs this, or it can stand a
  /// pixel beside that of its line.
  @protected
  ({double top, double height}) exactPlaceOf(int lineNumber) {
    final layout = context.viewLayout;
    final PartialViewLinesViewportData(
      :startLineNumber,
      :relativeVerticalOffset,
      :bigNumbersDelta,
    ) = _viewport!.lines;
    final offset = relativeVerticalOffset[lineNumber - startLineNumber];
    return (
      top: (bigNumbersDelta - layout.currentScrollTop + offset).toDouble(),
      height: layout.getLineHeightForLineNumber(lineNumber).toDouble(),
    );
  }

  /// Paints what it has for the line at [lineNumber], which takes the room of
  /// [box], in whole pixels of the screen.
  @protected
  void paintLine(Canvas canvas, int lineNumber, Rect box);
}

/// An overlay on the margin, left of the text.
abstract class MarginOverlay(super.context) extends ViewOverlay {
  @override
  bool get scrollsSideways => false;

  @override
  (double left, double width) get room => (
    0,
    context.configuration.options.get(.layoutInfo).contentLeft.toDouble(),
  );
}
