import 'dart:ui';

import 'package:donaco/view.dart';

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
}
