import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/physics.dart';

/// Chromium counts so many pixels of macOS as a notch of the wheel, also for a
/// trackpad.
const _kPixelsPerNotch = 40.0;

/// How many pixels Flutter tells of two fingers on a trackpad for a notch of the
/// wheel.
double get pixelsPerTrackpadNotch => switch (defaultTargetPlatform) {
  .linux => 53,
  .windows => 120,
  _ => _kPixelsPerNotch,
};

/// Below this speed, in pixels per second, a movement does not go on.
const _kMinimumSpeed = 50.0;

/// Scrolls the text with the wheel and with two fingers on a trackpad.
class WheelScroller(
  final ViewContext _context, {
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,
}) {
  final MouseWheelClassifier _classifier = MouseWheelClassifier();
  _Momentum? _momentum;
  IDisposable? _animationFrame;

  void dispose() => stop();

  /// Whether the text still moves after the fingers have left.
  bool get isGoingOn => _momentum != null;

  ComputedEditorOptions get _options => _context.configuration.options;
  Scrollable get _scrollable => _context.viewLayout.scrollable;

  /// Whether a movement in this direction scrolls, or is kept from what is
  /// around the editor.
  bool accepts(
    Offset pixels, {
    required bool turnsSideways,
    required bool isFast,
  }) {
    final EditorScrollbarOptions(:handleMouseWheel, :alwaysConsumeMouseWheel) =
        _options.get(.scrollbar);
    return handleMouseWheel &&
        (alwaysConsumeMouseWheel ||
            _targetOf(
                  _notchesOf(pixels),
                  turnsSideways: turnsSideways,
                  isFast: isFast,
                ) !=
                null);
  }

  /// Whether two fingers have not moved enough yet to scroll anything.
  bool isTooLittle(Offset pixels) => _notchesOf(pixels) == Offset.zero;

  /// A turn of the wheel by so many [pixels] of the system, of which a notch has
  /// [pixelsPerNotch].
  void turnWheel(
    Offset pixels, {
    double pixelsPerNotch = _kPixelsPerNotch,
    bool turnsSideways = false,
    bool isFast = false,
  }) {
    stop();
    final notches = pixels / pixelsPerNotch;
    _classifier.accept(notches.dx, notches.dy);
    if (_targetOf(notches, turnsSideways: turnsSideways, isFast: isFast)
        case (:final scrollLeft, :final scrollTop)?) {
      if (_classifier.isPhysicalMouseWheel) {
        // In steps, if the user has them switched on.
        _scrollable.setScrollPositionSmooth(
          scrollLeft: scrollLeft,
          scrollTop: scrollTop,
        );
      } else {
        _scrollable.setScrollPositionNow(
          scrollLeft: scrollLeft,
          scrollTop: scrollTop,
        );
      }
    }
  }

  /// Two fingers have moved the text by [pixels] on a trackpad.
  void moveBy(
    Offset pixels, {
    bool turnsSideways = false,
    bool isFast = false,
  }) {
    stop();
    _moveBy(_notchesOf(pixels), turnsSideways: turnsSideways, isFast: isFast);
  }

  static Offset _notchesOf(Offset pixels) {
    final notches = pixels / pixelsPerTrackpadNotch;
    if (defaultTargetPlatform != .linux) {
      return notches;
    }
    // Chromium tells a page of whole 120ths of a notch, and cuts off the rest.
    // The pixels of Flutter are differences, which can be a little too small.
    double cut(double value) =>
        (value * 120 + value.sign * 1e-6).truncateToDouble() / 120;
    return Offset(cut(notches.dx), cut(notches.dy));
  }

  void _moveBy(
    Offset notches, {
    required bool turnsSideways,
    required bool isFast,
  }) {
    if (_targetOf(notches, turnsSideways: turnsSideways, isFast: isFast)
        case (:final scrollLeft, :final scrollTop)?) {
      _scrollable.setScrollPositionNow(
        scrollLeft: scrollLeft,
        scrollTop: scrollTop,
      );
    }
  }

  /// The fingers have left the trackpad at a speed of [pixelsPerSecond]: the text
  /// goes on and becomes slower.
  ///
  /// macOS and Windows do that for each program, but Flutter drops what they send
  /// then. On Linux nobody does it, so that the user has to ask for it.
  void release(
    Offset pixelsPerSecond, {
    bool turnsSideways = false,
    bool isFast = false,
  }) {
    stop();
    final speed = pixelsPerSecond.distance;
    if (speed < _kMinimumSpeed ||
        defaultTargetPlatform == .linux && !_options.get(.inertialScroll)) {
      return;
    }
    _momentum = _Momentum(
      // The numbers with which Flutter scrolls on macOS.
      FrictionSimulation(0.135, 0, speed, constantDeceleration: 1400),
      direction: pixelsPerSecond / speed,
      start: _now(),
      turnsSideways: turnsSideways,
      isFast: isFast,
      position: _position,
    );
    _animationFrame = _scheduleAtNextAnimationFrame(_goOn);
  }

  Offset get _position {
    final ScrollState(:scrollLeft, :scrollTop) = _scrollable.state;
    return Offset(scrollLeft, scrollTop);
  }

  void stop() {
    _animationFrame?.dispose();
    _animationFrame = null;
    _momentum = null;
  }

  void _goOn() {
    _animationFrame = null;
    final momentum = _momentum;
    if (momentum == null || _position != momentum.position) {
      // Something else has scrolled.
      _momentum = null;
      return;
    }
    final seconds = (_now() - momentum.start) / 1000;
    final distance = momentum.simulation.x(seconds);
    _moveBy(
      momentum.direction *
          ((distance - momentum.distance) / pixelsPerTrackpadNotch),
      turnsSideways: momentum.turnsSideways,
      isFast: momentum.isFast,
    );
    final position = _position;
    final isAtEnd =
        distance > momentum.distance && position == momentum.position;
    if (isAtEnd || momentum.simulation.isDone(seconds)) {
      _momentum = null;
      return;
    }
    momentum
      ..distance = distance
      ..position = position;
    _animationFrame = _scheduleAtNextAnimationFrame(_goOn);
  }

  ({double? scrollLeft, double? scrollTop})? _targetOf(
    Offset notches, {
    required bool turnsSideways,
    required bool isFast,
  }) => computeWheelScroll(
    notches.dx,
    notches.dy,
    state: _scrollable.futureState,
    options: _options,
    turnsSideways: turnsSideways,
    isFast: isFast,
  );
}

/// A movement that goes on without the fingers.
class _Momentum(
  final Simulation simulation, {
  required final Offset direction,
  required final int start,
  required final bool turnsSideways,
  required final bool isFast,

  /// What the last step has left.
  required var Offset position,
}) {
  /// How far it has gone, in pixels of the system.
  double distance = 0;
}
