import 'package:donaco/donaco.dart' show onUnexpectedError;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';

/// What a view and the [WidgetLayer] that shows some of its things know of each other.
class WidgetLayerLink<T extends Object> {
  /// Called when the layer has to look for the places of its widgets.
  void Function()? onNeedsPlaces;

  /// What a widget at this place of the editor belongs to. Null without a layer.
  T? Function(Offset place)? findAt;

  /// Whether a widget that is kept out of view may have to go: what it belongs to has
  /// gone or been folded since the widgets were placed, or it has lost the focus.
  bool haveSomeGone = false;
  bool _hadAny = false;

  /// While nothing is there, the layer does not hear of it, but once after the last
  /// one has gone.
  void askForPlaces({required bool isEmpty}) {
    if (_hadAny || !isEmpty) {
      _hadAny = !isEmpty;
      onNeedsPlaces?.call();
    }
  }
}

/// Makes what is shown of [owner]. Null is nothing.
typedef LayerBuilder<T extends Object> = Widget? Function(
  BuildContext context,
  T owner,
);

/// Shows widgets for things of an editor, such as its zones, and makes only those that
/// are in view.
///
/// One that comes into view is built while Flutter lays out, as only then it is known
/// where the text is. While the text scrolls the widgets are only moved.
abstract class const WidgetLayer<T extends Object>({
  required final EditorView view,
  super.key,
}) extends RenderObjectWidget {
  /// Those of each part that is shown of an owner. A part without one is left out.
  List<LayerBuilder<T>?> get builders;

  WidgetLayerLink<T> linkOf(EditorView view);

  /// Whether [owner] is still in the editor.
  bool contains(T owner);

  /// Whether the place of [owner], which is in the editor, is folded away.
  bool isFolded(T owner);

  /// Whether the widgets of [owner] keep their state while they are out of view.
  bool keepsWidget(T owner);

  /// What lies between the widget of [owner] and the layer.
  Widget wrap(T owner, Widget child) => child;

  @override
  RenderObjectElement createElement() => LayerElement<T>(this);

  @override
  RenderWidgetLayer<T> createRenderObject(covariant LayerElement<T> context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderWidgetLayer<T> renderObject,
  ) => renderObject.view = view;
}

/// The widget of one [part] of [owner]. It is its own slot.
class LayerChild<T extends Object>(final T owner, final int part) {
  late Element _element;
  RenderBox? _box;

  /// What the builder makes. The same one again builds nothing.
  late Widget _content;

  /// Whether [_content] is not made yet, or by a builder that has gone. It is made
  /// when it is in view.
  bool _needsContent = true;

  /// Whether it is in view. It is not made before.
  bool get isShown => _isShown;
  bool _isShown = true;

  /// Has the focus while something in it has.
  late FocusNode _node;
  bool get _hasFocus => _node.hasFocus;

  /// Where it is, while it is in view.
  Rect place = .zero;

  /// While it is in view.
  RenderBox get box => _box!;

  /// Its size when it was laid out the last time.
  Size get size => _box?.size ?? .zero;
}

class LayerElement<T extends Object>(WidgetLayer<T> super.widget)
    extends RenderObjectElement {
  /// Those of each owner, in the order of their parts.
  final Map<T, List<LayerChild<T>>> _children = {};

  Iterable<LayerChild<T>> get _all => _children.values.expand((it) => it);

  /// Those in view. A frame looks at no others, as many can be kept.
  List<LayerChild<T>> _shown = const [];

  /// The one that is kept out of view because it has the focus. Something can hide it
  /// for good there.
  T? _keptForFocus;

  /// Those that this frame puts out of view and keeps.
  final List<LayerChild<T>> _hidden = [];

  /// What had the focus in a widget that has gone in this frame.
  FocusNode? _left;

  @override
  WidgetLayer<T> get widget => super.widget as WidgetLayer<T>;

  @override
  RenderWidgetLayer<T> get renderObject =>
      super.renderObject as RenderWidgetLayer<T>;

  WidgetLayerLink<T> get _link => widget.linkOf(widget.view);

  @override
  void update(WidgetLayer<T> newWidget) {
    super.update(newWidget);
    // Some of the owners can be gone, or be those of another view.
    for (final child in _all) {
      child._needsContent = true;
    }
    _link.haveSomeGone = true;
    renderObject.markNeedsLayout();
  }

  /// Makes the widgets of [owners], which are in view, and throws away those of others
  /// that are not kept.
  void _show(Iterable<T> owners) => owner!.buildScope(this, () {
    final inView = owners.toSet();
    final link = _link;
    final candidates = link.haveSomeGone
        ? _children.keys.toList()
        : {for (final child in _shown) child.owner, ?_keptForFocus};
    _keptForFocus = null;
    link.haveSomeGone = false;
    for (final owner in candidates) {
      if (!inView.contains(owner)) {
        _hideOrRemove(owner);
      }
    }
    final builders = widget.builders;
    for (final owner in inView) {
      final children = _children[owner] ??= [];
      for (final (part, builder) in builders.indexed) {
        var child = children.where((it) => it.part == part).firstOrNull;
        if (builder == null) {
          if (child != null) {
            if (child._hasFocus) {
              _passFocusOn();
            }
            children.remove(child);
            updateChild(child._element, null, child);
          }
        } else if (child == null) {
          children.add(child = LayerChild(owner, part));
          child._element = updateChild(null, _wrap(child), child)!;
        } else if (!child._isShown || child._needsContent) {
          child._isShown = true;
          _update(child);
        }
      }
    }
    _shown = [for (final owner in inView) ..._children[owner]!];
  });

  void _hideOrRemove(T owner) {
    final children = _children[owner]!;
    final isThere = widget.contains(owner);
    final hasFocus = children.any((it) => it._hasFocus);
    // Nothing else asks for it, as many can be out of view.
    final isGone = hasFocus && (!isThere || widget.isFolded(owner));
    if (isGone) {
      _passFocusOn();
    }
    if (isThere && (widget.keepsWidget(owner) || hasFocus && !isGone)) {
      if (hasFocus && !isGone) {
        _keptForFocus = owner;
      }
      for (final child in children) {
        if (child._isShown) {
          child._isShown = false;
          _update(child);
          _hidden.add(child);
        }
      }
    } else {
      _children.remove(owner);
      for (final child in children) {
        updateChild(child._element, null, child);
      }
    }
  }

  /// Gives the text the focus of a widget that goes now. Otherwise keys would go to
  /// something that nobody sees, or to what had the focus before, such as a field far
  /// away.
  void _passFocusOn() {
    final focused = FocusManager.instance.primaryFocus!;
    if (!_isLast(focused)) {
      return;
    }
    _left = focused;
    focusText(this);
  }

  /// Gives the focus to the text of the editor around [context], which is in a layer.
  static void focusText(BuildContext context) =>
      // The nearest one is that of the FocusTraversalGroup.
      Focus.maybeOf(context, createDependency: false)?.ancestors
          .where((it) => it.canRequestFocus)
          .firstOrNull
          ?.requestFocus();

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

  /// Lets a field keep the focus that has moved to another widget, by its key.
  void _followFocus() {
    final left = _left;
    _left = null;
    if (left != null &&
        _isLast(left) &&
        (left.context as Element?)?.renderObject?.attached == true) {
      left.requestFocus();
    }
  }

  void _update(LayerChild<T> child) =>
      child._element = updateChild(child._element, _wrap(child), child)!;

  Widget _wrap(LayerChild<T> child) {
    final LayerChild(:owner, :part, _isShown: isShown) = child;
    if (isShown && child._needsContent) {
      child
        .._content = _LayerContent(
          layer: widget,
          builder: widget.builders[part],
          child: child,
        )
        .._needsContent = false;
    }
    return RepaintBoundary(
      child: Focus(
        canRequestFocus: false,
        includeSemantics: false,
        onFocusChange: (_) {
          // One out of view is kept because of the focus, or loses it if folded.
          if (!child._isShown && child._box != null) {
            _link.haveSomeGone = true;
            renderObject.markNeedsLayout();
          }
        },
        child: TickerMode(
          enabled: isShown,
          // Otherwise a screen reader takes all of them for one.
          child: Semantics(
            container: true,
            child: widget.wrap(owner, child._content),
          ),
        ),
      ),
    );
  }

  @override
  void insertRenderObjectChild(RenderBox child, LayerChild<T> slot) {
    slot._box = child;
    child.parentData = _LayerParentData(slot);
    renderObject._add(child);
  }

  @override
  void moveRenderObjectChild(
    RenderBox child,
    LayerChild<T> oldSlot,
    LayerChild<T> newSlot,
  ) => throw StateError('A widget stays with its owner.');

  @override
  void removeRenderObjectChild(RenderBox child, LayerChild<T> slot) {
    renderObject._remove(child);
    slot._box = null;
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    for (final child in _all) {
      visitor(child._element);
    }
  }

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    for (final child in _all) {
      if (child._isShown) {
        visitor(child._element);
      }
    }
  }
}

class _LayerParentData(final LayerChild<Object> child) extends BoxParentData;

/// Calls the builder. One that fails shows nothing.
class const _LayerContent<T extends Object>({
  required final WidgetLayer<T> layer,
  required final LayerBuilder<T>? builder,
  required final LayerChild<T> child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final LayerChild(:owner) = child
      .._node = Focus.of(context, createDependency: false);
    Widget? result;
    // It can have gone in the same frame in which something else makes this build, or
    // another widget shows it now.
    if (layer.view.isLeft || !layer.contains(owner)) {
      return const SizedBox();
    }
    layer.view.whileBuilding(() {
      try {
        result = builder?.call(context, owner);
      } catch (error, stackTrace) {
        onUnexpectedError(error, stackTrace);
      }
    });
    return result ?? const SizedBox();
  }
}

abstract class RenderWidgetLayer<T extends Object>(
  var EditorView _view,
  final LayerElement<T> _element,
) extends RenderBox {
  /// Clip the widgets of each part.
  final Map<int, LayerHandle<ClipRectLayer>> _clips = {};
  bool _hasShown = false;

  EditorView get view => _view;
  set view(EditorView value) {
    if (value != _view) {
      _stopListening();
      _view = value;
      _startListening();
      markNeedsLayout();
    }
  }

  // ---- What each kind of owners has

  WidgetLayerLink<T> linkOf(EditorView view) => _element.widget.linkOf(view);

  /// Those in view, from the back to the front.
  Iterable<T> findInView();

  /// Lays [children] out, which are in view, and gives each its place.
  void placeAll(List<LayerChild<T>> children);

  /// What of the editor the widgets of [part] can cover.
  Rect getAreaOf(int part);

  /// Whether the scrollbars are above it.
  bool get isBelowScrollbar;

  /// Where [child] is in the next picture, also out of view, or null if it is folded
  /// away.
  Rect? findPlaceOf(LayerChild<T> child);

  /// Where [child], which is in the picture, is if the editor has been scrolled since.
  Rect? getPlaceNow(LayerChild<T> child) => child.place;

  /// Scrolls the editor until [part] of [child] is in view. Returns by how much.
  Offset reveal(LayerChild<T> child, Rect part);

  // ---- The tree

  void _startListening() => linkOf(_view)
    ..onNeedsPlaces = markNeedsLayout
    ..findAt = findAt;

  void _stopListening() {
    final link = linkOf(_view);
    // Another widget can show the view already.
    if (link.onNeedsPlaces == markNeedsLayout) {
      link
        ..onNeedsPlaces = null
        ..findAt = null;
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _startListening();
    for (final child in _element._all) {
      child._box?.attach(owner);
    }
  }

  @override
  void detach() {
    _stopListening();
    super.detach();
    for (final child in _element._all) {
      child._box?.detach();
    }
  }

  @override
  void redepthChildren() => visitChildren(redepthChild);

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    for (final LayerChild(:_box) in _element._all) {
      if (_box != null) {
        visitor(_box);
      }
    }
  }

  void _add(RenderBox child) => adoptChild(child);
  void _remove(RenderBox child) => dropChild(child);

  List<LayerChild<T>> get _shown => _element._shown;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final LayerChild(:box) in _shown) {
      visitor(box);
    }
  }

  // ---- A frame

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  // What is painted around it stays as it is when the widgets move. Without one in
  // view it takes no layer.
  @override
  bool get isRepaintBoundary => _hasShown;

  // What is in a widget can be built only when it is laid out.
  @override
  void performLayout() => _view.whileBuilding(() {
    invokeLayoutCallback<BoxConstraints>((_) => _element._show(findInView()));
    for (final LayerChild(:box) in _element._hidden) {
      // The layer has used its size. From now on it lays itself out alone.
      box.layout(box.constraints);
    }
    _element._hidden.clear();
    placeAll(_shown);
    _element._followFocus();
    final hasShown = _shown.isNotEmpty;
    if (_hasShown != hasShown) {
      _hasShown = hasShown;
      markNeedsCompositingBitsUpdate();
    }
  });

  @override
  void paint(PaintingContext context, Offset offset) {
    for (var part = 0; part < _element.widget.builders.length; part++) {
      final children = [
        for (final child in _shown)
          if (child.part == part) child,
      ];
      final clip = _clips[part] ??= LayerHandle();
      clip.layer = children.isEmpty
          ? null
          : context.pushClipRect(needsCompositing, offset, getAreaOf(part), (
              context,
              offset,
            ) {
              for (final LayerChild(:box, :place) in children) {
                context.paintChild(box, offset + place.topLeft);
              }
            }, oldLayer: clip.layer);
    }
  }

  @override
  void dispose() {
    for (final clip in _clips.values) {
      clip.layer = null;
    }
    super.dispose();
  }

  // ---- The mouse and the keyboard

  /// Those in view that can have the mouse at [position], from the front.
  Iterable<LayerChild<T>> _childrenAt(Offset position) =>
      isBelowScrollbar && _view.scrollbar.contains(position)
      ? const []
      : _shown.reversed.where(
          (child) => getAreaOf(child.part).contains(position),
        );

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _childrenAt(position).any(
        (child) => result.addWithPaintOffset(
          offset: child.place.topLeft,
          position: position,
          hitTest: (result, position) =>
              child.box.hitTest(result, position: position),
        ),
      );

  T? findAt(Offset place) =>
      _childrenAt(place)
          .where((child) => getPlaceNow(child)?.contains(place) ?? false)
          .firstOrNull
          ?.owner;

  /// Is only asked for a child of a layer with these owners.
  LayerChild<T> _childOf(RenderObject box) =>
      (box.parentData! as _LayerParentData).child as LayerChild<T>;

  /// The one that [descendant] is in.
  LayerChild<T> _childAround(RenderObject descendant) {
    var box = descendant;
    while (box.parent != this) {
      box = box.parent!;
    }
    return _childOf(box);
  }

  /// Where [child] is in the picture, also out of view. One that is folded away is
  /// nowhere.
  Rect? _placeOf(LayerChild<T> child) =>
      child._isShown ? child.place : findPlaceOf(child);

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
      getAreaOf(_childOf(child).part);

  /// Scrolls the editor, such as for a field in which somebody types.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = .zero,
    Curve curve = Curves.ease,
  }) {
    if (descendant != null && descendant != this) {
      final child = _childAround(descendant);
      if ((_placeOf(child), findPlaceOf(child)) case (
        final before?,
        final next?,
      )) {
        final part = MatrixUtils.transformRect(
          descendant.getTransformTo(this),
          rect ?? descendant.paintBounds,
        ).shift(next.topLeft - before.topLeft);
        rect = part.shift(-reveal(child, part));
      }
    }
    super.showOnScreen(rect: rect, duration: duration, curve: curve);
  }
}

/// Lets the Tab key pass over the widgets that are out of view.
class LayerTraversalPolicy() extends ReadingOrderTraversalPolicy {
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
      if (box.parentData case _LayerParentData(:final child)) {
        return child.isShown;
      }
      box = box.parent;
    }
    return true;
  }
}
