import 'package:donaco/donaco.dart' show ViewZone;
import 'package:flutter/widgets.dart';

import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown in [zone], or beside it in the margin. Null is nothing.
///
/// It is told its size, and may not change the editor. A `CodeEditorView` in it needs
/// an editor of its own: with that of the zone, the two would take it from each other
/// in each frame.
typedef ZoneWidgetBuilder = Widget? Function(
  BuildContext context,
  ViewZone zone,
);

/// Shows widgets in the zones of a view.
class const ZoneWidgets({
  required super.view,
  required final ZoneWidgetBuilder? builder,
  required final ZoneWidgetBuilder? marginBuilder,
  super.key,
}) extends WidgetLayer<ViewZone> {
  @override
  List<ZoneWidgetBuilder?> get builders => [builder, marginBuilder];

  @override
  WidgetLayerLink<ViewZone> linkOf(EditorView view) => view.zoneLayer;

  @override
  bool contains(ViewZone owner) => view.zones.idOf(owner) != null;

  @override
  bool isFolded(ViewZone owner) => view.isFolded(owner);

  @override
  bool keepsWidget(ViewZone owner) => owner.keepsWidget;

  @override
  Widget wrap(ViewZone owner, Widget child) =>
      owner.sendsClicksToText ? IgnorePointer(child: child) : child;

  @override
  RenderWidgetLayer<ViewZone> createRenderObject(
    LayerElement<ViewZone> context,
  ) => _RenderZones(view, context);
}

class _RenderZones(super._view, super._element)
    extends RenderWidgetLayer<ViewZone> {
  Map<ViewZone, Rect> _places = const {};

  static bool _isInMargin(LayerChild<ViewZone> child) => child.part == 1;

  @override
  Iterable<ViewZone> findInView() => (_places = view.zonesInView).keys;

  @override
  void placeAll(List<LayerChild<ViewZone>> children) {
    for (final child in children) {
      final place = _places[child.owner]!;
      child
        ..place = _isInMargin(child)
            ? Rect.fromLTWH(
                0,
                place.top,
                view.zoneContentArea.left,
                place.height,
              )
            : place
        ..box.layout(BoxConstraints.tight(child.place.size));
    }
  }

  @override
  Rect getAreaOf(int part) {
    final area = view.zoneContentArea;
    return part == 1
        ? Rect.fromLTRB(0, area.top, area.left, area.bottom)
        : area;
  }

  @override
  bool get isBelowScrollbar => true;

  @override
  Rect? findPlaceOf(LayerChild<ViewZone> child) {
    final place = view.placeOfZone(child.owner);
    return _isInMargin(child) ? place?.translate(-place.left, 0) : place;
  }

  @override
  Offset reveal(LayerChild<ViewZone> child, Rect part) => view.reveal(
    part,
    isInText: child.owner.width == .text && !_isInMargin(child),
  );
}
