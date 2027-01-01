import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/lifecycle.dart';
import '../../../base/common/platform.dart';
import '../../common/core/position.dart';
import '../../common/core/selection.dart';
import '../../common/view_event_handler.dart';
import '../../common/view_events.dart';
import '../../common/view_model/view_context.dart';
import '../view/view_controller.dart';
import '../view/view_user_input_events.dart';
import '../view_parts/view_zones/view_zones.dart';
import 'mouse_target.dart';

/// Two clicks that are further apart are two single ones, in milliseconds.
const _kMaxTimeBetweenClicks = 400;

/// The same for how far they are apart, in pixels to each side.
const _kMaxDistanceBetweenClicks = 4;

/// Where the mouse is, counted from the corner of the editor, with the buttons and
/// keys that are held.
class const MouseInput({
  required final double x,
  required final double y,
  final MouseButton? button,
  final bool altKey = false,
  final bool ctrlKey = false,
  final bool metaKey = false,
  final bool shiftKey = false,
});

enum MouseButton { left, middle, right }

/// Selects with the mouse, from the press of a button until it is let go.
class MouseHandler(
  final ViewContext _context,
  final ViewController _controller, {
  required final MouseTargetFinder _targets,
  required final ViewZones _zones,

  /// What is at a place of the editor as it is now. Prepares the text for it if it
  /// has changed.
  required final MouseTarget Function(double x, double y) _getTargetAt,
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,

  /// Who uses the editor can hear of the mouse before there is a view, and after it. Without
  /// them the handler has events of its own.
  final EditorMouseEvents? _eventsOfEditor,
}) extends ViewEventHandler {
  final _ClickCounter _clicks = _ClickCounter();
  _Drag? _drag;
  late double _height = _layoutHeight;

  this {
    _context.addEventHandler(this);
  }

  @override
  void dispose() {
    stop();
    if (_eventsOfEditor == null) events.dispose();
    _context.removeEventHandler(this);
    super.dispose();
  }

  /// Whether a button is held that was pressed on the text.
  bool get isActive => _drag != null;

  double get _layoutHeight =>
      _context.configuration.options.get(.layoutInfo).height.toDouble();

  Position get _selectionStart =>
      _context.viewModel.cursorStates.first.viewState.selection.selectionStart;

  @override
  void handleEvents(List<ViewEvent> events) {
    if (_layoutHeight case final height when height != _height) {
      _height = height;
      stop();
    }
    _drag?.scrolling?.wake();
  }

  /// What the mouse does, for who uses the editor.
  late final EditorMouseEvents events = _eventsOfEditor ?? EditorMouseEvents();

  /// Whether the mouse is over the editor, and nothing else covers it there.
  bool _isOver = false;

  /// Whether the mouse has gone away and nobody was told yet.
  bool _hasLeft = false;

  MouseTarget _toModel(MouseTarget target) =>
      target.toModel(_context.viewModel.coordinatesConverter);

  MouseTarget _findForUser(MouseInput input) =>
      _toModel(_getTargetAt(input.x, input.y));

  /// On macOS that is also the left button with Control.
  static bool _opensMenu(MouseInput input) =>
      input.button == .right ||
      operatingSystem == .macintosh && input.button == .left && input.ctrlKey;

  /// Windows opens a menu when the button is let go, the others when it is pressed.
  static bool get _opensMenuOnRelease => operatingSystem == .windows;

  /// A button is pressed. Returns whether it is one for the text, which then gets
  /// the focus.
  bool onMouseDown(MouseInput input) {
    onMouseEnter();
    final target = _getTargetAt(input.x, input.y);
    final isForText = switch (target) {
      ContentWidgetTarget(:final widget) => widget.focusesText,
      _ => !_opensMenu(input) && _startAt(input, target),
    };
    events.tellDown(input, () => _toModel(target));
    if (!_opensMenuOnRelease && _opensMenu(input)) {
      events.tellContextMenu(input, () => _toModel(target));
    }
    return isForText;
  }

  /// The button is let go that was pressed on the editor. [input] has that button.
  void onMouseUp(MouseInput input) {
    final wasActive = isActive;
    stop();
    if (wasActive || _isOver) {
      events.tellUp(input, () => _findForUser(input));
    }
    if (_isOver && _opensMenuOnRelease && _opensMenu(input)) {
      events.tellContextMenu(input, () => _findForUser(input));
    }
    _tellIfLeft(input);
  }

  /// The system takes the mouse away while a button is held. No more is heard of it.
  void onMouseCancel(MouseInput input) {
    stop();
    _tellIfLeft(input);
  }

  void onMouseEnter() {
    _isOver = true;
    _hasLeft = false;
  }

  /// The mouse has gone away from the editor, or something covers it there. While it
  /// selects it still belongs to the editor, and leaves it at the end of that.
  void onMouseLeave(MouseInput input) {
    if (_isOver) {
      _isOver = false;
      _hasLeft = true;
      _tellIfLeft(input);
    }
  }

  void _tellIfLeft(MouseInput input) {
    if (_hasLeft && !isActive) {
      _hasLeft = false;
      events.tellLeave(input);
    }
  }

  /// A finger taps on the screen, for the [count]th time at this place. Returns
  /// whether that was on the text, which then gets the focus.
  bool onTap(MouseInput input, {required int count}) {
    if (isActive) {
      // The mouse selects already.
      return false;
    }
    final target = _getTargetAt(input.x, input.y);
    if (target
        case TextTarget(:final position) ||
            EmptyTarget(:final position) ||
            ViewZoneTarget(:final position, isInMargin: false)) {
      _controller.dispatchMouse(
        MouseDispatchData(
          position: position,
          mouseColumn: position.column,
          reveals: true,
          inSelectionMode: false,
          // More taps still select the word.
          mouseDownCount: math.min(count, 2),
          onInjectedText: target is TextTarget && target.injectedText != null,
        ),
      );
      return true;
    }
    // On the margin it does what the mouse does.
    final wasOver = _isOver;
    final click = MouseInput(x: input.x, y: input.y, button: .left);
    final isForText = onMouseDown(click);
    onMouseUp(click);
    if (!wasOver) {
      onMouseLeave(click);
    }
    return isForText;
  }

  /// A finger has been held on the screen for a while.
  void onLongPress(MouseInput input) =>
      events.tellContextMenu(input, () => _findForUser(input));

  bool _startAt(MouseInput input, MouseTarget target) {
    final button = input.button;
    if (button == null) {
      return false;
    }
    final isOnLineNumbers = switch (target) {
      MarginTarget(part: .lineNumbers) => true,
      _ => false,
    };
    if (!switch (target) {
      TextTarget() || EmptyTarget() => true,
      ViewZoneTarget(:final zone) =>
        _zones[zone.id]?.sendsClicksToText ?? false,
      _ =>
        isOnLineNumbers &&
            _context.configuration.options.get(.selectOnLineNumbers),
    }) {
      return false;
    }
    final place =
        _targets.findOutside(input.x, input.y, _selectionStart) ?? target;
    final position = _positionOf(place)!;
    final drag = _Drag(
      button: button,
      startedOnLineNumbers: isOnLineNumbers,
      count: _clicks.add(input, position, _now()),
      input: input,
    );
    _drag?.scrolling?.dispose();
    _drag = drag;
    _dispatch(
      drag,
      place,
      position: position,
      inSelectionMode: input.shiftKey,
      reveals: true,
    );
    return true;
  }

  /// Where [target] is in the text, for a selection.
  Position? _positionOf(MouseTarget target) =>
      switch (target) {
        ViewZoneTarget(:final zone) => zone.awayFrom(_selectionStart),
        _ => null,
      } ??
      target.position;

  /// The mouse has moved.
  void onMouseMove(MouseInput input) {
    final drag = _drag;
    if (drag == null) {
      if (_isOver) {
        events.tellMove(input, () => _findForUser(input));
      }
      _tellIfLeft(input);
      return;
    }
    if (input.button != drag.button) {
      stop();
      return;
    }
    drag.input = input;
    final outside = _targets.findOutside(input.x, input.y, _selectionStart);
    if (outside == null) {
      drag.scrolling?.dispose();
      drag.scrolling = null;
      final target = _getTargetAt(input.x, input.y);
      _dispatch(
        drag,
        target,
        position: _positionOf(target),
        inSelectionMode: true,
        reveals: true,
      );
    } else if (drag.scrolling case final scrolling?
        when scrolling.target.side.isVertical == outside.side.isVertical) {
      scrolling
        ..target = outside
        ..wake();
    } else {
      drag.scrolling?.dispose();
      drag.scrolling = _DragScrolling(this, drag, outside);
    }
  }

  /// The button is let go, or something else ends it: another key, a view that is
  /// not shown any more, or a window that has lost the focus.
  void stop() {
    _drag?.scrolling?.dispose();
    _drag = null;
  }

  void _dispatch(
    _Drag drag,
    MouseTarget target, {
    required Position? position,
    required bool inSelectionMode,
    required bool reveals,
  }) {
    if (position == null) {
      return;
    }
    final MouseInput(:altKey, :ctrlKey, :metaKey, :shiftKey) = drag.input;
    _controller.dispatchMouse(
      MouseDispatchData(
        position: position,
        mouseColumn: target.mouseColumn,
        reveals: reveals,
        startedOnLineNumbers: drag.startedOnLineNumbers,
        inSelectionMode: inSelectionMode,
        mouseDownCount: drag.count,
        altKey: altKey,
        ctrlKey: ctrlKey,
        metaKey: metaKey,
        shiftKey: shiftKey,
        middleButton: drag.button == .middle,
        onInjectedText: target is TextTarget && target.injectedText != null,
      ),
    );
  }
}

/// What holds from the press of a button until it is let go.
class _Drag({
  required final MouseButton button,
  required final bool startedOnLineNumbers,

  /// 1 for a click, 2 for a double click, and so on.
  required final int count,

  /// Where the mouse was the last time.
  required var MouseInput input,
}) {
  _DragScrolling? scrolling;
}

/// Counts the clicks at one place.
class _ClickCounter() {
  /// The last one, and how many belong together up to it.
  ({MouseInput input, Position position, int time, int count})? _last;

  int add(MouseInput input, Position position, int now) {
    final count = switch (_last) {
      final last?
          when last.input.button == input.button &&
              now - last.time <= _kMaxTimeBetweenClicks &&
              (input.x - last.input.x).abs() <= _kMaxDistanceBetweenClicks &&
              (input.y - last.input.y).abs() <= _kMaxDistanceBetweenClicks &&
              // The text can have changed below the mouse.
              position == last.position =>
        last.count + 1,
      _ => 1,
    };
    _last = (input: input, position: position, time: now, count: count);
    return count;
  }
}

/// Scrolls and selects as long as the mouse is held outside of the text.
///
/// When there is nothing left to scroll or to select it waits for a change, without a frame.
class _DragScrolling(
  final MouseHandler _handler,
  final _Drag _drag,
  var OutsideTarget target,
) {
  IDisposable? _frame;
  late int _time;

  this {
    wake();
  }

  ViewContext get _context => _handler._context;

  void dispose() => _frame?.dispose();

  /// Goes on with the next picture if it waits.
  void wake() {
    if (_frame == null) {
      _time = _handler._now();
      _schedule();
    }
  }

  void _schedule() => _frame = _handler._scheduleAtNextAnimationFrame(_scroll);

  void _scroll() {
    // It stays, so that nothing wakes this before it is through.
    _frame?.dispose();
    final now = _handler._now();
    final seconds = (now - _time) / 1000;
    _time = now;

    final OutsideTarget(:side, :distance) = target;
    final options = _context.configuration.options;
    final layoutInfo = options.get(.layoutInfo);
    final viewLayout = _context.viewLayout;
    // Lines, or characters of the widest kind.
    final unit = side.isVertical
        ? options.get(.lineHeight).toDouble()
        : options.get(.fontInfo).typicalFullwidthCharacterWidth;
    final room = side.isVertical ? layoutInfo.height : layoutInfo.contentWidth;
    final pixels =
        _speedAt(distance / unit, room / unit) *
        seconds *
        unit *
        (side.isVertical ? 1 : 0.5);
    final delta = side.isBackwards ? -pixels : pixels;
    final place = viewLayout.validateScrollPosition(
      scrollLeft: viewLayout.currentScrollLeft + (side.isVertical ? 0 : delta),
      scrollTop: viewLayout.currentScrollTop + (side.isVertical ? delta : 0),
    );
    viewLayout.setScrollPosition(
      .immediate,
      scrollLeft: place.scrollLeft,
      scrollTop: place.scrollTop,
    );

    final before = _selections;
    final edge = side.isVertical ? _findVertically() : _findSideways();
    _handler._dispatch(
      _drag,
      edge,
      position: edge.position,
      inSelectionMode: true,
      reveals: false,
    );
    if (_handler._drag != _drag || _drag.scrolling != this) {
      // Something that heard of the selection has ended it.
      return;
    }
    // Some commands select something else when they are repeated.
    if (_canGoOn ||
        !const ListEquality<Selection>().equals(before, _selections)) {
      _schedule();
    } else {
      _frame = null;
    }
  }

  /// How many lines or characters a second the text moves, by how far away the
  /// mouse is and how many of them the view shows.
  static double _speedAt(double distance, double shown) => switch (distance) {
    <= 1.5 => math.max(30, shown * (1 + distance)),
    <= 3 => math.max(60, shown * (2 + distance)),
    _ => math.max(200, shown * (7 + distance)),
  };

  List<Selection> get _selections => [
    for (final state in _context.viewModel.cursorStates)
      state.viewState.selection,
  ];

  bool get _canGoOn {
    final state = _context.viewLayout.scrollable.state;
    return switch (target.side) {
      .above => state.scrollTop > 0,
      .below => state.scrollTop < state.scrollHeight - state.height,
      .left => state.scrollLeft > 0,
      .right => state.scrollLeft < state.scrollWidth - state.width,
    };
  }

  /// The place in the first or last line in view.
  MouseTarget _findVertically() {
    final OutsideTarget(:mouseColumn, :side, :distance) = target;
    final ViewContext(:viewLayout, :viewModel) = _context;
    final lines = viewLayout.getLinesViewportData();
    if (side == .above) {
      return OutsideTarget(
        Position(lines.startLineNumber, 1),
        mouseColumn: mouseColumn,
        side: side,
        distance: distance,
      );
    }
    final last = lines.endLineNumber;
    final layoutInfo = _context.configuration.options.get(.layoutInfo);
    final MouseInput(:x) = _drag.input;
    // Beside the editor there is no text above the mouse.
    if (last < viewModel.lineCount && x >= 0 && x < layoutInfo.width) {
      final below = _handler._getTargetAt(
        x,
        layoutInfo.height - layoutInfo.horizontalScrollbarHeight - 0.1,
      );
      if (below.position?.lineNumber == last) {
        return below;
      }
    }
    return OutsideTarget(
      Position(last, viewModel.getLineMaxColumn(last)),
      mouseColumn: mouseColumn,
      side: side,
      distance: distance,
    );
  }

  /// The start or the end of the line.
  MouseTarget _findSideways() {
    final OutsideTarget(position: Position(:lineNumber), :side, :distance) =
        target;
    final viewModel = _context.viewModel;
    final isRtl = viewModel.getTextDirection(lineNumber) == .rtl;
    final column = side == (isRtl ? EditorSide.left : EditorSide.right)
        ? viewModel.getLineMaxColumn(lineNumber)
        : 1;
    return OutsideTarget(
      Position(lineNumber, column),
      mouseColumn: column,
      side: side,
      distance: distance,
    );
  }
}
