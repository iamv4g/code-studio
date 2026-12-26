import 'dart:math' as math;

import '../../../../editor/common/config/editor_options.dart';
import '../../../common/scrollable.dart';

/// How many pixels a notch of the wheel scrolls.
const _kScrollWheelSensitivity = 50;

/// Finds out from the last turns of a wheel whether it is a wheel, or a trackpad
/// that says it is one.
class MouseWheelClassifier() {
  static const _capacity = 5;

  /// Of each turn between 0 for a wheel and 1 for a trackpad, the last one
  /// first.
  final List<double> _scores = [];
  late double _lastDeltaX;
  late double _lastDeltaY;

  bool get isPhysicalMouseWheel {
    if (_scores.isEmpty) {
      return false;
    }
    // 0.5 * last + 0.25 * 2nd last + 0.125 * 3rd last + ...
    var influence = 1.0;
    var score = 0.0;
    for (final (i, item) in _scores.indexed) {
      if (i < _scores.length - 1) {
        influence /= 2;
      }
      score += item * influence;
    }
    return score <= 0.5;
  }

  /// Takes a turn into account, in notches.
  void accept(double deltaX, double deltaY) {
    deltaX = deltaX.abs();
    deltaY = deltaY.abs();
    final score = _computeScore(deltaX, deltaY);
    _lastDeltaX = deltaX;
    _lastDeltaY = deltaY;
    if (_scores.length == _capacity) {
      _scores.removeLast();
    }
    _scores.insert(0, score);
  }

  double _computeScore(double deltaX, double deltaY) {
    if (deltaX > 0 && deltaY > 0) {
      // both axes exercised => definitely not a physical mouse wheel
      return 1;
    }
    var score = 0.5;
    if (!_isAlmostInt(deltaX) || !_isAlmostInt(deltaY)) {
      // non-integer deltas => indicator that this is not a physical mouse wheel
      score += 0.25;
    }
    // Non-accelerating scroll => indicator that this is a physical mouse wheel
    // These can be identified by seeing whether they are the module of one
    // another.
    if (_scores.isNotEmpty &&
        _isMultiple(deltaX, _lastDeltaX) &&
        _isMultiple(deltaY, _lastDeltaY)) {
      score -= 0.5;
    }
    return math.max(score, 0);
  }

  static bool _isMultiple(double a, double b) =>
      // Min 1 to avoid division by zero, module 1 will still be 0.
      math.max(a, b) % math.max(math.min(a, b), 1) == 0;

  /// With a small tolerance for the errors of the numbers.
  static bool _isAlmostInt(double value) =>
      (value.round() - value).abs() < 0.01 + 2.220446049250313e-14;
}

/// Where a turn of the wheel by [deltaX] and [deltaY] notches scrolls to, down
/// and to the right if they are positive. Null if it leads nowhere.
///
/// It counts from [state], the place where the view is or already scrolls to.
/// With [turnsSideways] a wheel that only goes up and down scrolls to the side,
/// with [isFast] it goes further.
({double? scrollLeft, double? scrollTop})? computeWheelScroll(
  double deltaX,
  double deltaY, {
  required ScrollState state,
  required ComputedEditorOptions options,
  bool turnsSideways = false,
  bool isFast = false,
}) {
  // In the order of upstream, on which the last digit depends and so the pixel.
  final sensitivity = options.get(.mouseWheelScrollSensitivity);
  deltaX *= sensitivity;
  deltaY *= sensitivity;
  if (options.get(.scrollPredominantAxis)) {
    if (deltaY.abs() >= deltaX.abs()) {
      deltaX = 0;
    } else {
      deltaY = 0;
    }
  }
  if (turnsSideways && deltaX == 0) {
    (deltaX, deltaY) = (deltaY, 0);
  }
  if (isFast) {
    final fastSensitivity = options.get(.fastScrollSensitivity);
    deltaX *= fastSensitivity;
    deltaY *= fastSensitivity;
  }
  final target = state.withScrollPosition(
    scrollLeft:
        state.scrollLeft + _awayFromZero(deltaX * _kScrollWheelSensitivity),
    scrollTop:
        state.scrollTop + _awayFromZero(deltaY * _kScrollWheelSensitivity),
  );
  final scrollLeft = target.scrollLeft == state.scrollLeft
      ? null
      : target.scrollLeft;
  final scrollTop = target.scrollTop == state.scrollTop
      ? null
      : target.scrollTop;
  return scrollLeft == null && scrollTop == null
      ? null
      : (scrollLeft: scrollLeft, scrollTop: scrollTop);
}

/// Turns 0.3 into 1 and -0.3 into -1. Otherwise a slow movement would never
/// scroll.
double _awayFromZero(double value) =>
    value.isNegative ? value.floorToDouble() : value.ceilToDouble();
