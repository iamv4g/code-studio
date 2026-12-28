import 'package:donaco/donaco.dart' show EditorLayoutInfo, GlyphMarginWidget;
import 'package:donaco/view.dart' show GlyphWidgetInView;
import 'package:flutter/widgets.dart';

import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown of [widget]. Null is nothing.
///
/// It is as wide as a lane of the margin and as high as a line, and may not change the
/// editor.
typedef GlyphMarginWidgetBuilder = Widget? Function(
  BuildContext context,
  GlyphMarginWidget widget,
);

/// Shows the widgets in the glyph margin of a view.
class const GlyphMarginWidgetLayer({
  required super.view,
  required final GlyphMarginWidgetBuilder builder,
  super.key,
}) extends WidgetLayer<GlyphMarginWidget> {
  @override
  List<GlyphMarginWidgetBuilder?> get builders => [builder];

  @override
  WidgetLayerLink<GlyphMarginWidget> linkOf(EditorView view) =>
      view.glyphMarginWidgetLayer;

  @override
  bool contains(GlyphMarginWidget owner) =>
      view.glyphMarginWidgets.contains(owner);

  @override
  bool isFolded(GlyphMarginWidget owner) => view.isHiddenInGlyphMargin(owner);

  @override
  bool keepsWidget(GlyphMarginWidget owner) => false;

  @override
  RenderWidgetLayer<GlyphMarginWidget> createRenderObject(
    LayerElement<GlyphMarginWidget> context,
  ) => _RenderGlyphMarginWidgets(view, context);
}

class _RenderGlyphMarginWidgets(super._view, super._element)
    extends RenderWidgetLayer<GlyphMarginWidget> {
  Map<GlyphMarginWidget, GlyphWidgetInView> _inView = const {};

  @override
  Iterable<GlyphMarginWidget> findInView() => (_inView = {
    for (final it in view.glyphMarginWidgetsInView) it.widget: it,
  }).keys;

  @override
  void placeAll(List<LayerChild<GlyphMarginWidget>> children) {
    for (final child in children) {
      final GlyphWidgetInView(:lineNumber, :laneIndex) = _inView[child.owner]!;
      child.place = view.getPlaceInGlyphMargin(lineNumber, laneIndex);
      child.box.layout(BoxConstraints.tight(child.place.size));
    }
  }

  @override
  Rect getAreaOf(int part) {
    final EditorLayoutInfo(:contentLeft, :height) = view.layoutInfo;
    return Offset.zero & Size(contentLeft.toDouble(), height.toDouble());
  }

  @override
  bool get isBelowScrollbar => true;

  @override
  Rect? findPlaceOf(LayerChild<GlyphMarginWidget> child) {
    if (child.isShown) {
      return child.place;
    }
    final line = view.glyphMarginWidgets.findLineOf(child.owner);
    return line == null ? null : view.getPlaceInGlyphMargin(line, 0);
  }

  @override
  Offset reveal(LayerChild<GlyphMarginWidget> child, Rect part) =>
      view.reveal(part, isInText: false);
}
