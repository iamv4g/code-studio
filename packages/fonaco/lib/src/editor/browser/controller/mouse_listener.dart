import 'package:donaco/donaco.dart' show EditorLayoutInfo;
import 'package:donaco/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';

/// Tells the [view] what the mouse does on it, and shows the pointer that belongs
/// to the place. A view without an editor for its commands leaves the mouse to what
/// is around it.
class const MouseListener({
  required final EditorView view,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<MouseListener> createState() => _MouseListenerState();
}

class _MouseListenerState() extends State<MouseListener> {
  MouseCursor _cursor = MouseCursor.defer;

  /// The mouse whose button is held on the text.
  int? _pointer;
  AppLifecycleListener? _lifecycle;

  static final Set<LogicalKeyboardKey> _modifiers = {
    .shift, .shiftLeft, .shiftRight, //
    .control, .controlLeft, .controlRight,
    .alt, .altLeft, .altRight, .altGraph,
    .meta, .metaLeft, .metaRight,
    .fn,
  };

  /// Takes the clicks before a widget around the editor, which could take the focus
  /// away again. The right button is left to who opens a menu.
  static final Map<Type, GestureRecognizerFactory> _gestures = {
    EagerGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          () => EagerGestureRecognizer(
            supportedDevices: const {.mouse},
            allowedButtonsFilter: (buttons) => buttons != kSecondaryMouseButton,
          ),
          (_) {},
        ),
  };

  @override
  void didUpdateWidget(MouseListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.view != oldWidget.view) {
      _stop(oldWidget.view);
    }
  }

  @override
  void deactivate() {
    _stop(widget.view);
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: _cursor,
    onEnter: (event) => _updateCursor(event.localPosition),
    onHover: (event) => _updateCursor(event.localPosition),
    child: Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: widget.view.mouse == null ? const {} : _gestures,
        child: widget.child,
      ),
    ),
  );

  void _updateCursor(Offset place) {
    final cursor = _isOnText(place)
        ? SystemMouseCursors.text
        : MouseCursor.defer;
    if (cursor != _cursor) {
      setState(() => _cursor = cursor);
    }
  }

  /// Whether a click there puts the cursor into the text, also from the margin.
  bool _isOnText(Offset place) {
    final view = widget.view;
    if (view.mouse == null) {
      return false;
    }
    final EditorLayoutInfo(:contentLeft) = view.layoutInfo;
    return place.dx >= contentLeft
        ? !view.scrollbar.contains(place)
        : view.getTargetAt(place) is EmptyTarget;
  }

  MouseInput _read(PointerEvent event) {
    // While a button is held, the event counts from where the editor was when it
    // was pressed.
    final place = (context.findRenderObject()! as RenderBox).globalToLocal(
      event.position,
    );
    final HardwareKeyboard(
      :isAltPressed,
      :isControlPressed,
      :isMetaPressed,
      :isShiftPressed,
    ) = HardwareKeyboard.instance;
    return MouseInput(
      x: place.dx,
      y: place.dy,
      button: switch (event.buttons) {
        kPrimaryMouseButton => .left,
        kMiddleMouseButton => .middle,
        kSecondaryMouseButton => .right,
        // None, or several
        _ => null,
      },
      altKey: isAltPressed,
      ctrlKey: isControlPressed,
      metaKey: isMetaPressed,
      shiftKey: isShiftPressed,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    // Of two mice, the one that holds a button has it alone.
    if (event.kind != .mouse || _pointer != null) {
      return;
    }
    final view = widget.view;
    if (view.mouse case final mouse? when mouse.onMouseDown(_read(event))) {
      Focus.maybeOf(context, createDependency: false)?.requestFocus();
      _pointer = event.pointer;
      HardwareKeyboard.instance.addHandler(_onKey);
      _lifecycle ??= AppLifecycleListener(onInactive: () => _stop(view));
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer == _pointer) {
      final mouse = widget.view.mouse!..onMouseMove(_read(event));
      if (!mouse.isActive) {
        _stop(widget.view);
      }
    }
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer == _pointer) {
      _stop(widget.view);
    }
  }

  /// Any key but those that change what the mouse does ends the selection.
  bool _onKey(KeyEvent event) {
    if (event is! KeyUpEvent && !_modifiers.contains(event.logicalKey)) {
      _stop(widget.view);
    }
    return false;
  }

  void _stop(EditorView view) {
    view.mouse?.stop();
    if (_pointer != null) {
      _pointer = null;
      HardwareKeyboard.instance.removeHandler(_onKey);
      _lifecycle?.dispose();
      _lifecycle = null;
    }
  }
}
