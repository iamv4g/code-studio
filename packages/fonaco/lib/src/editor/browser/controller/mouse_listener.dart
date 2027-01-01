import 'dart:async';

import 'package:donaco/donaco.dart' show MouseStyle;
import 'package:donaco/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../view.dart';
import '../view_parts/widget_layer.dart';
import 'press_focus.dart';
import 'touch_listener.dart';

/// Tells the [view] what the mouse, a pen or a finger does on it, and shows the
/// pointer that belongs to the place. A view without an editor for its commands
/// leaves the mouse to what is around it.
class const MouseListener({
  required final EditorView view,

  /// What lies above the [child] and gets the mouse and the finger before the text, from
  /// the back to the front.
  final List<Widget> widgets = const [],

  /// Are painted above the [widgets]. What the mouse does on them is known by its place.
  required final Widget scrollbars,

  /// What lies above all and does not scroll with the text, or null for nothing.
  final Widget? overlay,

  /// What can lie outside of the editor, in front of the whole window, from the back to
  /// the front. It is there while the [view] has a widget for it.
  final List<Widget> inWindow = const [],
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<MouseListener> createState() => _MouseListenerState();
}

class _MouseListenerState() extends State<MouseListener> {
  PointerPlace _place = .elsewhere;

  /// Where the mouse is, or null if it is not over the editor.
  Offset? _mouse;

  /// Whether what is under [_mouse] is looked for after the next frame.
  bool _looksLater = false;

  /// The press of the mouse whose button is held here. Until it is let go, no other
  /// one counts.
  PointerDownEvent? _held;

  /// The buttons that are held. Flutter tells of the first one that is pressed and of
  /// the last one that is let go, and in between only of moves.
  Set<MouseButton> _buttons = const {};

  /// Whether nobody hears of the button that is held: the scrollbar has taken it, or
  /// the view on which it was pressed has gone.
  late bool _isTaken;

  /// Has left the editor, unless it comes to another part of it at once.
  PointerExitEvent? _leaving;

  /// Hears of the window while the mouse selects.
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
            supportedDevices: const {.mouse, .stylus, .invertedStylus},
            allowedButtonsFilter: (buttons) => buttons != kSecondaryMouseButton,
          ),
          (_) {},
        ),
  };

  @override
  void initState() {
    super.initState();
    _listenTo(widget.view);
  }

  void _listenTo(EditorView view) {
    for (final layer in [view.textLayer, view.marginLayer]) {
      layer.addListener(_onViewChanged);
    }
  }

  void _leave(EditorView view) {
    for (final layer in [view.textLayer, view.marginLayer]) {
      layer.removeListener(_onViewChanged);
    }
  }

  /// Something else can be under a mouse that does not move.
  void _onViewChanged() {
    if (_mouse == null || _looksLater) return;
    _looksLater = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _looksLater = false;
      if (mounted && _held == null && _mouse != null) _onMouseAt(_mouse);
    });
  }

  @override
  void dispose() {
    _leave(widget.view);
    super.dispose();
  }

  @override
  void didUpdateWidget(MouseListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.view != oldWidget.view) {
      _leave(oldWidget.view);
      _listenTo(widget.view);
      if (_mouse != null) {
        // A button that is held was pressed on the view before.
        if (_held == null) widget.view.mouse?.onMouseEnter();
        widget.view.onMouseOver(_mouse);
        _onViewChanged();
      }
      _stop(oldWidget.view);
      _isTaken = true;
      if (widget.view.mouse == null) {
        _place = .elsewhere;
      }
    }
  }

  @override
  void deactivate() {
    _stop(widget.view);
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (event) {
      _onMouseAt(event.localPosition);
      _onEnter(event);
    },
    onHover: (event) {
      _onMouseAt(event.localPosition);
      _onHover(event);
    },
    onExit: (event) {
      _onMouseAt(null);
      _onExit(event);
    },
    child: Stack(
      fit: .expand,
      alignment: .topLeft,
      children: [
        _buildText(),
        for (final it in widget.widgets)
          TouchListener(
            // Its widgets stay when another layer comes or goes.
            key: it.key,
            view: widget.view,
            takesTaps: false,
            child: _listenBehind(it),
          ),
        IgnorePointer(child: widget.scrollbars),
        if (widget.overlay case final overlay?) _listenBehind(overlay),
        if (widget.inWindow.isNotEmpty)
          WindowLayers(
            isNeeded: widget.view.hasOverflowingWidgets,
            layers: [
              for (final it in widget.inWindow)
                MouseRegion(
                  key: it.key,
                  hitTestBehavior: .deferToChild,
                  onEnter: _onEnter,
                  onHover: _onHover,
                  onExit: _onExit,
                  child: _listenBehind(it),
                ),
            ],
          ),
      ],
    ),
  );

  void _onEnter(PointerEnterEvent event) {
    _leaving = null;
    if (_counts(event)) {
      widget.view.mouse?.onMouseEnter();
    }
  }

  void _onHover(PointerHoverEvent event) {
    if (_counts(event)) {
      // Another view can have come under the mouse meanwhile.
      widget.view.mouse
        ?..onMouseEnter()
        ..onMouseMove(_read(event));
    }
  }

  /// The mouse goes from the text to a widget in front of the window without leaving the
  /// editor. Flutter tells at once where it has come, after where it has left.
  void _onExit(PointerExitEvent event) {
    if (!_counts(event)) {
      return;
    }
    final EditorView(:mouse) = widget.view;
    final input = _read(event);
    _leaving = event;
    scheduleMicrotask(() {
      if (_leaving == event) {
        _leaving = null;
        mouse?.onMouseLeave(input);
      }
    });
  }

  /// Hears what no widget in [layer] has taken.
  Widget _listenBehind(Widget layer) => widget.view.mouse == null
      ? layer
      : GestureDetector(
          excludeFromSemantics: true,
          supportedDevices: const {.mouse, .stylus, .invertedStylus},
          onTapUp: (details) => _tellClick(details, .left),
          onSecondaryTapUp: (details) => _tellClick(details, .right),
          onTertiaryTapUp: (details) => _tellClick(details, .middle),
          child: layer,
        );

  void _tellClick(TapUpDetails details, MouseButton button) {
    final input = _readAt(details.globalPosition, button);
    widget.view.mouse
      ?..onMouseDown(input)
      ..onMouseUp(input);
  }

  Widget _buildText() => ValueListenableBuilder(
    valueListenable: widget.view.mouseStyle,
    builder: (_, style, child) =>
        MouseRegion(cursor: _cursorOf(style), child: child),
    child: Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: widget.view.mouse == null ? const {} : _gestures,
        child: TouchListener(view: widget.view, child: widget.child),
      ),
    ),
  );

  /// Whether it comes from the mouse whose button is held, if there is one. Another
  /// mouse, and a trackpad that scrolls, move without a button meanwhile.
  bool _counts(PointerEvent event) => switch (_held) {
    final held? => event.device == held.device,
    null => true,
  };

  MouseCursor _cursorOf(MouseStyle style) => switch (_place.styleFor(style)) {
    _ when _place == .onControl => SystemMouseCursors.click,
    .text => SystemMouseCursors.text,
    .arrow => SystemMouseCursors.basic,
    .copy => SystemMouseCursors.copy,
    null => MouseCursor.defer,
  };

  void _onMouseAt(Offset? place) {
    _mouse = place;
    widget.view.onMouseOver(place);
    if (place == null) return;
    final style = widget.view.mouseStyle.value;
    final before = _cursorOf(style);
    _place = widget.view.getPointerPlaceAt(place);
    if (_cursorOf(style) != before) {
      setState(() {});
    }
  }

  static Set<MouseButton> _buttonsOf(PointerEvent event) =>
      switch (event.buttons) {
        // On the screen. The button on a pen makes it the right one of a mouse.
        final buttons when event.kind != .mouse => {
          if (buttons & kPrimaryStylusButton != 0)
            .right
          else if (buttons & kStylusContact != 0)
            .left,
        },
        final buttons => {
          if (buttons & kPrimaryMouseButton != 0) .left,
          if (buttons & kMiddleMouseButton != 0) .middle,
          if (buttons & kSecondaryMouseButton != 0) .right,
        },
      };

  /// With [button], or the only one that is held.
  MouseInput _read(PointerEvent event, [MouseButton? button]) =>
      _readAt(event.position, button ?? _buttonsOf(event).singleOrNull);

  MouseInput _readAt(Offset position, MouseButton? button) {
    // While a button is held, an event counts from where the editor was when it was
    // pressed.
    final place = (context.findRenderObject()! as RenderBox).globalToLocal(
      position,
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
      button: button,
      altKey: isAltPressed,
      ctrlKey: isControlPressed,
      metaKey: isMetaPressed,
      shiftKey: isShiftPressed,
    );
  }

  /// A pen does what the mouse does.
  static bool _isMouse(PointerEvent event) => switch (event.kind) {
    .mouse || .stylus || .invertedStylus => true,
    _ => false,
  };

  void _onPointerDown(PointerDownEvent event) {
    if (!_isMouse(event) || _held != null) {
      return;
    }
    _held = event;
    _buttons = _buttonsOf(event);
    final MouseInput(:x, :y, :button) = _read(event);
    _isTaken = button == .left && widget.view.scrollbar.contains(Offset(x, y));
    if (!_isTaken) {
      _pressAll(event, _buttons);
    }
  }

  void _pressAll(PointerEvent event, Set<MouseButton> buttons) {
    final view = widget.view;
    for (final button in buttons) {
      // With another button the selection does not go on.
      _stop(view);
      if (view.mouse case final mouse?
          when mouse.onMouseDown(_read(event, button))) {
        Focus.maybeOf(
          context,
          createDependency: false,
        )?.requestFocusWithPress();
        HardwareKeyboard.instance.addHandler(_onKey);
        _lifecycle = AppLifecycleListener(onInactive: () => _stop(view));
      }
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    // An editor that is gone still hears of a button that was pressed on it.
    if (event.pointer != _held?.pointer || !mounted || _isTaken) {
      return;
    }
    final before = _buttons;
    final now = _buttons = _buttonsOf(event);
    final pressed = now.difference(before);
    final released = before.difference(now);
    if (pressed.isEmpty && released.isEmpty) {
      if (widget.view.mouse case final mouse?) {
        mouse.onMouseMove(_read(event));
        if (!mouse.isActive) {
          _stop(widget.view);
        }
      }
      return;
    }
    for (final button in released) {
      _release(event, button);
    }
    _pressAll(event, pressed);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _held?.pointer) {
      return;
    }
    // At first, as who hears of the button may fail.
    _held = null;
    if (!mounted) {
      return;
    }
    // Before the listeners, who may dispose of the editor.
    final MouseInput(:x, :y) = _read(event);
    if (_mouse != null) _onMouseAt(Offset(x, y));
    if (!_isTaken) {
      for (final button in _buttons) {
        _release(event, button);
      }
      _leaveWithPen(event);
    }
  }

  void _leaveWithPen(PointerEvent event) {
    if (event.kind == .invertedStylus) {
      // Flutter does not tell where it is above the screen.
      widget.view.mouse?.onMouseLeave(_read(event));
    }
  }

  void _release(PointerEvent event, MouseButton button) {
    widget.view.mouse?.onMouseUp(_read(event, button));
    _stop(widget.view);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _held?.pointer) {
      _held = null;
      _stop(widget.view);
      if (mounted) {
        widget.view.mouse?.onMouseCancel(_read(event));
        _leaveWithPen(event);
      }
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
    if (_lifecycle case final lifecycle?) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      lifecycle.dispose();
      _lifecycle = null;
    }
  }
}
