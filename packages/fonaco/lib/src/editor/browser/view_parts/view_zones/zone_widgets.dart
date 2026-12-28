import 'package:donaco/donaco.dart' show ViewZone, onUnexpectedError;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../view.dart';

/// Makes what is shown in [zone], or beside it in the margin. Null is nothing.
///
/// It is told its size, and may not change the editor. A `CodeEditorView` in it needs
/// an editor of its own: with that of the zone, the two would take it from each other
/// in each frame.
typedef ZoneWidgetBuilder = Widget? Function(
  BuildContext context,
  ViewZone zone,
);

/// Shows widgets in the zones of [view] that are in view, and makes only those.
///
/// A zone that comes into view is built while Flutter lays out, as only then it is
/// known where the text is. While the text scrolls the widgets are only moved.
class const ZoneWidgets({
  required final EditorView view,
  required final ZoneWidgetBuilder? builder,
  required final ZoneWidgetBuilder? marginBuilder,
  super.key,
}) extends RenderObjectWidget {
  @override
  RenderObjectElement createElement() => _ZonesElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderZones(view, context as _ZonesElement);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderZones).view = view;
}

/// The widget of a zone, or the one beside it. It is its own slot.
class _Child(final ViewZone zone, {required final bool isInMargin}) {
  late Element element;
  RenderBox? box;

  /// What the builder makes. The same one again builds nothing.
  late Widget content;

  /// Whether [content] is not made yet, or by a builder that has gone. It is made
  /// when it is in view.
  bool needsContent = true;

  /// Whether it is in view. It is not made before.
  bool isShown = true;

  /// Has the focus while something in it has.
  late FocusNode node;
  bool get hasFocus => node.hasFocus;

  /// Where it is, while it is in view.
  Rect place = .zero;
}

class _ZonesElement(ZoneWidgets super.widget) extends RenderObjectElement {
  /// First the one in the zone, then the one beside it.
  final Map<ViewZone, List<_Child>> _children = {};

  Iterable<_Child> get children => _children.values.expand((it) => it);

  /// Those in view. A frame looks at no others, as many can be kept.
  List<_Child> shown = const [];

  /// What had the focus in a zone that has gone in this frame.
  FocusNode? _left;

  @override
  ZoneWidgets get widget => super.widget as ZoneWidgets;

  @override
  _RenderZones get renderObject => super.renderObject as _RenderZones;

  @override
  void update(ZoneWidgets newWidget) {
    super.update(newWidget);
    // Some of the zones can be gone, or be those of another view.
    for (final child in children) {
      child.needsContent = true;
    }
    newWidget.view.haveZonesChanged = true;
    renderObject.markNeedsLayout();
  }

  /// Makes the widgets of the zones in [places] and moves them there. Throws away
  /// those of other zones that are not kept.
  void place(Map<ViewZone, Rect> places) => owner!.buildScope(this, () {
    final EditorView(:zones, :haveZonesChanged) = widget.view;
    widget.view.haveZonesChanged = false;
    for (final zone
        in haveZonesChanged
            ? _children.keys.toList()
            : {for (final child in shown) child.zone}) {
      if (places.containsKey(zone)) {
        continue;
      }
      final children = _children[zone]!;
      final isThere = zones.idOf(zone) != null;
      final hasFocus = children.any((it) => it.hasFocus);
      // Nothing else asks for it, as many can be out of view.
      final isGone = hasFocus && (!isThere || widget.view.isFolded(zone));
      if (isGone) {
        _passFocusOn();
      }
      if (isThere && (zone.keepsWidget || hasFocus && !isGone)) {
        for (final child in children) {
          if (child.isShown) {
            child.isShown = false;
            _update(child);
          }
        }
      } else {
        _children.remove(zone);
        for (final child in children) {
          updateChild(child.element, null, child);
        }
      }
    }
    for (final MapEntry(key: zone, value: place) in places.entries) {
      final children = _children[zone] ??= [];
      for (final isInMargin in const [false, true]) {
        final builder = isInMargin ? widget.marginBuilder : widget.builder;
        var child = children
            .where((it) => it.isInMargin == isInMargin)
            .firstOrNull;
        if (builder == null) {
          if (child != null) {
            if (child.hasFocus) {
              _passFocusOn();
            }
            children.remove(child);
            updateChild(child.element, null, child);
          }
          continue;
        }
        if (child == null) {
          children.add(child = _Child(zone, isInMargin: isInMargin));
          child.element = updateChild(null, _wrap(child), child)!;
        } else if (!child.isShown || child.needsContent) {
          child.isShown = true;
          _update(child);
        }
        child.place = place;
      }
    }
    shown = [for (final zone in places.keys) ..._children[zone]!];
  });

  /// Gives the text the focus of a zone that goes now. Otherwise keys would go to
  /// something that nobody sees, or to what had the focus before, such as a field in
  /// a zone far away.
  void _passFocusOn() {
    final focused = FocusManager.instance.primaryFocus!;
    if (!_isLast(focused)) {
      return;
    }
    _left = focused;
    // The nearest one is that of the FocusTraversalGroup.
    Focus.maybeOf(
      this,
      createDependency: false,
    )?.ancestors.where((it) => it.canRequestFocus).firstOrNull?.requestFocus();
  }

  /// Whether nothing has asked for the focus since [node]. What asks for it gets it
  /// after the frame, but all scopes above have it as their last one at once.
  static bool _isLast(FocusNode node) {
    var last = node;
    for (final scope in node.ancestors.whereType<FocusScopeNode>()) {
      if (scope.focusedChild != last) {
        return false;
      }
      last = scope;
    }
    return true;
  }

  /// Lets a field keep the focus that has moved to another zone, by its key.
  void followFocus() {
    final left = _left;
    _left = null;
    if (left != null &&
        _isLast(left) &&
        (left.context as Element?)?.renderObject?.attached == true) {
      left.requestFocus();
    }
  }

  void _update(_Child child) =>
      child.element = updateChild(child.element, _wrap(child), child)!;

  Widget _wrap(_Child child) {
    final _Child(:zone, :isInMargin, :isShown) = child;
    if (isShown && child.needsContent) {
      child
        ..content = _ZoneContent(
          view: widget.view,
          builder: isInMargin ? widget.marginBuilder : widget.builder,
          child: child,
        )
        ..needsContent = false;
    }
    return RepaintBoundary(
      child: Focus(
        canRequestFocus: false,
        includeSemantics: false,
        onFocusChange: (_) {
          // One out of view is kept because of the focus, or loses it if folded.
          if (!child.isShown && child.box != null) {
            widget.view.haveZonesChanged = true;
            renderObject.markNeedsLayout();
          }
        },
        child: TickerMode(
          enabled: isShown,
          // Otherwise a screen reader takes all zones for one.
          child: Semantics(
            container: true,
            child: zone.sendsClicksToText
                ? IgnorePointer(child: child.content)
                : child.content,
          ),
        ),
      ),
    );
  }

  @override
  void insertRenderObjectChild(RenderBox child, _Child slot) {
    slot.box = child;
    child.parentData = _ZoneParentData(slot);
    renderObject.add(child);
  }

  @override
  void moveRenderObjectChild(RenderBox child, _Child oldSlot, _Child newSlot) =>
      throw StateError('A widget stays in its zone.');

  @override
  void removeRenderObjectChild(RenderBox child, _Child slot) {
    renderObject.remove(child);
    slot.box = null;
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    for (final child in children) {
      visitor(child.element);
    }
  }

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    for (final child in children) {
      if (child.isShown) {
        visitor(child.element);
      }
    }
  }
}

class _ZoneParentData(final _Child child) extends BoxParentData;

/// Calls the builder. One that fails leaves an empty zone.
class const _ZoneContent({
  required final EditorView view,
  required final ZoneWidgetBuilder? builder,
  required final _Child child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final _Child(:zone) = child
      ..node = Focus.of(context, createDependency: false);
    Widget? result;
    // It can have gone in the same frame in which something else makes this build, or
    // another widget shows it now.
    if (view.isLeft || view.zones.idOf(zone) == null) {
      return const SizedBox();
    }
    view.whileBuilding(() {
      try {
        result = builder?.call(context, zone);
      } catch (error, stackTrace) {
        onUnexpectedError(error, stackTrace);
      }
    });
    return result ?? const SizedBox();
  }
}

class _RenderZones(var EditorView _view, final _ZonesElement _element)
    extends RenderBox {
  /// Clip the zones to the text and to the margin.
  final _clips = [LayerHandle<ClipRectLayer>(), LayerHandle<ClipRectLayer>()];
  bool _hasShown = false;

  set view(EditorView value) {
    if (value != _view) {
      _stopListening();
      _view = value..onZonesNeedPlaces = markNeedsLayout;
      markNeedsLayout();
    }
  }

  void _stopListening() {
    // Another widget can show the view already.
    if (_view.onZonesNeedPlaces == markNeedsLayout) {
      _view.onZonesNeedPlaces = null;
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _view.onZonesNeedPlaces = markNeedsLayout;
    for (final child in _element.children) {
      child.box?.attach(owner);
    }
  }

  @override
  void detach() {
    _stopListening();
    super.detach();
    for (final child in _element.children) {
      child.box?.detach();
    }
  }

  @override
  void redepthChildren() => visitChildren(redepthChild);

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    for (final _Child(:box) in _element.children) {
      if (box != null) {
        visitor(box);
      }
    }
  }

  void add(RenderBox child) => adoptChild(child);
  void remove(RenderBox child) => dropChild(child);

  List<_Child> get _shown => _element.shown;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final _Child(:box) in _shown) {
      visitor(box!);
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  // What is painted around it stays as it is when the zones move. Without a zone in
  // view it takes no layer.
  @override
  bool get isRepaintBoundary => _hasShown;

  // What is in a zone can be built only when it is laid out.
  @override
  void performLayout() => _view.whileBuilding(() {
    invokeLayoutCallback<BoxConstraints>(
      (_) => _element.place(_view.zonesInView),
    );
    for (final child in _shown) {
      if (child.isInMargin) {
        child.place = Rect.fromLTWH(
          0,
          child.place.top,
          _view.zoneContentArea.left,
          child.place.height,
        );
      }
      child.box!.layout(BoxConstraints.tight(child.place.size));
    }
    _element.followFocus();
    final hasShown = _shown.isNotEmpty;
    if (_hasShown != hasShown) {
      _hasShown = hasShown;
      markNeedsCompositingBitsUpdate();
    }
  });

  /// What of the editor the zones cover, in the text or in the margin.
  Rect _areaOf({required bool isInMargin}) {
    final area = _view.zoneContentArea;
    return isInMargin
        ? Rect.fromLTRB(0, area.top, area.left, area.bottom)
        : area;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final (i, isInMargin) in const [false, true].indexed) {
      final children = [
        for (final child in _shown)
          if (child.isInMargin == isInMargin) child,
      ];
      _clips[i].layer = children.isEmpty
          ? null
          : context.pushClipRect(
              needsCompositing,
              offset,
              _areaOf(isInMargin: isInMargin),
              (context, offset) {
                for (final _Child(:box, :place) in children) {
                  context.paintChild(box!, offset + place.topLeft);
                }
              },
              oldLayer: _clips[i].layer,
            );
    }
  }

  @override
  void dispose() {
    for (final clip in _clips) {
      clip.layer = null;
    }
    super.dispose();
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      !_view.scrollbar.contains(position) &&
      _shown.any(
        (child) =>
            _areaOf(isInMargin: child.isInMargin).contains(position) &&
            result.addWithPaintOffset(
              offset: child.place.topLeft,
              position: position,
              hitTest: (result, position) =>
                  child.box!.hitTest(result, position: position),
            ),
      );

  static _Child _childOf(RenderObject box) =>
      (box.parentData! as _ZoneParentData).child;

  /// The one that [descendant] is in.
  _Child _childAround(RenderObject descendant) {
    var box = descendant;
    while (box.parent != this) {
      box = box.parent!;
    }
    return _childOf(box);
  }

  /// Where [child] is in the picture, also out of view. One that is folded away is
  /// nowhere.
  Rect? _placeOf(_Child child) =>
      child.isShown ? child.place : _nextPlaceOf(child);

  /// Where [child] is in the next picture.
  Rect? _nextPlaceOf(_Child child) {
    final place = _view.placeOfZone(child.zone);
    return child.isInMargin ? place?.translate(-place.left, 0) : place;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_placeOf(_childOf(child)) case final place?) {
      transform.translateByDouble(place.left, place.top, 0, 1);
    } else {
      transform.setZero();
    }
  }

  @override
  Rect? describeApproximatePaintClip(RenderBox child) =>
      _areaOf(isInMargin: _childOf(child).isInMargin);

  /// Scrolls the editor, such as for a field in a zone in which somebody types.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = .zero,
    Curve curve = Curves.ease,
  }) {
    if (descendant != null && descendant != this) {
      final child = _childAround(descendant);
      final _Child(:zone, :isInMargin) = child;
      if ((_placeOf(child), _nextPlaceOf(child)) case (
        final before?,
        final next?,
      )) {
        final part = MatrixUtils.transformRect(
          descendant.getTransformTo(this),
          rect ?? descendant.paintBounds,
        ).shift(next.topLeft - before.topLeft);
        rect = part.shift(
          -_view.reveal(part, isInText: zone.width == .text && !isInMargin),
        );
      }
    }
    super.showOnScreen(rect: rect, duration: duration, curve: curve);
  }
}

/// Lets the Tab key pass over the zones that are out of view.
class ZoneTraversalPolicy() extends ReadingOrderTraversalPolicy {
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => super.sortDescendants([
    for (final node in descendants)
      // Also the group that has the focus
      if (node == currentNode ||
          currentNode.ancestors.contains(node) ||
          _isShown(node))
        node,
  ], currentNode);

  static bool _isShown(FocusNode node) {
    var box = node.context!.findRenderObject();
    while (box != null) {
      final parent = box.parent;
      if (parent is _RenderZones) {
        return _RenderZones._childOf(box).isShown;
      }
      box = parent;
    }
    return true;
  }
}
