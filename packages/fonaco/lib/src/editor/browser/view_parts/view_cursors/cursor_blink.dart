import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:flutter/animation.dart' show Curves;

/// How long the cursor stands still after it has moved, and how long it is there
/// or gone when it only blinks.
const _kInterval = 500;

/// How long it fades before it stands still for good.
const _kFadeDuration = 20 * _kInterval;

/// The rhythm in which the cursors come and go.
///
/// It asks for a frame only while something changes: between two changes it
/// waits with a timer, and a cursor that does not blink needs nothing.
class CursorBlink({
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,

  /// Called when [visibility] has changed by itself.
  required final void Function() _onChange,
}) implements IDisposable {
  CursorBlinking _style = .solid;
  late int _start;
  Timer? _timer;
  IDisposable? _animationFrame;

  /// How much there is of the cursors, from 0 to 1: how opaque they are, or how
  /// high with [CursorBlinking.expand].
  double get visibility => _visibility;
  double _visibility = 1;

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _animationFrame?.dispose();
    _animationFrame = null;
  }

  /// Shows the cursors, and begins again. With [CursorBlinking.solid] nothing
  /// more happens.
  void restart(CursorBlinking style) {
    dispose();
    _style = style;
    _visibility = 1;
    switch (style) {
      case .solid:
        break;
      case .blink:
        _timer = Timer.periodic(
          const Duration(milliseconds: _kInterval),
          (_) => _show(1 - _visibility),
        );
      case .smooth || .phase || .expand:
        _start = _now() + _kInterval;
        _wait(_kInterval);
    }
  }

  void _show(double value) {
    if (value != _visibility) {
      _visibility = value;
      _onChange();
    }
  }

  void _wait(int milliseconds) =>
      _timer = Timer(Duration(milliseconds: milliseconds), _fade);

  void _fade() {
    _animationFrame = null;
    final elapsed = _now() - _start;
    if (elapsed >= _kFadeDuration) {
      _show(1);
      return;
    }
    // Every other time it goes backwards.
    const cycle = 2 * _kInterval;
    final time = elapsed % cycle;
    // From when to when it goes, of the time in one direction
    final (from, to) = switch (_style) {
      .phase => (_kInterval ~/ 5, _kInterval * 9 ~/ 10),
      .expand => (_kInterval ~/ 5, _kInterval * 4 ~/ 5),
      _ => (_kInterval ~/ 5, _kInterval * 3 ~/ 5),
    };
    final position = time < _kInterval ? time : cycle - time;
    _show(
      1 -
          Curves.easeInOut.transform(
            ((position - from) / (to - from)).clamp(0, 1),
          ),
    );
    if (position < from) {
      // There, until it goes
      _wait((from - time) % cycle);
    } else if (position > to) {
      // Gone, until it comes back
      _wait(cycle - to - time);
    } else {
      _animationFrame = _scheduleAtNextAnimationFrame(_fade);
    }
  }
}
