import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals, protected;

import '../../../../platform/colors.dart';
import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../decorations/decoration_overlay.dart';
import '../decorations/decoration_style.dart';
import 'margin_hover.dart';

/// Paints what decorations have in the margin for a line.
abstract class _MarginDecorations(
  super.context, {
  @override required final DecorationStyle? Function(String className)? styleOf,
}) extends MarginOverlay with DecorationPainter, DecorationOverlay {
  /// For each class that a line has its look, or null if it paints nothing.
  Map<int, List<DecorationStyle?>> _styles = const {};

  /// Paints what only one of the lanes has, in its box and in front of the rest.
  void _paintMore(Canvas canvas, DecorationStyle style, Rect box) {}

  LineClasses _find(ViewportData viewport);

  /// Where it stands in the margin, and how wide it is.
  (int left, int width) _placeIn(EditorLayoutInfo layout);

  @override
  @protected
  bool concerns(ViewEvent event) =>
      event is! ViewFocusChangedEvent &&
      (super.concerns(event) || event is ViewDecorationsChangedEvent);

  @override
  bool prepareLines(RenderingContext context) {
    final before = _styles;
    final found = <String, DecorationStyle?>{};
    _styles = {
      for (final MapEntry(key: line, value: classes) in _find(
        context.viewport,
      ).entries)
        line: [
          for (final it in classes) found.putIfAbsent(it, () => findStyle(it)),
        ],
    };
    return before.length != _styles.length ||
        !_styles.entries.every((it) => listEquals(it.value, before[it.key]));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (_styles.isEmpty) {
      forgetIcons();
    } else {
      super.paint(canvas, size);
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final styles = _styles[lineNumber];
    if (styles == null) {
      return;
    }
    final options = context.configuration.options;
    final FontInfo(:pixelRatio) = options.get(.fontInfo);
    final (left, width) = _placeIn(options.get(.layoutInfo));
    for (final style in styles.nonNulls) {
      paintStyle(
        canvas,
        style,
        Rect.fromLTWH(
          left.toDouble(),
          box.top,
          style.widthOn(width.toDouble(), pixelRatio: pixelRatio),
          box.height,
        ),
      );
      _paintMore(
        canvas,
        style,
        Rect.fromLTWH(left.toDouble(), box.top, width.toDouble(), box.height),
      );
    }
  }
}

/// Paints what decorations have over the whole margin, behind the numbers.
class MarginDecorationsOverlay(super.context, {required super.styleOf})
    extends _MarginDecorations {
  @override
  LineClasses _find(ViewportData viewport) => viewport.findMarginClasses();

  @override
  (int, int) _placeIn(EditorLayoutInfo layout) => (0, layout.contentLeft);
}

/// Paints what decorations have between the number of a line and its text, such
/// as the arrows that fold lines.
class LineDecorationsOverlay(
  super.context, {
  required super.styleOf,
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,

  /// The time in milliseconds, from any start.
  required final int Function() _now,
  required final void Function() _onNeedsPaint,
}) extends _MarginDecorations {
  late final MarginHover _hover = MarginHover(
    scheduleAtNextAnimationFrame: _scheduleAtNextAnimationFrame,
    now: _now,
    onNeedsPaint: _onNeedsPaint,
  );

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  /// Whether the mouse is over the margin, where arrows are then seen that are not always
  /// there.
  set isMouseOverMargin(bool isOver) {
    if (isOver == _hover.isOver) return;
    _hover.change(
      isOver: isOver,
      isSeen: _styles.values.any(
        (styles) => styles.any(
          (it) => it != null && it.arrow != null && !it.showsArrowAlways,
        ),
      ),
    );
  }

  @override
  void _paintMore(Canvas canvas, DecorationStyle style, Rect box) {
    final arrow = style.arrow;
    if (arrow == null) return;
    final opacity = style.showsArrowAlways ? 1.0 : _hover.opacity;
    final color =
        arrow.color ?? context.theme.getColor(kEditorForeground)?.toUi();
    if (opacity == 0 || color == null) return;
    final FontInfo(:fontSize) = context.configuration.options.get(.fontInfo);
    arrow.paint(
      canvas,
      snap(box),
      fontSize: fontSize,
      color: color.withValues(alpha: color.a * opacity),
    );
  }

  @override
  LineClasses _find(ViewportData viewport) =>
      viewport.findLineDecorationClasses();

  @override
  (int, int) _placeIn(EditorLayoutInfo layout) =>
      (layout.decorationsLeft, layout.decorationsWidth);

  /// Whether a decoration is at [place], also one that paints nothing. The place
  /// is between the numbers and the text, and the view has to be prepared.
  ///
  /// [isCovered] says whether something in front of it is there in a line.
  bool contains(
    Offset place, {
    required bool Function(int lineNumber, double x) isCovered,
  }) {
    final lineNumber = _lineAt(place);
    if (lineNumber == null || isCovered(lineNumber, place.dx)) return false;
    final options = context.configuration.options;
    final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) = options.get(
      .layoutInfo,
    );
    final FontInfo(:pixelRatio) = options.get(.fontInfo);
    final width = decorationsWidth.toDouble();
    return _styles[lineNumber]!.any(
      (style) => style?.arrow != null
          ? _isOnArrow(place)
          : place.dx - decorationsLeft <
                (style?.fullWidthOn(width, pixelRatio: pixelRatio) ?? width),
    );
  }

  /// Whether an arrow is at [place], where [contains] is true, also one that is not seen.
  bool hasArrowAt(Offset place) =>
      _isOnArrow(place) &&
      (_styles[_lineAt(place)]?.any((style) => style?.arrow != null) ?? false);

  bool _isOnArrow(Offset place) {
    final options = context.configuration.options;
    final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) = options.get(
      .layoutInfo,
    );
    final FontInfo(:fontSize) = options.get(.fontInfo);
    final (start, end) = FoldingArrow.extentIn(
      decorationsWidth.toDouble(),
      fontSize: fontSize,
    );
    final x = place.dx - decorationsLeft;
    return start <= x && x < end;
  }

  /// The line at [place] if it has a decoration.
  int? _lineAt(Offset place) {
    if (_styles.isEmpty) return null;
    final viewLayout = context.viewLayout;
    final offset = viewLayout.currentScrollTop + place.dy;
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(offset);
    final y = offset - viewLayout.getVerticalOffsetForLineNumber(lineNumber);
    // It can be above the first line, or below the last one.
    return _styles.containsKey(lineNumber) &&
            0 <= y &&
            y < viewLayout.getLineHeightForLineNumber(lineNumber)
        ? lineNumber
        : null;
  }
}
