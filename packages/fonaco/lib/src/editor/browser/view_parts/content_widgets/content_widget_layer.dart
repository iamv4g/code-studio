import 'package:donaco/donaco.dart' show ContentWidget, ContentWidgetSide;
import 'package:donaco/view.dart'
    show ContentWidgetInView, WidgetPlace, WidgetRoom;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../controller/press_focus.dart';
import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown of [widget]. Null is nothing.
///
/// It is as large as it wants, up to the size of the text in view, or of the window if it
/// [ContentWidget.overflowsEditor], and may not change the editor. What it paints by
/// [ContentWidget.side] is right if it reads that while it paints.
typedef ContentWidgetBuilder = Widget? Function(
  BuildContext context,
  ContentWidget widget,
);

/// Shows the content widgets of a view above its text.
class const ContentWidgetLayer({
  required super.view,
  required final ContentWidgetBuilder builder,

  /// Whether those that overflow the editor are shown, or the others. Null is both.
  final bool? overflowing,
  super.key,
}) extends WidgetLayer<ContentWidget> {
  /// Shows those that overflow the editor.
  const factory inWindow({
    required EditorView view,
    required ContentWidgetBuilder builder,
    Key? key,
  }) = _ContentWidgetsInWindow;

  @override
  List<ContentWidgetBuilder?> get builders => [builder];

  @override
  WidgetLayerLink<ContentWidget> linkOf(EditorView view) =>
      view.contentWidgetLayer;

  /// Whether [owner] is for this layer.
  bool shows(ContentWidget owner) =>
      overflowing == null || owner.overflowsEditor == overflowing;

  @override
  bool contains(ContentWidget owner) =>
      shows(owner) && view.contentWidgets.contains(owner);

  @override
  bool isFolded(ContentWidget owner) => view.contentWidgets.isFolded(owner);

  @override
  bool keepsWidget(ContentWidget owner) => owner.keepsWidget;

  @override
  Widget wrap(ContentWidget owner, Widget child) =>
      _Surface(focusesText: owner.focusesText, child: child);

  @override
  RenderWidgetLayer<ContentWidget> createRenderObject(
    LayerElement<ContentWidget> context,
  ) => _RenderContentWidgets(view, context);
}

class const _ContentWidgetsInWindow({
  required super.view,
  required super.builder,
  super.key,
}) extends ContentWidgetLayer {
  this : super(overflowing: true);

  @override
  WidgetLayerLink<ContentWidget> linkOf(EditorView view) =>
      view.contentWidgetsInWindow;

  @override
  RenderWidgetLayer<ContentWidget> createRenderObject(
    LayerElement<ContentWidget> context,
  ) => _RenderContentWidgetsInWindow(view, context)..window = View.of(context);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderContentWidgetsInWindow renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.window = View.of(context);
  }
}

/// Keeps the pointer from the text below a widget.
class const _Surface({
  required final bool focusesText,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState() extends State<_Surface> {
  /// Where each finger came down that has not moved since.
  final Map<int, Offset> _fingers = {};

  void _focusText() {
    if (widget.focusesText) {
      LayerElement.textNodeOf(context)?.requestFocusWithPress();
    }
  }

  // A finger that scrolls opens no keyboard, as over the text.
  @override
  Widget build(BuildContext context) => Listener(
    behavior: .opaque,
    onPointerDown: (event) {
      if (event.kind == .touch) {
        _fingers[event.pointer] = event.position;
      } else {
        _focusText();
      }
    },
    onPointerMove: (event) {
      if (_fingers[event.pointer] case final start?
          when (event.position - start).distance > kTouchSlop) {
        _fingers.remove(event.pointer);
      }
    },
    onPointerUp: (event) {
      if (_fingers.remove(event.pointer) != null) {
        _focusText();
      }
    },
    onPointerCancel: (event) => _fingers.remove(event.pointer),
    child: widget.child,
  );
}

class _RenderContentWidgets(super._view, super._element)
    extends RenderWidgetLayer<ContentWidget> {
  Map<ContentWidget, ContentWidgetInView> _inView = const {};

  /// By which the view knows it, since it has told the sides.
  WidgetLayerLink<ContentWidget>? _link;

  /// [EditorView.preparedCount] when they were placed.
  int? _placedAt;
  bool get _isOld => _placedAt != view.preparedCount;

  ContentWidgetLayer get _layer => widget as ContentWidgetLayer;

  Map<ContentWidget, ContentWidgetInView> _find() => _inView = {
    for (final it in view.findContentWidgets(_layer.shows)) it.widget: it,
  };

  @override
  Iterable<ContentWidget> findInView() => _find().keys;

  WidgetRoom get _room => view.widgetRoom;

  /// What the [_room] is counted from.
  Offset get _corner => view.contentArea.topLeft;

  WidgetPlace _place(ContentWidgetInView it, Size size) => it.placeIn(
    _room,
    width: size.width,
    height: size.height,
    characterWidth: view.widgetCharacterWidth,
  );

  Rect _rectOf(ContentWidgetInView it, Size size) {
    final WidgetPlace(:left, :top) = _place(it, size);
    return _corner + Offset(left, top) & size;
  }

  // A drag scrolls the text and asks what is under the mouse before the next picture.
  @override
  ContentWidget? findAt(Offset place) {
    if (_isOld) {
      findInView();
    }
    return super.findAt(place);
  }

  @override
  Rect? getPlaceNow(LayerChild<ContentWidget> child) =>
      switch (_inView[child.owner]) {
        _ when !_isOld => child.place,
        final it? => _rectOf(it, child.size),
        null => null,
      };

  @override
  void placeAll(List<LayerChild<ContentWidget>> children) {
    _placedAt = view.preparedCount;
    final room = _room;
    final sides = <ContentWidget, ContentWidgetSide>{};
    for (final child in children) {
      final LayerChild(:owner, :box) = child;
      box.layout(
        BoxConstraints(maxWidth: room.maxWidth, maxHeight: room.maxHeight),
        parentUsesSize: true,
      );
      final WidgetPlace(:side, :left, :top) = _place(_inView[owner]!, box.size);
      child.place = _corner + Offset(left, top) & box.size;
      sides[owner] = side;
      if (side != owner.side) {
        box.markNeedsPaint();
      }
    }
    if (!view.isLeft) {
      view.setSidesOfWidgets(_link = linkOf(view), sides);
    }
  }

  @override
  void dispose() {
    // Without a builder nothing is shown any more, unless another layer does.
    if (_link case final link?
        when !view.isLeft && link.onNeedsPlaces == null) {
      view.setSidesOfWidgets(link, const {});
    }
    super.dispose();
  }

  @override
  Rect getAreaOf(int part) => view.contentArea;

  @override
  bool get isBelowScrollbar => true;

  @override
  Rect? findPlaceOf(LayerChild<ContentWidget> child) {
    final LayerChild(:owner, :size, :isShown, :place) = child;
    final it = view.findContentWidget(owner);
    if (it == null) {
      return null;
    }
    // Only its line is known, which may have been scrolled since the last picture.
    final rect = _rectOf(it, size);
    return isShown ? Offset(place.left, rect.top) & size : rect;
  }

  // It is never beside the text to the left or right.
  @override
  Offset reveal(LayerChild<ContentWidget> child, Rect part) =>
      view.reveal(part, isInText: false);
}

class _RenderContentWidgetsInWindow(super._view, super._element)
    extends _RenderContentWidgets
    with LayerInWindow<ContentWidget> {
  @override
  Iterable<ContentWidget> findInWindow() => _find().keys;

  @override
  WidgetRoom get _room {
    final Rect(:left, :right) = editorPlace;
    return .inWindow(
      left: covered.left,
      top: covered.top,
      right: size.width - covered.right,
      bottom: size.height - covered.bottom,
      editorLeft: left,
      editorRight: right,
    );
  }

  @override
  Offset get _corner => .zero;

  @override
  WidgetPlace _place(ContentWidgetInView it, Size size) {
    // Not of the whole area: where the margin and the minimap leave less than no room for
    // the text, it ends before it begins, and what comes back has its edges in order.
    final Rect(:left, :top) = toWindow(view.contentArea.topLeft & .zero);
    return super._place(it.inWindow(left: left, top: top, scale: scale), size);
  }

  // One that is in the picture is seen as a whole.
  @override
  Offset reveal(LayerChild<ContentWidget> child, Rect part) {
    if (child.isShown) {
      return .zero;
    }
    final before = findPlaceOf(child)!;
    final ContentWidgetInView(:top, :lineHeight) = view.findContentWidget(
      child.owner,
    )!;
    view.reveal(.fromLTWH(0, top, 0, lineHeight), isInText: false);
    return before.topLeft - findPlaceOf(child)!.topLeft;
  }
}
