import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show mapEquals, protected;

import '../../view/rendering_context.dart';
import '../../view/view_overlay.dart';
import '../decorations/decoration_overlay.dart';
import '../decorations/decoration_style.dart';

/// Paints the signs that decorations have at the left of the numbers, such as
/// breakpoints, each in its lane.
///
/// They are above all else in the margin, also above what a zone shows there.
class GlyphMarginOverlay(
  super.context, {
  @override required final DecorationStyle? Function(String className)? styleOf,
}) extends MarginOverlay with DecorationOverlay {
  /// What each line has in its lanes, with those that paint something.
  Map<int, Map<int, DecorationStyle>> _styles = const {};

  /// Whether it had something the last time that it was painted.
  bool _hadStyles = false;

  @override
  @protected
  bool concerns(ViewEvent event) =>
      event is! ViewFocusChangedEvent &&
      (super.concerns(event) || event is ViewDecorationsChangedEvent);

  /// Whether it has something, or had it in the last picture. If not, nothing has
  /// to be painted.
  bool get hasSigns => _hadStyles || _styles.isNotEmpty;

  @override
  bool get hasChanged => super.hasChanged && hasSigns;

  @override
  bool prepareLines(RenderingContext context) {
    final before = _styles;
    _styles = {
      if (this.context.configuration.options.get(.glyphMargin))
        for (final MapEntry(key: line, value: glyphs)
            in context.viewport.findGlyphs(this.context.viewModel).entries)
          line: {
            for (final Glyph(:laneIndex, :className) in glyphs)
              laneIndex: ?findStyle(className),
          },
    }..removeWhere((_, styles) => styles.isEmpty);
    return before.length != _styles.length ||
        !_styles.entries.every((it) => mapEquals(it.value, before[it.key]));
  }

  @override
  void paint(Canvas canvas, Size size) {
    _hadStyles = _styles.isNotEmpty;
    if (_hadStyles) {
      super.paint(canvas, size);
    } else {
      forgetIcons();
    }
  }

  @override
  void paintLine(Canvas canvas, int lineNumber, Rect box) {
    final styles = _styles[lineNumber];
    if (styles == null) {
      return;
    }
    final options = context.configuration.options;
    final EditorLayoutInfo(
      :glyphMarginLeft,
      :glyphMarginWidth,
      :glyphMarginDecorationLaneCount,
    ) = options.get(
      .layoutInfo,
    );
    final width = (glyphMarginWidth / glyphMarginDecorationLaneCount)
        .roundToDouble();
    for (final MapEntry(key: laneIndex, value: style) in styles.entries) {
      paintStyle(
        canvas,
        style,
        Rect.fromLTWH(
          (glyphMarginLeft + laneIndex * options.get(.lineHeight)).toDouble(),
          box.top,
          // A lane has its own width, whatever the look says.
          width,
          box.height,
        ),
      );
    }
  }
}
