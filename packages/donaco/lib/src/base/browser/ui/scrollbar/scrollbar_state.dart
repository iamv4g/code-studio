import 'dart:math' as math;

import 'package:meta/meta.dart';

/// The least size of a slider, so that it can still be clicked.
const _kMinimumSliderSize = 20;

/// Where the slider of a scrollbar is, in whole pixels along the scrollbar.
///
/// A place on the scrollbar counts from its start, with the arrow there.
@immutable
class const ScrollbarState({
  /// The size of the arrow at each end, 0 without arrows.
  required final int arrowSize,

  /// What the other scrollbar takes away at the end of this one.
  required final int _oppositeScrollbarSize,

  /// How much is seen, how much there is, and where what is seen begins.
  required final int _visibleSize,
  required final int _scrollSize,
  required final int scrollPosition,
}) {
  /// The length of the whole scrollbar.
  int get size => math.max(0, _visibleSize - _oppositeScrollbarSize);

  int get _sizeWithoutArrows => math.max(0, size - 2 * arrowSize);

  bool get isNeeded => _scrollSize > 0 && _scrollSize > _visibleSize;

  int get sliderSize => isNeeded
      ? math.max(
          _kMinimumSliderSize,
          _visibleSize * _sizeWithoutArrows ~/ _scrollSize,
        )
      : _sizeWithoutArrows;

  /// By how much the slider moves for each pixel that the text moves. 0 if there
  /// is no room for it to move.
  double get _sliderRatio => isNeeded
      ? math.max(0, _sizeWithoutArrows - sliderSize) /
            (_scrollSize - _visibleSize)
      : 0;

  /// Where the slider begins, behind the arrow.
  int get sliderPosition => (scrollPosition * _sliderRatio).round();

  /// Whether [offset] is a place on the slider.
  bool isOnSlider(double offset) {
    final start = arrowSize + sliderPosition;
    return start <= offset && offset <= start + sliderSize;
  }

  /// The position with which the middle of the slider comes to [offset].
  int scrollPositionFromOffset(double offset) =>
      _scrollPositionOf(offset - arrowSize - sliderSize / 2);

  /// The position one page before or after this one, to the side of the slider
  /// on which [offset] is.
  int scrollPositionFromOffsetPaged(double offset) {
    if (!isNeeded) {
      return 0;
    }
    return offset - arrowSize < sliderPosition
        ? scrollPosition - _visibleSize
        : scrollPosition + _visibleSize;
  }

  /// The position with which the slider has moved by [delta].
  int scrollPositionFromDelta(double delta) =>
      _scrollPositionOf(sliderPosition + delta);

  int _scrollPositionOf(double sliderPosition) {
    if (!isNeeded) {
      return 0;
    }
    final ratio = _sliderRatio;
    return ratio == 0 ? scrollPosition : (sliderPosition / ratio + 0.5).floor();
  }

  @override
  bool operator ==(Object other) =>
      other is ScrollbarState &&
      arrowSize == other.arrowSize &&
      _oppositeScrollbarSize == other._oppositeScrollbarSize &&
      _visibleSize == other._visibleSize &&
      _scrollSize == other._scrollSize &&
      scrollPosition == other.scrollPosition;

  @override
  int get hashCode => Object.hash(
    arrowSize,
    _oppositeScrollbarSize,
    _visibleSize,
    _scrollSize,
    scrollPosition,
  );
}
