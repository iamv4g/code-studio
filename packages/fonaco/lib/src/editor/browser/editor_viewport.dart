import 'dart:math' as math;

import 'package:donaco/donaco.dart' show EditorConfiguration;
import 'package:donaco/view.dart' show WheelKeys;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'controller/edit_context/screen_reader_field.dart';
import 'controller/mouse_listener.dart';
import 'view.dart';
import 'view/placed_paint.dart';
import 'view_parts/content_widgets/content_widget_layer.dart';
import 'view_parts/editor_scrollbar/wheel_scroller.dart';
import 'view_parts/glyph_margin/glyph_margin_widget_layer.dart';
import 'view_parts/overlay_widgets/overlay_widget_layer.dart';
import 'view_parts/view_lines/glyph_atlas.dart';
import 'view_parts/view_zones/zone_widgets.dart';
import 'view_parts/widget_layer.dart';

/// Shows a [view], scrolls and zooms it with the mouse and with a trackpad, and
/// selects with the mouse.
///
/// It takes all the room that it gets, and tells it to the [configuration] of
/// the view. That happens while Flutter lays out, so that the first picture is
/// right: who listens to the configuration must not rebuild a widget at once.
class const EditorViewport({
  required final EditorView view,
  required final EditorConfiguration configuration,

  /// What is shown in a zone, or null for nothing.
  final ZoneWidgetBuilder? zoneBuilder,

  /// What is shown beside a zone, in the margin.
  final ZoneWidgetBuilder? zoneMarginBuilder,

  /// What is shown of a content widget and of an overlay widget.
  final ContentWidgetBuilder? contentWidgetBuilder,
  final OverlayWidgetBuilder? overlayWidgetBuilder,

  /// What is shown of a widget in the glyph margin.
  final GlyphMarginWidgetBuilder? glyphMarginWidgetBuilder,
  super.key,
}) extends StatelessWidget {
  static bool get _isAltPressed => HardwareKeyboard.instance.isAltPressed;
  static bool get _isShiftPressed => HardwareKeyboard.instance.isShiftPressed;

  static WheelKeys _keys({bool isPinch = false}) {
    final HardwareKeyboard(:isControlPressed, :isMetaPressed) =
        HardwareKeyboard.instance;
    return (
      alt: _isAltPressed,
      ctrl: isPinch || isControlPressed,
      meta: isMetaPressed,
      shift: _isShiftPressed,
    );
  }

  /// How many pixels Flutter tells of a notch of the wheel.
  ///
  /// The engine for Windows sends 100 pixels of the screen, if a notch scrolls
  /// three lines in the settings of the system, and does not know the scale of
  /// the screen.
  static double _pixelsPerNotch(double pixelRatio) =>
      switch (defaultTargetPlatform) {
        .macOS || .iOS => 40,
        .linux => 53,
        .windows => 100 / pixelRatio,
        .android || .fuchsia => 100,
      };

  @override
  Widget build(BuildContext context) {
    final hasWindow = WindowLayers.canShowIn(context);
    return RawGestureDetector(
      gestures: _trackpad,
      child: MouseRegion(
        onEnter: (event) => _onMouseOver(event.localPosition),
        onHover: (event) => _onMouseOver(event.localPosition),
        onExit: (_) {
          view.scrollbar.onMouseLeave();
          view.onMouseOver(null);
        },
        child: Listener(
          behavior: .opaque,
          onPointerSignal: (event) =>
              _onPointerSignal(event, MediaQuery.devicePixelRatioOf(context)),
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (event) =>
              view.scrollbar.onPointerUp(pointer: event.pointer),
          onPointerCancel: (event) =>
              view.scrollbar.onPointerUp(pointer: event.pointer),
          child: _EditorLayout(
            view: view,
            // Not in a tab that is hidden or on a page below another one.
            isVisible:
                Visibility.of(context) && TickerMode.valuesOf(context).enabled,
            configuration: configuration,
            pixelRatio: MediaQuery.devicePixelRatioOf(context),
            child: _besideField(
              MouseListener(
                view: view,
                // Without a builder nothing is added.
                widgets: [
                  if (zoneBuilder != null || zoneMarginBuilder != null)
                    _group(
                      ZoneWidgets(
                        view: view,
                        builder: zoneBuilder,
                        marginBuilder: zoneMarginBuilder,
                      ),
                    ),
                  if (glyphMarginWidgetBuilder case final builder?)
                    _group(
                      GlyphMarginWidgetLayer(view: view, builder: builder),
                    ),
                  if (contentWidgetBuilder case final builder?)
                    _group(
                      ContentWidgetLayer(
                        view: view,
                        builder: builder,
                        overflowing: hasWindow ? false : null,
                      ),
                    ),
                ],
                scrollbars: _stack([
                  for (final layer in view.layers)
                    if (_isOverWidgets(layer)) _paint(layer),
                ]),
                overlay: switch (overlayWidgetBuilder) {
                  final builder? => _group(
                    OverlayWidgetLayer(
                      view: view,
                      builder: builder,
                      overflowing: hasWindow ? false : null,
                    ),
                  ),
                  null => null,
                },
                inWindow: [
                  if (contentWidgetBuilder case final builder? when hasWindow)
                    _scrollOver(
                      context,
                      ContentWidgetLayer.inWindow(view: view, builder: builder),
                    ),
                  if (overlayWidgetBuilder case final builder? when hasWindow)
                    _scrollOver(
                      context,
                      OverlayWidgetLayer.inWindow(view: view, builder: builder),
                    ),
                ],
                child: _stack([
                  for (final layer in view.layers)
                    if (!_isOverWidgets(layer)) _paint(layer),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The [editor], and the field that a screen reader finds before the widgets in it.
  ///
  /// All is there without widgets too, so that nothing loses its state when the first
  /// builder comes. A screen reader finds the field alone then.
  Widget _besideField(Widget editor) {
    final hasWidgets =
        zoneBuilder != null ||
        zoneMarginBuilder != null ||
        contentWidgetBuilder != null ||
        overlayWidgetBuilder != null ||
        glyphMarginWidgetBuilder != null;
    return Semantics(
      container: hasWidgets,
      explicitChildNodes: hasWidgets,
      child: _stack([
        ScreenReaderField(content: view.screenReaderContent),
        Semantics(
          container: hasWidgets,
          explicitChildNodes: hasWidgets,
          sortKey: hasWidgets ? const OrdinalSortKey(1) : null,
          child: editor,
        ),
      ]),
    );
  }

  /// Whether [layer] is in front of the widgets that are not overlay widgets.
  bool _isOverWidgets(EditorLayer layer) =>
      layer == view.overviewRulerLayer || layer == view.scrollLayer;

  static Widget _stack(List<Widget> children) =>
      Stack(fit: .expand, alignment: .topLeft, children: children);

  // With a key each layer keeps its widgets when another one comes or goes.
  static Widget _group(Widget layer) => FocusTraversalGroup(
    key: ValueKey(layer.runtimeType),
    policy: LayerTraversalPolicy(),
    child: layer,
  );

  Map<Type, GestureRecognizerFactory> get _trackpad => {
    _TrackpadRecognizer:
        GestureRecognizerFactoryWithHandlers<_TrackpadRecognizer>(
          () => _TrackpadRecognizer(debugOwner: this),
          (recognizer) => recognizer.view = view,
        ),
  };

  /// A [layer] in front of the window, whose widgets leave the wheel and the trackpad to
  /// the text, and show the scrollbars, as those in the editor do.
  Widget _scrollOver(BuildContext context, Widget layer) => RawGestureDetector(
    key: ValueKey(layer.runtimeType),
    gestures: _trackpad,
    child: Listener(
      onPointerSignal: (event) =>
          _onPointerSignal(event, MediaQuery.devicePixelRatioOf(context)),
      onPointerDown: (_) => view.wheel.stop(),
      // The scrollbars are seen as with the mouse in the editor, but are not under it.
      child: MouseRegion(
        hitTestBehavior: .deferToChild,
        onEnter: (_) => view.scrollbar.onMouseOver(.infinite),
        onExit: (_) => view.scrollbar.onMouseLeave(),
        child: _group(layer),
      ),
    ),
  );

  static Widget _paint(EditorLayer layer) =>
      layer is TextLayer && GlyphAtlas.isEnabled
      ? PlacedPaint(layer)
      : RepaintBoundary(child: CustomPaint(painter: _LayerPainter(layer)));

  // An overlay widget lies above the scrollbars, which stay seen beside it.
  void _onMouseOver(Offset place) {
    view.scrollbar.onMouseOver(
      view.isOnOverlayWidget(place) ? .infinite : place,
    );
    view.onMouseOver(place);
  }

  void _onPointerDown(PointerDownEvent event) {
    view.wheel.stop();
    if (event.buttons == kPrimaryButton &&
        !view.isOnOverlayWidget(event.localPosition)) {
      view.scrollbar.onPointerDown(event.localPosition, pointer: event.pointer);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    final PointerMoveEvent(:pointer, :buttons, :localPosition) = event;
    if (buttons == kPrimaryButton) {
      view.scrollbar.onPointerMove(
        localPosition,
        pointer: pointer,
        isMouse: event.kind == .mouse,
      );
    } else {
      // Another button ends it, as in upstream.
      view.scrollbar.onPointerUp(pointer: pointer);
    }
  }

  void _onPointerSignal(PointerSignalEvent event, double pixelRatio) {
    switch (event) {
      case PointerScrollEvent(:final scrollDelta):
        final pixelsPerNotch = _pixelsPerNotch(pixelRatio);
        final notches = scrollDelta / -pixelsPerNotch;
        if (view.zoom.turnWheel(notches.dx, notches.dy, _keys())
            case final zoom?) {
          _keep(event, () {
            view.wheel.stop();
            zoom();
          });
        } else if (view.wheel.accepts(
          scrollDelta,
          turnsSideways: _isShiftPressed,
          isFast: _isAltPressed,
        )) {
          _keep(
            event,
            () => view.wheel.turnWheel(
              scrollDelta,
              pixelsPerNotch: pixelsPerNotch,
              turnsSideways: _isShiftPressed,
              isFast: _isAltPressed,
            ),
          );
        }
      case PointerScrollInertiaCancelEvent():
        view.wheel.stop();
    }
  }

  /// Does [action], and what is around the editor does nothing then.
  static void _keep(PointerScrollEvent event, void Function() action) =>
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) => action(),
      );
}

/// What two fingers on a trackpad do.
enum _TrackpadUse { scroll, zoom, pinch }

/// Scrolls and zooms with two fingers on a trackpad.
///
/// The first movement decides whether the gesture is one for the editor, and what
/// it does until its end.
class _TrackpadRecognizer({super.debugOwner})
    extends OneSequenceGestureRecognizer {
  this : super(supportedDevices: const {.trackpad});

  late EditorView view;

  /// The view on which the gesture began. Another one that comes in its place hears
  /// nothing of it.
  late EditorView _startView;
  VelocityTracker? _velocity;

  /// Null before the first movement that the editor takes.
  _TrackpadUse? _use;

  /// How far the fingers have moved since they began.
  late Offset _way;

  /// macOS turns it to the side itself.
  bool get _turnsSideways =>
      defaultTargetPlatform != .macOS && EditorViewport._isShiftPressed;

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    view.wheel.stop();
    startTrackingPointer(event.pointer, event.transform);
    _use = null;
    _way = .zero;
    _startView = view;
    _velocity = defaultTargetPlatform == .macOS
        ? MacOSScrollViewFlingVelocityTracker(event.kind)
        : VelocityTracker.withKind(event.kind);
  }

  /// The way that counts for the text.
  Offset get _countedWay {
    if (defaultTargetPlatform != .windows) {
      return _way;
    }
    // Chromium counts whole pixels there. A sum can be a little too small.
    double cut(double value) => (value + value.sign * 1e-6).truncateToDouble();
    return Offset(cut(_way.dx), cut(_way.dy));
  }

  _TrackpadUse? _useOf(PointerPanZoomUpdateEvent event, Offset movement) {
    final PointerPanZoomUpdateEvent(:pan, :scale) = event;
    if (pan == Offset.zero && scale == 1) {
      return null;
    }
    final isPinch = defaultTargetPlatform == .windows
        // The engine adds to the pan how far the zoom around the fingers moves the
        // corner of the window.
        ? scale != 1
        // Fingers that go apart also move a little, and the other way round.
        // Chromium counts a pinch in pixels like this.
        : 100 * math.log(scale).abs() > pan.distance;
    if (view.zoom.begin(EditorViewport._keys(isPinch: isPinch))) {
      return isPinch ? .pinch : .zoom;
    }
    // Slow fingers belong to the editor too, although each of their movements may be
    // too small to scroll.
    final isTooLittle =
        view.wheel.isTooLittle(_countedWay) && view.wheel.isTooLittle(movement);
    return !isTooLittle &&
            view.wheel.accepts(
              -movement,
              turnsSideways: _turnsSideways,
              isFast: EditorViewport._isAltPressed,
            )
        ? .scroll
        : null;
  }

  @override
  void handleEvent(PointerEvent event) {
    switch (event) {
      case PointerPanZoomUpdateEvent() when view != _startView:
        break;
      case PointerPanZoomUpdateEvent(
        :final localPan,
        :final localPanDelta,
        :final panDelta,
        :final scale,
        :final timeStamp,
      ):
        _velocity?.addPosition(timeStamp, localPan);
        final before = _countedWay;
        _way += localPanDelta;
        final movement = defaultTargetPlatform == .windows
            ? _countedWay - before
            : localPanDelta;
        if (_use == null) {
          _use = _useOf(event, movement);
          if (_use == null && view.wheel.isTooLittle(movement)) {
            // They have only turned, or pinched for nothing, or hardly moved, and may
            // still scroll.
            return;
          }
          resolve(_use == null ? .rejected : .accepted);
        }
        switch (_use) {
          case null:
            stopTrackingPointer(event.pointer);
          case .scroll:
            if (movement != Offset.zero) {
              view.wheel.moveBy(
                // The text follows the fingers.
                -movement,
                turnsSideways: _turnsSideways,
                isFast: EditorViewport._isAltPressed,
              );
            }
          case .zoom:
            view.zoom.moveBy(panDelta.dy / pixelsPerTrackpadNotch);
          case .pinch:
            view.zoom.pinchTo(scale);
        }
      case PointerPanZoomEndEvent():
        if (_use == .scroll && view == _startView) {
          view.wheel.release(
            -(_velocity?.getVelocity().pixelsPerSecond ?? Offset.zero),
            turnsSideways: _turnsSideways,
            isFast: EditorViewport._isAltPressed,
          );
        }
        stopTrackingPointer(event.pointer);
    }
  }

  /// Another one has taken the gesture before there was anything to decide.
  @override
  void rejectGesture(int pointer) => stopTrackingPointer(pointer);

  @override
  void didStopTrackingLastPointer(int pointer) {
    // Nothing happens if it was accepted.
    resolve(.rejected);
    _velocity = null;
  }

  @override
  String get debugDescription => 'editor trackpad';
}

class _LayerPainter(final EditorLayer _layer) extends CustomPainter {
  this : super(repaint: _layer);

  @override
  void paint(Canvas canvas, Size size) => _layer.paint(canvas, size);

  @override
  bool shouldRepaint(_LayerPainter oldDelegate) => _layer != oldDelegate._layer;
}

/// Tells the view its size, and prepares it before it is painted.
class const _EditorLayout({
  required final EditorView view,
  required final bool isVisible,
  required final EditorConfiguration configuration,
  required final double pixelRatio,
  required super.child,
}) extends SingleChildRenderObjectWidget {
  @override
  _RenderEditorLayout createRenderObject(BuildContext context) =>
      _RenderEditorLayout(view, isVisible, configuration, pixelRatio);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEditorLayout renderObject,
  ) => renderObject
    ..view = view
    ..isVisible = isVisible
    ..configuration = configuration
    ..pixelRatio = pixelRatio;
}

class _RenderEditorLayout(
  var EditorView _view,
  var bool _isVisible,
  var EditorConfiguration _configuration,
  var double _pixelRatio,
) extends RenderProxyBox {
  /// The one that renders its view right now.
  static _RenderEditorLayout? _rendering;

  set view(EditorView value) {
    if (value != _view) {
      if (attached) {
        _hide();
        _show(value);
      }
      _view = value;
      markNeedsLayout();
    }
  }

  set isVisible(bool value) {
    if (value != _isVisible) {
      _isVisible = value;
      if (_isOwner) {
        _view.isShown = value;
      }
    }
  }

  set configuration(EditorConfiguration value) {
    if (value != _configuration) {
      _configuration = value;
      markNeedsLayout();
    }
  }

  set pixelRatio(double value) {
    if (value != _pixelRatio) {
      _pixelRatio = value;
      markNeedsLayout();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _show(_view);
    markNeedsLayout();
  }

  @override
  void detach() {
    _hide();
    super.detach();
  }

  void _renderAgain() {
    // What an editor finds out for its picture, such as the brackets of a text, can
    // change another one of the same text. Flutter does not let the layout of one
    // widget ask for that of another. The view asks again after the frame.
    if (_rendering == null) {
      markNeedsLayout();
    }
  }

  /// Whether this is the one that shows [_view]. When a view goes from one place
  /// to another, the new one can take it before the old one is gone.
  bool get _isOwner => _view.onNeedsRender == _renderAgain;

  void _show(EditorView view) {
    if (view.onNeedsRender != null) {
      // The mouse is where it was before.
      view.isShown = false;
    }
    view
      ..onNeedsRender = _renderAgain
      ..box = this
      ..isShown = _isVisible;
  }

  void _hide() {
    if (_isOwner) {
      _view
        ..onNeedsRender = null
        ..box = null
        ..isShown = false;
    }
  }

  // Its size does not depend on what it shows, so that a change of the text lays
  // out nothing else.
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    if (!_isOwner) {
      // Two that set the size of one editor would lay out each other for ever.
      child?.layout(BoxConstraints.tight(size));
      return;
    }
    // The view hears of the new size, and is prepared for it at once: with the
    // next picture it would show the old one for a moment.
    _view.onNeedsRender = null;
    _rendering = this;
    final bool goesOn;
    try {
      _configuration.environment = _configuration.environment.copyWith(
        width: size.width,
        height: size.height,
        pixelRatio: _pixelRatio,
      );
      // Who hears of the size can show another text.
      goesOn = !_view.isLeft && _view.render();
    } finally {
      _rendering = null;
      if (!_view.isLeft) {
        // Else it would never ask for a picture again.
        _view.onNeedsRender = _renderAgain;
      }
    }
    invokeLayoutCallback<BoxConstraints>((_) => _view.askForPlaces());
    child?.layout(BoxConstraints.tight(size));
    if (goesOn) {
      // It scrolled again and again. The next picture has the rest.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) {
          markNeedsLayout();
        }
      });
    }
  }
}
