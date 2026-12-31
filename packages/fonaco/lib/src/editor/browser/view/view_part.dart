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

  /// Whether it looks different than before it was prepared. Otherwise it is not
  /// painted again.
  bool get hasChanged => true;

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
  Rect snap(Rect box) => snapToPixels(
    box,
    context.configuration.options.get(.fontInfo).pixelRatio,
  );
}

/// How many pixels of the screen everything is further down before it goes to a whole
/// one, a text as well as what lies behind it.
///
/// With 1.5 pixels for each point every other line of 19 points begins in the middle
/// of a pixel. Chrome and the engine then take the lower row, but the engine computes
/// with small errors, and these could decide for each line, or for a line and its
/// number, in another way. A browser at 90% says that it has 0.8999999762 pixels, and a
/// line begins just above the middle. This is more than all that, and too little to be
/// seen.
const kPixelNudge = 1 / 256;

/// The box nearest to [box] whose edges are whole pixels of a screen that has
/// [pixelRatio] of them for each of ours.
Rect snapToPixels(Rect box, double pixelRatio) {
  double snapped(double value) =>
      (value * pixelRatio + 0.5 + kPixelNudge).floorToDouble() / pixelRatio;
  return Rect.fromLTRB(
    snapped(box.left),
    snapped(box.top),
    snapped(box.right),
    snapped(box.bottom),
  );
}
