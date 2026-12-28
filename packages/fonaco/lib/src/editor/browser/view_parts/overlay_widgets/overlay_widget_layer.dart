import 'package:donaco/donaco.dart'
    show EditorLayoutInfo, OverlayWidget, OverlayWidgets;
import 'package:flutter/widgets.dart';

import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown of [widget]. Null is nothing.
///
/// It is as large as it wants, up to the size of the editor, or of the window if it
/// [OverlayWidget.overflowsEditor], and may not change the editor.
typedef OverlayWidgetBuilder = Widget? Function(
  BuildContext context,
  OverlayWidget widget,
);

/// Shows the overlay widgets of a view above all else in it.
class const OverlayWidgetLayer({
  required super.view,
  required final OverlayWidgetBuilder builder,

  /// Whether those that overflow the editor are shown, or the others. Null is both.
  final bool? overflowing,
  super.key,
}) extends WidgetLayer<OverlayWidget> {
  /// Shows those that overflow the editor.
  const factory inWindow({
    required EditorView view,
    required OverlayWidgetBuilder builder,
    Key? key,
  }) = _OverlayWidgetsInWindow;

  /// Whether [owner] is for this layer.
  bool shows(OverlayWidget owner) =>
      overflowing == null || owner.overflowsEditor == overflowing;

  @override
  List<OverlayWidgetBuilder?> get builders => [builder];

  @override
  WidgetLayerLink<OverlayWidget> linkOf(EditorView view) =>
      view.overlayWidgetLayer;

  @override
  bool contains(OverlayWidget owner) =>
      shows(owner) && view.overlayWidgets.contains(owner);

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

class const _OverlayWidgetsInWindow({
  required super.view,
  required super.builder,
  super.key,
}) extends OverlayWidgetLayer {
  this : super(overflowing: true);

  @override
  WidgetLayerLink<OverlayWidget> linkOf(EditorView view) =>
      view.overlayWidgetsInWindow;

  @override
  RenderWidgetLayer<OverlayWidget> createRenderObject(
    LayerElement<OverlayWidget> context,
  ) => _RenderOverlayWidgetsInWindow(view, context)..window = View.of(context);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOverlayWidgetsInWindow renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.window = View.of(context);
  }
}

class _RenderOverlayWidgets(super._view, super._element)
    extends RenderWidgetLayer<OverlayWidget> {
  List<OverlayWidget> _find() => [
    if (!view.isLeft)
      for (final widget in view.overlayWidgets.all)
        if (widget.place != null &&
            (this.widget as OverlayWidgetLayer).shows(widget))
          widget,
  ];

  @override
  Iterable<OverlayWidget> findInView() => _find();

  /// Where something is that has its corner at [offset] in the editor.
  Offset _toPlace(Offset offset) => offset;

  /// How much larger the editor is shown than it is, if the widgets are not.
  double get _scale => 1;

  @override
  void placeAll(List<LayerChild<OverlayWidget>> children) {
    for (final LayerChild(:box, :part) in children) {
      box.layout(
        BoxConstraints.loose(getAreaOf(part).size),
        parentUsesSize: true,
      );
    }
    final places = OverlayWidgets.placeAll([
      for (final LayerChild(:owner, box: RenderBox(:size)) in children)
        (
          place: owner.place!,
          width: size.width / _scale,
          height: size.height / _scale,
        ),
    ], view.layoutInfo);
    for (final (i, (:left, :top)) in places.indexed) {
      children[i].place = _toPlace(Offset(left, top)) & children[i].size;
    }
  }

  @override
  Rect getAreaOf(int part) {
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

class _RenderOverlayWidgetsInWindow(super._view, super._element)
    extends _RenderOverlayWidgets
    with LayerInWindow<OverlayWidget> {
  @override
  Iterable<OverlayWidget> findInWindow() => _find();

  @override
  Offset _toPlace(Offset offset) => toWindow(offset & .zero).topLeft;

  @override
  double get _scale => scale;
}
