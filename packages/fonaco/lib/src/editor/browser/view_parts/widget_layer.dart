import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:donaco/donaco.dart' show EditorLayoutInfo, onUnexpectedError;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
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
    if (isThere &&
        (renderObject.keepsAll ||
            widget.keepsWidget(owner) ||
            hasFocus && !isGone)) {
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
    textNodeOf(this)?.requestFocus();
  }

  /// The node of the text in the editor around [context], which is in a layer.
  static FocusNode? textNodeOf(BuildContext context) =>
      // The nearest one is that of the FocusTraversalGroup.
      Focus.maybeOf(
        context,
        createDependency: false,
      )?.ancestors.where((it) => it.canRequestFocus).firstOrNull;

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
          // Otherwise a screen reader takes each text in it for a thing of its own.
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
  /// What shows them.
  WidgetLayer<T> get widget => _element.widget;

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

  /// For calls that pass a [LayerChild]. On `this` itself the VM can run the method of
  /// another layer, see `port/notes/vm.md`.
  RenderWidgetLayer<T> get _self => this;

  WidgetLayerLink<T> linkOf(EditorView view) => _element.widget.linkOf(view);

  /// Those in view, from the back to the front.
  Iterable<T> findInView();

  /// Whether the widgets of all owners keep their state while none is in view.
  bool get keepsAll => false;

  /// Lays [children] out, which are in view, and gives each its place.
  void placeAll(List<LayerChild<T>> children);

  /// What of the editor the widgets of [part] can cover.
  Rect getAreaOf(int part);

  /// As much of it as lies in the editor. The margin can be wider than that, and the text
  /// can be without room.
  Rect _seenAreaOf(int part) {
    final seen = getAreaOf(part).intersect(Offset.zero & size);
    return seen.isEmpty ? .zero : seen;
  }

  /// Whether the scrollbars are above it. They never reach into the margin.
  bool get isBelowScrollbar => false;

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
    _self.placeAll(_shown);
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
      final seen = _seenAreaOf(part);
      clip.layer = children.isEmpty || seen.isEmpty
          ? null
          : context.pushClipRect(needsCompositing, offset, seen, (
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
      isBelowScrollbar && _view.isOnScrollbar(position)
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
          .where((child) => _self.getPlaceNow(child)?.contains(place) ?? false)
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
      child._isShown ? child.place : _self.findPlaceOf(child);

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
      _seenAreaOf(_childOf(child).part);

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
      if ((_placeOf(child), _self.findPlaceOf(child)) case (
        final before?,
        final next?,
      )) {
        final part = MatrixUtils.transformRect(
          descendant.getTransformTo(this),
          rect ?? descendant.paintBounds,
        ).shift(next.topLeft - before.topLeft);
        rect = part.shift(-_self.reveal(child, part));
      }
    }
    super.showOnScreen(rect: rect, duration: duration, curve: curve);
  }
}

/// A layer over the whole window, for what can be larger than the editor. Its places are
/// counted from the corner of the [Overlay].
///
/// It is below the box that shows the view in the tree of widgets, so that Flutter lays
/// it out after the editor in the same frame.
mixin LayerInWindow<T extends Object> on RenderWidgetLayer<T> {
  /// Leads from the editor to the window, since they were placed.
  Matrix4 _fromEditor = .identity();

  int? _frameCallback;

  /// The window of the system that has the layer.
  late FlutterView window;

  /// How much of the layer is covered at its edges, such as by the keyboard of a phone.
  EdgeInsets get covered => _covered;
  EdgeInsets _covered = .zero;

  /// The place of [rect], which is counted from the corner of the editor.
  Rect toWindow(Rect rect) => MatrixUtils.transformRect(_fromEditor, rect);

  /// How much larger the editor is shown than it is.
  double get scale => toWindow(Offset.zero & const .square(1)).width;

  /// Where the editor is.
  Rect get editorPlace {
    final EditorLayoutInfo(:width, :height) = view.layoutInfo;
    return toWindow(Offset.zero & Size(width.toDouble(), height.toDouble()));
  }

  /// Whether the editor is seen. In a tab that is hidden it can still have its place,
  /// and Flutter paints what it has in the window.
  bool _isEditorSeen = false;

  void _findEditor() {
    final wasSeen = _isEditorSeen;
    _isEditorSeen = false;
    final box = view.box;
    if (!view.isShown || box == null || !box.hasSize) {
      return;
    }
    for (
      RenderObject child = box;
      child.parent != null;
      child = child.parent!
    ) {
      if (!child.parent!.paintsChild(child)) {
        return;
      }
    }
    final fromEditor = box.getTransformTo(this);
    final determinant = fromEditor.determinant();
    if (determinant == 0 || !determinant.isFinite) {
      return;
    }
    _fromEditor = fromEditor;
    _covered = _findCovered();
    _isEditorSeen = true;
    if (!wasSeen) {
      // The text can have been scrolled or folded meanwhile.
      linkOf(view).haveSomeGone = true;
    }
  }

  /// The [Overlay] can be a part of the window, and a [MediaQuery] around the editor can
  /// leave out what something else has made room for already.
  EdgeInsets _findCovered() {
    final FlutterView(
      :devicePixelRatio,
      :physicalSize,
      viewPadding: padding,
      viewInsets: insets,
    ) = window;
    final place = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final Size(:width, :height) = physicalSize / devicePixelRatio;
    double cover(double padding, double inset, double beside) =>
        math.max(0, math.max(padding, inset) / devicePixelRatio - beside);
    return .fromLTRB(
      cover(padding.left, insets.left, place.left),
      cover(padding.top, insets.top, place.top),
      cover(padding.right, insets.right, width - place.right),
      cover(padding.bottom, insets.bottom, height - place.bottom),
    );
  }

  /// Like [findInView], while the editor is seen.
  Iterable<T> findInWindow();

  @override
  Iterable<T> findInView() => _isEditorSeen ? findInWindow() : const [];

  // They are only hidden while a tab or another page is in front.
  @override
  bool get keepsAll => !_isEditorSeen;

  @override
  Rect getAreaOf(int part) => Offset.zero & size;

  @override
  bool get isBelowScrollbar => false;

  @override
  T? findAt(Offset place) => _shown.isEmpty
      ? null
      : super.findAt(MatrixUtils.transformPoint(_fromEditor, place));

  @override
  void performLayout() {
    // What is around the editor may be asked for its size only there.
    invokeLayoutCallback<BoxConstraints>((_) => _findEditor());
    super.performLayout();
    // Nothing tells that something around the editor has moved or hidden it. So it looks
    // in each frame, but asks for none.
    _frameCallback ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameCallback = null;
      markNeedsLayout();
    }, scheduleNewFrame: false);
  }

  @override
  void dispose() {
    if (_frameCallback case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    super.dispose();
  }
}

/// Shows [layers] over the whole window, from the back to the front.
class const WindowLayers({
  /// Whether something is in them. Otherwise nothing is in the [Overlay].
  required final ValueListenable<bool> isNeeded,
  required final List<Widget> layers,
  super.key,
}) extends StatefulWidget {
  /// Whether there is something to show them in.
  static bool canShowIn(BuildContext context) =>
      Overlay.maybeOf(context) != null;

  @override
  State<WindowLayers> createState() => _WindowLayersState();
}

class _WindowLayersState() extends State<WindowLayers> {
  /// Null while nothing is shown. An [OverlayPortal] takes over what its controller was
  /// told before, so that each one needs another.
  OverlayPortalController? _controller;

  @override
  void initState() {
    super.initState();
    _showOrHide();
    widget.isNeeded.addListener(_update);
  }

  @override
  void didUpdateWidget(WindowLayers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isNeeded != oldWidget.isNeeded) {
      oldWidget.isNeeded.removeListener(_update);
      widget.isNeeded.addListener(_update);
      _showOrHide();
    }
  }

  @override
  void dispose() {
    widget.isNeeded.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final SchedulerBinding(:schedulerPhase) = .instance;
    if (widget.isNeeded.value && schedulerPhase != .persistentCallbacks) {
      _follow();
    } else {
      // The last widget passes the focus on while its layer is laid out once more.
      SchedulerBinding.instance.addPostFrameCallback((_) => _follow());
    }
  }

  void _follow() {
    if (mounted && widget.isNeeded.value != (_controller != null)) {
      setState(_showOrHide);
    }
  }

  void _showOrHide() => _controller = widget.isNeeded.value
      ? _controller ?? (OverlayPortalController()..show())
      : null;

  @override
  Widget build(BuildContext context) => switch (_controller) {
    null => const SizedBox.shrink(),
    final controller => OverlayPortal(
      key: ObjectKey(controller),
      controller: controller,
      overlayChildBuilder: (_) =>
          Stack(fit: .expand, alignment: .topLeft, children: widget.layers),
    ),
  };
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
