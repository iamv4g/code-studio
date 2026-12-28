import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import '../../../../platform/colors.dart';
import '../../view/view_part.dart';

/// How long the scrollbars stay after the last scroll.
const _kHideTimeout = Duration(milliseconds: 500);

/// How far from the scrollbar the mouse can be on Windows while it moves the
/// slider. Further away the text goes back to where it was.
const _kDragResetDistance = 140;

/// The two scrollbars beside the text, and what the mouse does with them.
class EditorScrollbar(
  super.context, {
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,

  /// Called when the scrollbars look different without an event of the view.
  required final void Function() _onNeedsPaint,
}) extends ViewPart {
  late final _Bar _vertical = _Bar(this, .vertical);
  late final _Bar _horizontal = _Bar(this, .horizontal);
  late final List<_Bar> _bars = [_vertical, _horizontal];
  late final RunOnceScheduler _hideLater = registerDisposable(
    RunOnceScheduler(_hide, _kHideTimeout),
  );

  /// Where the mouse is in the editor, if it is there.
  Offset? _mouse;
  _Drag? _drag;
  IDisposable? _animationFrame;
  bool _isShown = false;

  @override
  void dispose() {
    _animationFrame?.dispose();
    super.dispose();
  }

  Scrollable get _scrollable => context.viewLayout.scrollable;
  EditorScrollbarOptions get _options =>
      context.configuration.options.get(.scrollbar);

  /// The box of the text and the minimap, at whose edges the scrollbars are.
  Rect get _bounds {
    final options = context.configuration.options;
    final EditorLayoutInfo(:contentLeft, :contentWidth, :minimap, :height) =
        options.get(.layoutInfo);
    return Rect.fromLTWH(
      contentLeft.toDouble(),
      0,
      (contentWidth +
              (options.get(.minimap).side == .right ? minimap.minimapWidth : 0))
          .toDouble(),
      height.toDouble(),
    );
  }

  @override
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewConfigurationChangedEvent():
        // Another place of the minimap is another layout.
        if (!event.hasChanged(.scrollbar) && !event.hasChanged(.layoutInfo)) {
          return false;
        }
        _update();
        return true;
      case ViewScrollChangedEvent():
        _reveal();
        return true;
      case ViewThemeChangedEvent():
        return true;
      default:
        return false;
    }
  }

  // ---- When they are seen

  /// Whether the editor is on the screen. Otherwise nothing asks for a frame, and
  /// the mouse is not there.
  set isShown(bool value) {
    if (value == _isShown) {
      return;
    }
    _isShown = value;
    if (!value) {
      _animationFrame?.dispose();
      _animationFrame = null;
      _drag = null;
      onMouseLeave();
      // Nothing fades until it is shown again.
      _onNeedsPaint();
    }
    _update();
  }

  void _update({bool? isWanted}) {
    final now = _now();
    for (final bar in _bars) {
      bar.visibility.update(
        now,
        visibility: bar.setting,
        isNeeded: bar.state.isNeeded,
        isWanted: isWanted,
      );
    }
    if (_isShown && _isFading) {
      _animationFrame ??= _scheduleAtNextAnimationFrame(_fade);
    }
  }

  bool get _isFading {
    final now = _now();
    return _bars.any((bar) => bar.visibility.isFadingAt(now));
  }

  void _fade() {
    _animationFrame = _isFading ? _scheduleAtNextAnimationFrame(_fade) : null;
    _onNeedsPaint();
  }

  bool get _isUsed => _mouse != null || _drag != null;

  void _reveal() {
    _update(isWanted: true);
    if (!_isUsed) {
      _hideLater.schedule();
    }
  }

  void _hide() {
    if (!_isUsed) {
      _update(isWanted: false);
    }
  }

  // ---- The mouse

  /// The mouse is over the editor, at a place in it.
  void onMouseOver(Offset position) => _change(() {
    final wasOver = _mouse != null;
    _mouse = position;
    if (!wasOver) {
      _reveal();
    }
  });

  void onMouseLeave() => _change(() {
    _mouse = null;
    _hide();
  });

  /// Has the sliders painted if [change] gives one of them another color. When a
  /// scrollbar comes or goes, [_fade] does it.
  void _change(void Function() change) {
    final before = (_hovered, _drag?.bar);
    change();
    if ((_hovered, _drag?.bar) != before) {
      _onNeedsPaint();
    }
  }

  /// The scrollbar with the mouse on its slider. While one is held, the mouse is
  /// on no other.
  _Bar? get _hovered => switch (_mouse) {
    final mouse? when _drag == null =>
      _bars.where((bar) => bar.isOnSlider(mouse)).firstOrNull,
    _ => null,
  };

  /// Whether a scrollbar is seen at [position], so that a click there is not one
  /// on the text.
  bool contains(Offset position) => _barAt(position) != null;

  _Bar? _barAt(Offset position) => _bars
      .where(
        (bar) =>
            bar.visibility.isVisible && bar.track.contains(position) ||
            bar.isOnSlider(position),
      )
      .firstOrNull;

  /// The mouse or a finger comes down. Returns whether that was on a scrollbar.
  /// Beside the slider the text scrolls to that place; then the slider follows
  /// this [pointer] until [onPointerUp], whatever others do.
  bool onPointerDown(Offset position, {int pointer = 0}) {
    final bar = _barAt(position);
    if (bar == null || _drag != null) {
      return bar != null;
    }
    if (!bar.isOnSlider(position)) {
      final offset = bar.along(position) - bar.along(bar.track.topLeft);
      bar.scrollTo(
        _options.scrollByPage
            ? bar.state.scrollPositionFromOffsetPaged(offset)
            : bar.state.scrollPositionFromOffset(offset),
      );
    }
    _change(() {
      _drag = _Drag(pointer, bar, position, bar.state);
      _reveal();
    });
    return true;
  }

  void onPointerMove(Offset position, {int pointer = 0, bool isMouse = true}) {
    if (_drag
        case _Drag(
          pointer: final dragging,
          :final bar,
          :final start,
          :final state,
        )
        when dragging == pointer) {
      if (isMouse && _mouse != null) {
        _mouse = position;
      }
      final distance = (bar.across(position) - bar.across(start)).abs();
      bar.scrollTo(
        operatingSystem == .windows && distance > _kDragResetDistance
            ? state.scrollPosition
            : state.scrollPositionFromDelta(
                bar.along(position) - bar.along(start),
              ),
      );
    }
  }

  void onPointerUp({int pointer = 0}) {
    if (_drag?.pointer == pointer) {
      _change(() {
        _drag = null;
        _hide();
      });
    }
  }

  // ---- Painting

  @override
  void paint(Canvas canvas, Size size) {
    final now = _now();
    final hovered = _hovered;
    for (final bar in [_horizontal, _vertical]) {
      final opacity = bar.visibility.opacityAt(now);
      if (opacity == 0) {
        continue;
      }
      void paintBox(Rect box, ColorContribution color) {
        if (context.theme.getColor(color)?.toUi() case final color?) {
          canvas.drawRect(
            box,
            Paint()..color = color.withValues(alpha: color.a * opacity),
          );
        }
      }

      paintBox(bar.track, kScrollbarBackground);
      paintBox(
        bar.slider,
        bar == _drag?.bar
            ? kScrollbarSliderActiveBackground
            : bar == hovered
            ? kScrollbarSliderHoverBackground
            : kScrollbarSliderBackground,
      );
    }
  }
}

/// The mouse or a finger holds the slider of [bar] since it was at [start], where
/// the scrollbar was in [state].
class const _Drag(
  final int pointer,
  final _Bar bar,
  final Offset start,
  final ScrollbarState state,
);

enum _Axis { vertical, horizontal }

class _Bar(final EditorScrollbar _parent, final _Axis _axis) {
  late final ScrollbarVisibilityController visibility =
      ScrollbarVisibilityController(setting);

  bool get _isVertical => _axis == .vertical;

  ScrollbarVisibility get setting {
    final EditorScrollbarOptions(:vertical, :horizontal) = _parent._options;
    return _isVertical ? vertical : horizontal;
  }

  /// How thick it is, and how thick its slider.
  int get _size => setting == .hidden
      ? 0
      : _isVertical
      ? _parent._options.verticalScrollbarSize
      : _parent._options.horizontalScrollbarSize;
  int get _sliderSize => _isVertical
      ? _parent._options.verticalSliderSize
      : _parent._options.horizontalSliderSize;

  ScrollbarState get state {
    final scroll = _parent._scrollable.state;
    return ScrollbarState(
      arrowSize: 0,
      // The vertical one goes down to the end, and the other ends before it.
      oppositeScrollbarSize: _isVertical ? 0 : _parent._vertical._size,
      visibleSize: (_isVertical ? scroll.height : scroll.width).toInt(),
      scrollSize: (_isVertical ? scroll.scrollHeight : scroll.scrollWidth)
          .toInt(),
      scrollPosition: (_isVertical ? scroll.scrollTop : scroll.scrollLeft)
          .toInt(),
    );
  }

  double along(Offset position) => _isVertical ? position.dy : position.dx;
  double across(Offset position) => _isVertical ? position.dx : position.dy;

  /// As much of [box] as there is room for, so that it never covers the margin.
  Rect _cutOff(Rect box) {
    final rest = box.intersect(_parent._bounds);
    return rest.isEmpty ? .zero : rest;
  }

  Rect get track => _cutOff(_wholeTrack);

  Rect get _wholeTrack {
    final bounds = _parent._bounds;
    final length = state.size.toDouble();
    return _isVertical
        ? Rect.fromLTWH(bounds.right - _size, 0, _size.toDouble(), length)
        : Rect.fromLTWH(
            bounds.left,
            bounds.bottom - _size,
            length,
            _size.toDouble(),
          );
  }

  /// The slider, as much of it as there is room for. It can be thicker than the
  /// scrollbar.
  Rect get slider {
    final ScrollbarState(:sliderPosition, :sliderSize) = state;
    final inset = ((_size - _sliderSize) / 2).floorToDouble();
    final Rect(:topLeft) = _wholeTrack;
    final box = _isVertical
        ? topLeft + Offset(inset, sliderPosition.toDouble()) &
              Size(_sliderSize.toDouble(), sliderSize.toDouble())
        : topLeft + Offset(sliderPosition.toDouble(), inset) &
              Size(sliderSize.toDouble(), _sliderSize.toDouble());
    return _cutOff(box);
  }

  bool isOnSlider(Offset position) =>
      visibility.isVisible && slider.contains(position);

  void scrollTo(int position) => _isVertical
      ? _parent._scrollable.setScrollPositionNow(scrollTop: position.toDouble())
      : _parent._scrollable.setScrollPositionNow(
          scrollLeft: position.toDouble(),
        );
}
