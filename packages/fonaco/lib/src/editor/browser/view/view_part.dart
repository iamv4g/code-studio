import 'dart:math' as math;
import 'dart:ui';

import 'package:donaco/donaco.dart' show FontInfo;
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show protected;

import 'rendering_context.dart';

/// A part of the view, which is prepared when something changes that concerns
/// it, and painted with the other parts of its layer.
abstract class ViewPart(final ViewContext context) extends ViewEventHandler {
  this {
    context.addEventHandler(this);
  }

  @override
  void dispose() {
    context.removeEventHandler(this);
    super.dispose();
  }

  /// Called when it is known where the characters are. All parts are prepared
  /// before one is painted.
  void prepareRender(RenderingContext context) {}

  /// Paints this part into the room of the editor.
  void paint(Canvas canvas, Size size);

  /// How wide a line of [width] is in whole pixels of the screen: not wider, but
  /// at least one.
  @protected
  double snapLine(num width) {
    final FontInfo(:pixelRatio) = context.configuration.options.get(.fontInfo);
    return math.max(1, (width * pixelRatio).floor()) / pixelRatio;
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
}
