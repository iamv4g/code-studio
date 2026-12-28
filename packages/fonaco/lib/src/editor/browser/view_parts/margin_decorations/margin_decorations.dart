import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals, protected;

import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../decorations/decoration_overlay.dart';
import '../decorations/decoration_style.dart';

/// Paints what decorations have in the margin for a line.
abstract class _MarginDecorations(
  super.context, {
  @override required final DecorationStyle? Function(String className)? styleOf,
}) extends MarginOverlay with DecorationPainter, DecorationOverlay {
  /// For each class that a line has its look, or null if it paints nothing.
  Map<int, List<DecorationStyle?>> _styles = const {};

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
class LineDecorationsOverlay(super.context, {required super.styleOf})
    extends _MarginDecorations {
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
    if (_styles.isEmpty) {
      return false;
    }
    final ViewContext(
      :viewLayout,
      configuration: IEditorConfiguration(:options),
    ) = context;
    final EditorLayoutInfo(:decorationsLeft, :decorationsWidth) = options.get(
      .layoutInfo,
    );
    final FontInfo(:pixelRatio) = options.get(.fontInfo);
    final offset = viewLayout.currentScrollTop + place.dy;
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(offset);
    final y = offset - viewLayout.getVerticalOffsetForLineNumber(lineNumber);
    if (y < 0 || y >= viewLayout.getLineHeightForLineNumber(lineNumber)) {
      // Above the first line, or below the last one
      return false;
    }
    final width = decorationsWidth.toDouble();
    return (_styles[lineNumber] ?? const <DecorationStyle?>[]).any(
          (style) =>
              place.dx - decorationsLeft <
              (style?.fullWidthOn(width, pixelRatio: pixelRatio) ?? width),
        ) &&
        !isCovered(lineNumber, place.dx);
  }
}
