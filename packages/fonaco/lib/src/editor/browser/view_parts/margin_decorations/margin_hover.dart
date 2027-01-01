import 'package:donaco/donaco.dart';
import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/widgets.dart' show WidgetsBinding;

/// How long the arrows take to come and to go, in milliseconds. Those that turn round on
/// the way take as much less.
const _kFadeTime = 500;

/// How much is seen of what comes with the mouse over the margin.
class MarginHover({
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,
  required final void Function() _onNeedsPaint,
}) implements IDisposable {
  bool get isOver => _isOver;
  bool _isOver = false;

  /// The opacity when the last change began, and how that goes on.
  late double _from;
  int _start = 0;

  /// Until the first change nothing is on its way.
  double _duration = 0;
  IDisposable? _animationFrame;

  double get opacity {
    final target = _isOver ? 1.0 : 0.0;
    final passed = _now() - _start;
    return passed >= _duration
        ? target
        : _from + (target - _from) * Curves.ease.transform(passed / _duration);
  }

  /// Nothing fades when nothing [isSeen] of it, or if the user wants no movement.
  void change({required bool isOver, required bool isSeen}) {
    final now = opacity;
    _from = now;
    _isOver = isOver;
    _start = _now();
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    _duration = !isSeen || features.disableAnimations || features.reduceMotion
        ? 0
        : _kFadeTime * (isOver ? 1 - now : now);
    if (isSeen) _paint();
  }

  void _paint() {
    _animationFrame?.dispose();
    _animationFrame = _now() - _start < _duration
        ? _scheduleAtNextAnimationFrame(_paint)
        : null;
    _onNeedsPaint();
  }

  @override
  void dispose() => _animationFrame?.dispose();
}
