import 'package:donaco/donaco.dart' show EditorConfiguration, EditorEnvironment;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'view.dart';

/// Shows a [view], and scrolls it with the mouse and with a trackpad.
///
/// It takes all the room that it gets, and tells it to the [configuration] of
/// the view.
class const EditorViewport({
  required final EditorView view,
  required final EditorConfiguration configuration,
  super.key,
}) extends StatelessWidget {
  static bool get _isAltPressed => HardwareKeyboard.instance.isAltPressed;
  static bool get _isShiftPressed => HardwareKeyboard.instance.isShiftPressed;

  /// How many pixels Flutter tells of a notch of the wheel.
  static double get _pixelsPerNotch => switch (defaultTargetPlatform) {
    .macOS || .iOS => 40,
    .linux => 53,
    .windows || .android || .fuchsia => 100,
  };

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      _TrackpadRecognizer:
          GestureRecognizerFactoryWithHandlers<_TrackpadRecognizer>(
            () => _TrackpadRecognizer(debugOwner: this),
            (recognizer) => recognizer.view = view,
          ),
    },
    child: MouseRegion(
      onEnter: (event) => view.scrollbar.onMouseOver(event.localPosition),
      onHover: (event) => view.scrollbar.onMouseOver(event.localPosition),
      onExit: (_) => view.scrollbar.onMouseLeave(),
      child: Listener(
        behavior: .opaque,
        onPointerSignal: _onPointerSignal,
        onPointerDown: _onPointerDown,
        onPointerMove: (event) =>
            view.scrollbar.onPointerMove(event.localPosition),
        onPointerUp: (_) => view.scrollbar.onPointerUp(),
        onPointerCancel: (_) => view.scrollbar.onPointerUp(),
        child: _EditorLayout(
          view: view,
          configuration: configuration,
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
          child: Stack(
            fit: .expand,
            children: [
              for (final layer in [view.textLayer, view.scrollLayer])
                RepaintBoundary(
                  child: CustomPaint(painter: _LayerPainter(layer)),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  void _onPointerDown(PointerDownEvent event) {
    view.wheel.stop();
    if (event.buttons == kPrimaryButton) {
      view.scrollbar.onPointerDown(event.localPosition);
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    switch (event) {
      case PointerScrollEvent(:final scrollDelta)
          when view.wheel.accepts(
            scrollDelta,
            turnsSideways: _isShiftPressed,
            isFast: _isAltPressed,
          ):
        // What is around the editor does not scroll then.
        GestureBinding.instance.pointerSignalResolver.register(
          event,
          (_) => view.wheel.turnWheel(
            scrollDelta,
            pixelsPerNotch: _pixelsPerNotch,
            turnsSideways: _isShiftPressed,
            isFast: _isAltPressed,
          ),
        );
      case PointerScrollInertiaCancelEvent():
        view.wheel.stop();
    }
  }
}

/// Scrolls with two fingers on a trackpad.
///
/// The first movement decides whether the gesture is one for the editor.
class _TrackpadRecognizer({super.debugOwner})
    extends OneSequenceGestureRecognizer {
  this : super(supportedDevices: const {.trackpad});

  late EditorView view;
  VelocityTracker? _velocity;
  late bool _isAccepted;

  /// macOS turns it to the side itself.
  bool get _turnsSideways =>
      defaultTargetPlatform != .macOS && EditorViewport._isShiftPressed;

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    view.wheel.stop();
    startTrackingPointer(event.pointer, event.transform);
    _isAccepted = false;
    _velocity = defaultTargetPlatform == .macOS
        ? MacOSScrollViewFlingVelocityTracker(event.kind)
        : VelocityTracker.withKind(event.kind);
  }

  @override
  void handleEvent(PointerEvent event) {
    switch (event) {
      case PointerPanZoomUpdateEvent(
        :final localPan,
        :final localPanDelta,
        :final timeStamp,
      ):
        _velocity?.addPosition(timeStamp, localPan);
        if (localPanDelta == Offset.zero) {
          return;
        }
        if (!_isAccepted) {
          final accepts = view.wheel.accepts(
            -localPanDelta,
            turnsSideways: _turnsSideways,
            isFast: EditorViewport._isAltPressed,
          );
          resolve(accepts ? .accepted : .rejected);
          if (!accepts) {
            stopTrackingPointer(event.pointer);
            return;
          }
          _isAccepted = true;
        }
        view.wheel.moveBy(
          // The text follows the fingers.
          -localPanDelta,
          turnsSideways: _turnsSideways,
          isFast: EditorViewport._isAltPressed,
        );
      case PointerPanZoomEndEvent():
        if (_isAccepted) {
          view.wheel.release(
            -(_velocity?.getVelocity().pixelsPerSecond ?? Offset.zero),
            turnsSideways: _turnsSideways,
            isFast: EditorViewport._isAltPressed,
          );
        }
        stopTrackingPointer(event.pointer);
    }
  }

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
  required final EditorConfiguration configuration,
  required final double pixelRatio,
  required super.child,
}) extends SingleChildRenderObjectWidget {
  @override
  _RenderEditorLayout createRenderObject(BuildContext context) =>
      _RenderEditorLayout(view, configuration, pixelRatio);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEditorLayout renderObject,
  ) => renderObject
    ..view = view
    ..configuration = configuration
    ..pixelRatio = pixelRatio;
}

class _RenderEditorLayout(
  var EditorView _view,
  var EditorConfiguration _configuration,
  var double _pixelRatio,
) extends RenderProxyBox {
  set view(EditorView value) {
    if (value != _view) {
      if (attached) {
        _view.onNeedsRender = null;
        value.onNeedsRender = markNeedsLayout;
      }
      _view = value;
      markNeedsLayout();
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
    _view.onNeedsRender = markNeedsLayout;
    markNeedsLayout();
  }

  @override
  void detach() {
    _view.onNeedsRender = null;
    super.detach();
  }

  // Its size does not depend on what it shows, so that a change of the text lays
  // out nothing else.
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    final EditorEnvironment(:accessibilitySupport, :emptySelectionClipboard) =
        _configuration.environment;
    // The view hears of the new size, and is prepared for it at once: with the
    // next picture it would show the old one for a moment.
    _view.onNeedsRender = null;
    _configuration.environment = EditorEnvironment(
      width: size.width,
      height: size.height,
      pixelRatio: _pixelRatio,
      accessibilitySupport: accessibilitySupport,
      emptySelectionClipboard: emptySelectionClipboard,
    );
    _view
      ..render()
      ..onNeedsRender = markNeedsLayout;
    child?.layout(BoxConstraints.tight(size));
  }
}
