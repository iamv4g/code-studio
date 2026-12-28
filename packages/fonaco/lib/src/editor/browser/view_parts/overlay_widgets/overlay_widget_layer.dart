import 'package:donaco/donaco.dart'
    show EditorLayoutInfo, OverlayWidget, OverlayWidgets;
import 'package:flutter/widgets.dart';

import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown of [widget]. Null is nothing.
///
/// It is as large as it wants, up to the size of the editor, and may not change the
/// editor.
typedef OverlayWidgetBuilder = Widget? Function(
  BuildContext context,
  OverlayWidget widget,
);

/// Shows the overlay widgets of a view above all else in it.
class const OverlayWidgetLayer({
  required super.view,
  required final OverlayWidgetBuilder builder,
  super.key,
}) extends WidgetLayer<OverlayWidget> {
  @override
  List<OverlayWidgetBuilder?> get builders => [builder];

  @override
  WidgetLayerLink<OverlayWidget> linkOf(EditorView view) =>
      view.overlayWidgetLayer;

  @override
  bool contains(OverlayWidget owner) => view.overlayWidgets.contains(owner);

  @override
  bool isFolded(OverlayWidget owner) => owner.place == null;

  @override
  bool keepsWidget(OverlayWidget owner) => false;

  // What is below it gets nothing.
  @override
  Widget wrap(OverlayWidget owner, Widget child) =>
      Listener(behavior: .opaque, child: child);

  @override
  RenderWidgetLayer<OverlayWidget> createRenderObject(
    LayerElement<OverlayWidget> context,
  ) => _RenderOverlayWidgets(view, context);
}

class _RenderOverlayWidgets(super._view, super._element)
    extends RenderWidgetLayer<OverlayWidget> {
  @override
  Iterable<OverlayWidget> findInView() => [
    if (!view.isLeft)
      for (final widget in view.overlayWidgets.all)
        if (widget.place != null) widget,
  ];

  @override
  void placeAll(List<LayerChild<OverlayWidget>> children) {
    final constraints = BoxConstraints.loose(_area.size);
    for (final LayerChild(:box) in children) {
      box.layout(constraints, parentUsesSize: true);
    }
    final places = OverlayWidgets.placeAll([
      for (final LayerChild(:owner, box: RenderBox(:size)) in children)
        (place: owner.place!, width: size.width, height: size.height),
    ], view.layoutInfo);
    for (final (i, (:left, :top)) in places.indexed) {
      children[i].place = Offset(left, top) & children[i].size;
    }
  }

  @override
  Rect getAreaOf(int part) => _area;

  Rect get _area {
    final EditorLayoutInfo(:width, :height) = view.layoutInfo;
    return Offset.zero & Size(width.toDouble(), height.toDouble());
  }

  @override
  bool get isBelowScrollbar => false;

  // None is kept while it is not shown.
  @override
  Rect findPlaceOf(LayerChild<OverlayWidget> child) => child.place;

  @override
  Offset reveal(LayerChild<OverlayWidget> child, Rect part) => .zero;
}
