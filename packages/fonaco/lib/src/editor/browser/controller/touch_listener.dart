import 'package:donaco/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';

/// Tells the [view] what a finger does on the screen: a tap puts the cursor there,
/// two taps select the word, a drag scrolls, and a long press asks for the menu.
/// A view without an editor for its commands only scrolls.
class const TouchListener({
  required final EditorView view,

  /// Whether it is over the text, on which a tap puts the cursor.
  final bool takesTaps = true,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<TouchListener> createState() => _TouchListenerState();
}

class _TouchListenerState() extends State<TouchListener> {
  /// Programs that help to use the device send gestures of an unknown kind.
  static const Set<PointerDeviceKind> _devices = {.touch, .unknown};

  /// The fingers on the screen. What the first one came down on counts for all.
  final Set<int> _fingers = {};

  /// Whether the first finger came down on a scrollbar, which then follows it.
  late bool _isOnScrollbar;

  /// Whether the text was still moving when the finger came down. Then a tap only
  /// stops it.
  late bool _hasStopped;

  /// How many of the taps at this place did nothing.
  late int _lostTaps;

  /// How far a finger that was held long has dragged the text, up to now. It is null
  /// until it drags, as a finger can also come back to where it rested.
  Offset? _held;

  @override
  Widget build(BuildContext context) {
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    // Without a function for it a gesture is left to the widgets around.
    final canSelect = widget.view.mouse != null;
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerUp: (event) => _fingers.remove(event.pointer),
      onPointerCancel: (event) => _fingers.remove(event.pointer),
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          SerialTapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
                () => SerialTapGestureRecognizer(
                  debugOwner: this,
                  supportedDevices: _devices,
                ),
                (recognizer) => recognizer
                  ..onSerialTapUp = canSelect && widget.takesTaps
                      ? _onTap
                      : null
                  ..gestureSettings = settings,
              ),
          PanGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
                () => PanGestureRecognizer(
                  debugOwner: this,
                  supportedDevices: _devices,
                ),
                (recognizer) => recognizer
                  // The first movement brings the way before it was known to be a
                  // drag, so that the text is under the finger again.
                  ..dragStartBehavior = .down
                  ..onUpdate = _onDrag
                  ..onEnd = _onDragEnd
                  // In both directions it would wait for twice the way after which
                  // a list around the editor takes the finger.
                  ..gestureSettings = DeviceGestureSettings(
                    touchSlop: (settings?.touchSlop ?? kTouchSlop) / 2,
                  ),
              ),
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  debugOwner: this,
                  supportedDevices: _devices,
                ),
                (recognizer) => recognizer
                  ..onLongPressStart = canSelect ? _onLongPress : null
                  ..onLongPressMoveUpdate = canSelect ? _onLongPressMove : null
                  ..onLongPressEnd = canSelect ? _onLongPressEnd : null
                  ..gestureSettings = settings,
              ),
        },
        child: widget.child,
      ),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_devices.contains(event.kind)) {
      return;
    }
    if (_fingers.isEmpty) {
      final EditorView(:scrollbar, :wheel) = widget.view;
      _held = null;
      _isOnScrollbar = scrollbar.contains(event.localPosition);
      _hasStopped = wheel.isGoingOn;
    }
    _fingers.add(event.pointer);
  }

  static MouseInput _read(Offset place) => MouseInput(x: place.dx, y: place.dy);

  void _onTap(SerialTapUpDetails details) {
    if (details.count == 1) {
      _lostTaps = 0;
    }
    if (_isOnScrollbar || _hasStopped) {
      _lostTaps = details.count;
      return;
    }
    final count = details.count - _lostTaps;
    final place = _read(details.localPosition);
    if (widget.view.mouse case final mouse?
        when mouse.onTap(place, count: count)) {
      Focus.maybeOf(context, createDependency: false)?.requestFocus();
    }
  }

  // A second finger does not scroll beside one that rested first.
  void _onDrag(DragUpdateDetails details) {
    if (_held == null) {
      _dragBy(details.delta);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (_held == null) {
      _release(details.velocity);
    }
  }

  void _dragBy(Offset delta) {
    if (!_isOnScrollbar) {
      widget.view.wheel.dragBy(delta);
    }
  }

  void _release(Velocity velocity) {
    if (!_isOnScrollbar) {
      widget.view.wheel.releaseDrag(velocity.pixelsPerSecond);
    }
  }

  void _onLongPress(LongPressStartDetails details) {
    if (!_isOnScrollbar) {
      widget.view.mouse?.onLongPress(_read(details.localPosition));
    }
  }

  // A finger that rests before it drags still scrolls.
  void _onLongPressMove(LongPressMoveUpdateDetails details) {
    final moved = details.localOffsetFromOrigin;
    if (_held != null || moved.distance > kTouchSlop) {
      _dragBy(moved - (_held ?? .zero));
      _held = moved;
    }
  }

  void _onLongPressEnd(LongPressEndDetails details) {
    if (_held != null) {
      _held = null;
      _release(details.velocity);
    }
  }
}
