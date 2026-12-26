import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show mustCallSuper, protected;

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

  /// Says yes to all that moves the lines or changes the colors, for which each
  /// overlay is painted again. The view sees by itself when a decoration makes a
  /// line higher.
  @override
  @mustCallSuper
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewFocusChangedEvent(:final isFocused):
        _isFocused = isFocused;
        return true;
      case ViewConfigurationChangedEvent() ||
          ViewFlushedEvent() ||
          ViewLinesDeletedEvent() ||
          ViewLinesInsertedEvent() ||
          ViewScrollChangedEvent() ||
          ViewThemeChangedEvent() ||
          ViewZonesChangedEvent():
        return true;
      default:
        return false;
    }
  }

  @override
  @mustCallSuper
  void prepareRender(RenderingContext context) => _viewport = context.viewport;

  /// Paints what it has for each line. The room of a line is as wide as the text
  /// can be scrolled.
  @override
  void paint(Canvas canvas, Size size) {
    final viewport = _viewport;
    if (viewport == null) {
      return;
    }
    final layout = context.viewLayout;
    final PartialViewLinesViewportData(
      :startLineNumber,
      :relativeVerticalOffset,
      :bigNumbersDelta,
    ) = viewport.lines;
    final top = bigNumbersDelta - layout.currentScrollTop;
    final EditorLayoutInfo(:contentLeft, :contentWidth) = context
        .configuration
        .options
        .get(.layoutInfo);
    final left = (contentLeft - layout.currentScrollLeft).toDouble();
    final width = math.max(layout.scrollWidth, contentWidth).toDouble();
    for (final (i, offset) in relativeVerticalOffset.indexed) {
      final lineNumber = startLineNumber + i;
      paintLine(
        canvas,
        lineNumber,
        snap(
          Rect.fromLTWH(
            left,
            (top + offset).toDouble(),
            width,
            layout.getLineHeightForLineNumber(lineNumber).toDouble(),
          ),
        ),
      );
    }
  }

  /// The nearest box whose edges are whole pixels of the screen, so that nothing
  /// is seen between two that touch each other.
  @protected
  Rect snap(Rect box) {
    final FontInfo(:pixelRatio) = context.configuration.options.get(.fontInfo);
    double snapped(double value) =>
        (value * pixelRatio).roundToDouble() / pixelRatio;
    return Rect.fromLTRB(
      snapped(box.left),
      snapped(box.top),
      snapped(box.right),
      snapped(box.bottom),
    );
  }

  /// Paints what it has for the line at [lineNumber], which takes the room of
  /// [box].
  @protected
  void paintLine(Canvas canvas, int lineNumber, Rect box);
}
