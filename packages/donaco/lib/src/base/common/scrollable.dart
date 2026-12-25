import 'package:meta/meta.dart';

import 'event.dart';
import 'lifecycle.dart';

enum ScrollbarVisibility { auto, hidden, visible }

/// The size of a view and of what it shows, and how far that is scrolled. The
/// position is always one that can be reached.
@immutable
class const ScrollState._({
  required final bool _forceIntegerValues,

  /// The position that was asked for. It may be reached when the size changes.
  required final double rawScrollLeft,
  required final double rawScrollTop,
  required final double width,
  required final double scrollWidth,
  required final double scrollLeft,
  required final double height,
  required final double scrollHeight,
  required final double scrollTop,
}) {
  factory({
    required bool forceIntegerValues,
    double width = 0,
    double scrollWidth = 0,
    double scrollLeft = 0,
    double height = 0,
    double scrollHeight = 0,
    double scrollTop = 0,
  }) {
    if (forceIntegerValues) {
      width = _toWhole(width);
      scrollWidth = _toWhole(scrollWidth);
      scrollLeft = _toWhole(scrollLeft);
      height = _toWhole(height);
      scrollHeight = _toWhole(scrollHeight);
      scrollTop = _toWhole(scrollTop);
    }
    if (width < 0) {
      width = 0;
    }
    if (height < 0) {
      height = 0;
    }
    return ._(
      forceIntegerValues: forceIntegerValues,
      rawScrollLeft: scrollLeft,
      rawScrollTop: scrollTop,
      width: width,
      scrollWidth: scrollWidth,
      scrollLeft: _limit(scrollLeft, scrollWidth - width),
      height: height,
      scrollHeight: scrollHeight,
      scrollTop: _limit(scrollTop, scrollHeight - height),
    );
  }

  /// What is not a number counts as 0. It would never be equal to itself, so that
  /// each call would send an event. The sum turns -0.0 into 0.0.
  static double _toWhole(double value) =>
      value.isNaN ? 0 : value.truncateToDouble() + 0;

  static double _limit(double position, double max) {
    if (position > max) {
      position = max;
    }
    return position < 0 ? 0 : position;
  }

  /// This state with another size. With [useRawScrollPositions] it goes to the
  /// position that was asked for, if that can be reached now.
  ScrollState withScrollDimensions({
    double? width,
    double? scrollWidth,
    double? height,
    double? scrollHeight,
    required bool useRawScrollPositions,
  }) => ScrollState(
    forceIntegerValues: _forceIntegerValues,
    width: width ?? this.width,
    scrollWidth: scrollWidth ?? this.scrollWidth,
    scrollLeft: useRawScrollPositions ? rawScrollLeft : scrollLeft,
    height: height ?? this.height,
    scrollHeight: scrollHeight ?? this.scrollHeight,
    scrollTop: useRawScrollPositions ? rawScrollTop : scrollTop,
  );

  /// This state at another position.
  ScrollState withScrollPosition({double? scrollLeft, double? scrollTop}) =>
      ScrollState(
        forceIntegerValues: _forceIntegerValues,
        width: width,
        scrollWidth: scrollWidth,
        scrollLeft: scrollLeft ?? rawScrollLeft,
        height: height,
        scrollHeight: scrollHeight,
        scrollTop: scrollTop ?? rawScrollTop,
      );

  @override
  bool operator ==(Object other) =>
      other is ScrollState &&
      rawScrollLeft == other.rawScrollLeft &&
      rawScrollTop == other.rawScrollTop &&
      width == other.width &&
      scrollWidth == other.scrollWidth &&
      scrollLeft == other.scrollLeft &&
      height == other.height &&
      scrollHeight == other.scrollHeight &&
      scrollTop == other.scrollTop;

  @override
  int get hashCode => Object.hash(
    rawScrollLeft,
    rawScrollTop,
    width,
    scrollWidth,
    height,
    scrollHeight,
  );
}

/// A change from one [ScrollState] to another.
class const ScrollEvent({
  required final ScrollState oldState,
  required final ScrollState state,

  /// Whether this is one of the steps to a position, also the last one, or a
  /// change of the size between them.
  required final bool inSmoothScrolling,
}) {
  bool get widthChanged => state.width != oldState.width;
  bool get scrollWidthChanged => state.scrollWidth != oldState.scrollWidth;
  bool get scrollLeftChanged => state.scrollLeft != oldState.scrollLeft;
  bool get heightChanged => state.height != oldState.height;
  bool get scrollHeightChanged => state.scrollHeight != oldState.scrollHeight;
  bool get scrollTopChanged => state.scrollTop != oldState.scrollTop;
}

final Stopwatch _clock = Stopwatch()..start();
int _getTime() => _clock.elapsedMilliseconds;

/// Something that can be scrolled, at once or in steps.
class Scrollable({
  required bool forceIntegerValues,

  /// How long it takes to scroll in steps, in milliseconds. With 0 there are
  /// none.
  required var int smoothScrollDuration,

  /// Calls a function before the next picture is drawn, unless the result is
  /// disposed before.
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start. Null for that of the system.
  int Function()? now,
}) extends Disposable {
  final int Function() _now = now ?? _getTime;
  ScrollState _state = ScrollState(forceIntegerValues: forceIntegerValues);
  SmoothScrollingOperation? _smoothScrolling;
  IDisposable? _animationFrame;

  late final Emitter<ScrollEvent> _onScroll = registerDisposable(Emitter());
  Event<ScrollEvent> get onScroll => _onScroll.event;

  @override
  void dispose() {
    _stopSmoothScrolling();
    super.dispose();
  }

  void _stopSmoothScrolling() {
    _animationFrame?.dispose();
    _animationFrame = null;
    _smoothScrolling = null;
  }

  /// The size and the position as they are now.
  ScrollState get state => _state;

  /// The state at the end of the steps, or the one of now if there are none.
  ScrollState get futureState => _smoothScrolling?.to ?? _state;

  bool get hasPendingScrollAnimation => _smoothScrolling != null;

  /// The state that a position would give.
  ScrollState validateScrollPosition({double? scrollLeft, double? scrollTop}) =>
      _state.withScrollPosition(scrollLeft: scrollLeft, scrollTop: scrollTop);

  void setScrollDimensions({
    double? width,
    double? scrollWidth,
    double? height,
    double? scrollHeight,
    required bool useRawScrollPositions,
  }) {
    _setState(
      _state.withScrollDimensions(
        width: width,
        scrollWidth: scrollWidth,
        height: height,
        scrollHeight: scrollHeight,
        useRawScrollPositions: useRawScrollPositions,
      ),
      inSmoothScrolling: _smoothScrolling != null,
    );
    // Validate outstanding animated scroll position target
    if (_smoothScrolling case final smoothScrolling?) {
      _smoothScrolling = smoothScrolling._withDimensionsOf(_state);
    }
  }

  void setScrollPositionNow({double? scrollLeft, double? scrollTop}) {
    final state = _state.withScrollPosition(
      scrollLeft: scrollLeft,
      scrollTop: scrollTop,
    );
    // Terminate any outstanding smooth scrolling
    _stopSmoothScrolling();
    _setState(state, inSmoothScrolling: false);
  }

  /// Scrolls in steps. With [reuseAnimation] the steps that have begun lead to
  /// the new position, in the time that is left.
  void setScrollPositionSmooth({
    double? scrollLeft,
    double? scrollTop,
    bool reuseAnimation = false,
  }) {
    if (smoothScrollDuration == 0) {
      // Smooth scrolling not supported.
      setScrollPositionNow(scrollLeft: scrollLeft, scrollTop: scrollTop);
      return;
    }
    final current = _smoothScrolling;
    // What is not given stays as the steps have it.
    final target = _state.withScrollPosition(
      scrollLeft: scrollLeft ?? current?.to.scrollLeft,
      scrollTop: scrollTop ?? current?.to.scrollTop,
    );
    if (current != null &&
        current.to.scrollLeft == target.scrollLeft &&
        current.to.scrollTop == target.scrollTop) {
      // No need to interrupt or extend the current animation since we're going
      // to the same place
      return;
    }
    _stopSmoothScrolling();
    _smoothScrolling = current != null && reuseAnimation
        ? SmoothScrollingOperation(
            current.from,
            target,
            startTime: current.startTime,
            duration: current.duration,
          )
        : SmoothScrollingOperation.start(
            _state,
            target,
            now: _now(),
            duration: smoothScrollDuration,
          );
    _scheduleStep();
  }

  void _scheduleStep() {
    // A listener may have begun new steps.
    _animationFrame?.dispose();
    _animationFrame = _scheduleAtNextAnimationFrame(() {
      _animationFrame?.dispose();
      _animationFrame = null;
      _performSmoothScrolling();
    });
  }

  void _performSmoothScrolling() {
    final smoothScrolling = _smoothScrolling;
    if (smoothScrolling == null) {
      return;
    }
    final (:scrollLeft, :scrollTop, :isDone) = smoothScrolling.tick(_now());
    _setState(
      _state.withScrollPosition(scrollLeft: scrollLeft, scrollTop: scrollTop),
      inSmoothScrolling: true,
    );
    if (_smoothScrolling == null) {
      // Looks like someone canceled the smooth scrolling from the scroll event
      // handler
      return;
    }
    if (isDone) {
      _stopSmoothScrolling();
    } else {
      _scheduleStep();
    }
  }

  void _setState(ScrollState state, {required bool inSmoothScrolling}) {
    final oldState = _state;
    if (oldState == state) {
      return;
    }
    _state = state;
    _onScroll.fire(
      ScrollEvent(
        oldState: oldState,
        state: state,
        inSmoothScrolling: inSmoothScrolling,
      ),
    );
  }
}

/// The way from one position to another, fast at first and slow at the end.
class SmoothScrollingOperation(
  final ScrollState from,
  final ScrollState to, {

  /// In milliseconds
  required final int startTime,
  required final int duration,
}) {
  /// Starts a little before [now], so that the first step is not empty.
  factory start(
    ScrollState from,
    ScrollState to, {
    required int now,
    required int duration,
  }) => SmoothScrollingOperation(
    from,
    to,
    startTime: now - 10,
    duration: duration + 10,
  );

  /// The same way to the same position, as far as it can be reached with the
  /// size of [state].
  SmoothScrollingOperation _withDimensionsOf(ScrollState state) =>
      SmoothScrollingOperation(
        from,
        state.withScrollPosition(
          scrollLeft: to.scrollLeft,
          scrollTop: to.scrollTop,
        ),
        startTime: startTime,
        duration: duration,
      );

  /// The position at the time [now].
  ({double scrollLeft, double scrollTop, bool isDone}) tick(int now) {
    final completion = (now - startTime) / duration;
    if (completion >= 1) {
      return (scrollLeft: to.scrollLeft, scrollTop: to.scrollTop, isDone: true);
    }
    return (
      scrollLeft: _move(from.scrollLeft, to.scrollLeft, to.width, completion),
      scrollTop: _move(from.scrollTop, to.scrollTop, to.height, completion),
      isDone: false,
    );
  }

  static double _move(double from, double to, double size, double completion) {
    if ((from - to).abs() <= 2.5 * size) {
      return _easeOut(from, to, completion);
    }
    // For a long way only its start and its end are shown.
    const cut = 0.33;
    final part = from < to ? 0.75 * size : -0.75 * size;
    return completion < cut
        ? _easeOut(from, from + part, completion / cut)
        : _easeOut(to - part, to, (completion - cut) / (1 - cut));
  }

  static double _easeOut(double from, double to, double completion) {
    final rest = 1 - completion;
    return from + (to - from) * (1 - rest * rest * rest);
  }
}
