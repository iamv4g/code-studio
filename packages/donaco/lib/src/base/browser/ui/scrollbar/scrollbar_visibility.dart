import '../../../common/scrollable.dart';

/// How long a scrollbar takes to come and to go, in milliseconds. One that turns
/// round on the way takes as much less.
const _kFadeInTime = 100;
const _kFadeOutTime = 800;

/// Whether a scrollbar is seen, and how much of it while it comes or goes.
class ScrollbarVisibilityController(var ScrollbarVisibility _visibility) {
  bool _isNeeded = false;
  bool _isWanted = false;
  bool _isVisible = false;

  /// The opacity when the last change began, and how that goes on.
  double _from = 0;
  int _start = 0;
  double _duration = 0;

  /// Whether the scrollbar is there for the mouse. One that goes is not.
  bool get isVisible => _isVisible;

  /// Sets what is not null, at the time [now] in milliseconds: the setting of
  /// the user, whether there is something to scroll, and whether the user does
  /// something for which they want to see it.
  void update(
    int now, {
    ScrollbarVisibility? visibility,
    bool? isNeeded,
    bool? isWanted,
  }) {
    _visibility = visibility ?? _visibility;
    _isNeeded = isNeeded ?? _isNeeded;
    _isWanted = isWanted ?? _isWanted;
    final isVisible =
        _isNeeded &&
        switch (_visibility) {
          .auto => _isWanted,
          .hidden => false,
          .visible => true,
        };
    if (isVisible != _isVisible) {
      _from = opacityAt(now);
      _start = now;
      _duration = switch (isVisible) {
        true => _kFadeInTime * (1 - _from),
        // Without anything to scroll it goes at once.
        false when !_isNeeded => 0,
        false => _kFadeOutTime * _from,
      };
      _isVisible = isVisible;
    }
  }

  double opacityAt(int now) {
    final target = _isVisible ? 1.0 : 0.0;
    final passed = now - _start;
    return passed >= _duration
        ? target
        : _from + (target - _from) * passed / _duration;
  }

  /// Whether the opacity still changes after the time [now].
  bool isFadingAt(int now) => now - _start < _duration;
}
