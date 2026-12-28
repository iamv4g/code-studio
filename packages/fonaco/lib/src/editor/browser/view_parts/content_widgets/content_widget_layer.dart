import 'package:donaco/donaco.dart' show ContentWidget, ContentWidgetSide;
import 'package:donaco/view.dart' show ContentWidgetInView, WidgetPlace;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../view.dart';
import '../widget_layer.dart';

/// Makes what is shown of [widget]. Null is nothing.
///
/// It is as large as it wants, up to the size of the text in view, and may not change
/// the editor. What it paints by [ContentWidget.side] is right if it reads that while
/// it paints.
typedef ContentWidgetBuilder = Widget? Function(
  BuildContext context,
  ContentWidget widget,
);

/// Shows the content widgets of a view above its text.
class const ContentWidgetLayer({
  required super.view,
  required final ContentWidgetBuilder builder,
  super.key,
}) extends WidgetLayer<ContentWidget> {
  @override
  List<ContentWidgetBuilder?> get builders => [builder];

  @override
  WidgetLayerLink<ContentWidget> linkOf(EditorView view) =>
      view.contentWidgetLayer;

  @override
  bool contains(ContentWidget owner) => view.contentWidgets.contains(owner);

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
      LayerElement.focusText(context);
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

  /// [EditorView.preparedCount] when they were placed.
  int? _placedAt;
  bool get _isOld => _placedAt != view.preparedCount;

  @override
  Iterable<ContentWidget> findInView() => (_inView = {
    for (final it in view.contentWidgetsInView) it.widget: it,
  }).keys;

  WidgetPlace _place(ContentWidgetInView it, Size size) => it.placeIn(
    view.widgetRoom,
    width: size.width,
    height: size.height,
    characterWidth: view.widgetCharacterWidth,
  );

  Rect _rectOf(ContentWidgetInView it, Size size) {
    final WidgetPlace(:left, :top) = _place(it, size);
    return view.contentArea.topLeft + Offset(left, top) & size;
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
    final room = view.widgetRoom;
    final area = view.contentArea;
    final sides = <ContentWidget, ContentWidgetSide>{};
    for (final child in children) {
      final LayerChild(:owner, :box) = child;
      box.layout(
        BoxConstraints(maxWidth: room.maxWidth, maxHeight: room.maxHeight),
        parentUsesSize: true,
      );
      final WidgetPlace(:side, :left, :top) = _place(_inView[owner]!, box.size);
      child.place = area.topLeft + Offset(left, top) & box.size;
      sides[owner] = side;
      if (side != owner.side) {
        box.markNeedsPaint();
      }
    }
    if (!view.isLeft) {
      view.setSidesOfWidgets(sides);
    }
  }

  @override
  void dispose() {
    // Without a builder nothing is shown any more, unless another layer does.
    if (!view.isLeft && view.contentWidgetLayer.onNeedsPlaces == null) {
      view.setSidesOfWidgets(const {});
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
