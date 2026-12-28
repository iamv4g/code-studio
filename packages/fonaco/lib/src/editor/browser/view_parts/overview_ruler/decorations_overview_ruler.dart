import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_part.dart';

/// The ruler under the vertical scrollbar, which stands for the whole text: with a mark
/// for each decoration that wants one, such as the hits of a search, and for each
/// cursor.
class DecorationsOverviewRuler(super.context) extends ViewPart {
  /// The decorations by their color, in the order in which they are painted. Null when
  /// they have to be asked for: that goes through all of the text.
  List<OverviewRulerDecorationsGroup>? _groups;

  /// Of the decorations when they were asked for.
  int _version = -1;
  int get _modelVersion =>
      context.viewModel.model.overviewRulerDecorationsVersion;

  bool _needsMarks = true;
  bool _needsCursors = true;

  /// Of the layout, when the marks were asked for the last time.
  int _lineHeightChangeCount = 0;
  bool _hasOtherLook = true;
  bool _hasChanged = false;

  List<OverviewMark> _marks = const [];
  List<OverviewMark> _cursorMarks = const [];

  /// The marks as they are painted, the later one in front.
  @visibleForTesting
  List<OverviewMark> get marks => [..._marks, ..._cursorMarks];

  @override
  bool get hasChanged => _hasChanged;

  @override
  void forceShouldRender() {
    super.forceShouldRender();
    _groups = null;
    _needsMarks = _needsCursors = _hasOtherLook = true;
  }

  @override
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewThemeChangedEvent() ||
          ViewFlushedEvent() ||
          ViewConfigurationChangedEvent():
        _groups = null;
        _needsMarks = _needsCursors = _hasOtherLook = true;
      case ViewLineMappingChangedEvent() ||
          ViewLinesInsertedEvent() ||
          ViewLinesDeletedEvent() ||
          // A decoration in a wrapped line can have come into the next part of it.
          ViewLinesChangedEvent(count: > 1):
        _groups = null;
        _needsMarks = _needsCursors = true;
      case ViewZonesChangedEvent() ||
          ViewScrollChangedEvent(
            source: ScrollEvent(scrollHeightChanged: true),
          ):
        _needsMarks = _needsCursors = true;
      case ViewCursorStateChangedEvent():
        _needsCursors = true;
      case ViewDecorationsChangedEvent():
        // Comes after each letter too.
        final hasOthers = _modelVersion != _version;
        if (hasOthers) {
          _groups = null;
        } else if (context.viewLayout.lineHeightChangeCount ==
            _lineHeightChangeCount) {
          return false;
        }
        // They can have given other heights to lines, with no more room in all.
        _needsMarks = _needsCursors = true;
      case _:
        return false;
    }
    return _isOn || _hasOtherLook;
  }

  ComputedEditorOptions get _options => context.configuration.options;

  bool get _isOn => _options.get(.overviewRulerLanes) > 0;

  @override
  void prepareRender(RenderingContext context) {
    final marks = _marks;
    final cursorMarks = _cursorMarks;
    // Should this fail, nothing is left of what was there.
    _marks = _cursorMarks = const [];
    if (_isOn) {
      final layout = _layout;
      if (_needsMarks) {
        _version = _modelVersion;
        _lineHeightChangeCount = this.context.viewLayout.lineHeightChangeCount;
        _marks = layout.findMarks(_groups ??= _findGroups());
      } else {
        _marks = marks;
      }
      if (!_needsCursors) {
        _cursorMarks = cursorMarks;
      } else if (!_options.get(.hideCursorInOverviewRuler)) {
        EditorColor? colorOf(ColorContribution color) =>
            this.context.theme.getColor(color)?.fade(0.7);
        _cursorMarks = layout.findCursorMarks(
          context.viewport.selections,
          single: colorOf(kEditorCursorForeground),
          primary: colorOf(kEditorMultiCursorPrimaryForeground),
          secondary: colorOf(kEditorMultiCursorSecondaryForeground),
        );
      }
    }
    _hasChanged =
        _hasOtherLook ||
        !listEquals(marks, _marks) ||
        !listEquals(cursorMarks, _cursorMarks);
    _needsMarks = _needsCursors = _hasOtherLook = false;
  }

  /// How often the decorations were asked for.
  @visibleForTesting
  int searchCount = 0;

  List<OverviewRulerDecorationsGroup> _findGroups() {
    searchCount++;
    return context.viewModel.getAllOverviewRulerDecorations(context.theme.value)
      ..sort();
  }

  /// Whether the ruler is at [place], with a mark there or not.
  bool contains(Offset place) => _isOn && _box.contains(place);

  Rect get _box {
    final EditorLayoutInfo(width: fullWidth, :overviewRuler) = _options.get(
      .layoutInfo,
    );
    final OverviewRulerPosition(:top, :right, :width, :height) = overviewRuler;
    return Rect.fromLTWH(
      (fullWidth - right - width).toDouble(),
      top.toDouble(),
      width.toDouble(),
      height.toDouble(),
    );
  }

  OverviewRulerLayout get _layout {
    final OverviewRulerPosition(:width, :height) = _options
        .get(.layoutInfo)
        .overviewRuler;
    final FontInfo(:pixelRatio, :lineHeight) = _options.get(.fontInfo);
    return OverviewRulerLayout(
      context.viewLayout,
      width: (width * pixelRatio).toInt(),
      height: (height * pixelRatio).toInt(),
      laneCount: _options.get(.overviewRulerLanes),
      lineHeight: lineHeight,
      pixelRatio: pixelRatio,
    );
  }

  /// What is behind the marks. Text that is too long goes on under the ruler, and with
  /// a minimap at its side it is covered there.
  EditorColor? get _background {
    final theme = context.theme;
    final EditorMinimapOptions(:enabled, :side) = _options.get(.minimap);
    return theme.getColor(kEditorOverviewRulerBackground) ??
        (enabled && side == .right ? theme.getColor(kEditorBackground) : null);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!_isOn) {
      return;
    }
    final FontInfo(:pixelRatio) = _options.get(.fontInfo);
    final OverviewRulerLayout(:width, :height) = _layout;
    final corner = snap(_box).topLeft;
    canvas
      ..save()
      ..translate(corner.dx, corner.dy)
      ..scale(1 / pixelRatio);
    final paint = Paint()..isAntiAlias = false;
    void fill(int left, int top, int width, int height, Color color) =>
        canvas.drawRect(
          Rect.fromLTWH(
            left.toDouble(),
            top.toDouble(),
            width.toDouble(),
            height.toDouble(),
          ),
          paint..color = color,
        );

    if (_background case final color?) {
      fill(0, 0, width, height, color.toUi());
    }
    for (final marks in [_marks, _cursorMarks]) {
      for (final (:color, :left, :top, :width, :height) in marks) {
        fill(left, top, width, height, color.toUi());
      }
    }
    if (_options.get(.overviewRulerBorder)) {
      if (context.theme.getColor(kEditorOverviewRulerBorder)?.fade(0.5).toUi()
          case final color?) {
        // In VS Code half of each line lies outside, and so it is half as strong.
        fill(0, 0, 1, height, color);
        fill(1, 0, width - 1, 1, color);
      }
    }
    canvas.restore();
  }
}
