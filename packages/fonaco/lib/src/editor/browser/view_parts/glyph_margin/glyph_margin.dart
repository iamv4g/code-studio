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

  /// Those in the lanes, which are shown by a layer of their own.
  required final GlyphMarginWidgets widgets,
}) extends MarginOverlay with DecorationPainter, DecorationOverlay {
  /// What each line has in its lanes, with those that paint something.
  Map<int, Map<int, DecorationStyle>> _styles = const {};

  /// Those that are seen, since it was prepared.
  List<GlyphWidgetInView> get widgetsInView => _widgetsInView;
  List<GlyphWidgetInView> _widgetsInView = const [];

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
    final ViewContext(:configuration, :viewModel) = this.context;
    final (
      :signs,
      widgets: widgetsInView,
    ) = configuration.options.get(.glyphMargin)
        ? context.viewport.findGlyphs(viewModel, widgets)
        : const (signs: <int, List<Glyph>>{}, widgets: <GlyphWidgetInView>[]);
    _widgetsInView = widgetsInView;
    _styles = {
      for (final MapEntry(key: line, value: glyphs) in signs.entries)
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
    for (final MapEntry(key: laneIndex, value: style) in styles.entries) {
      paintStyle(
        canvas,
        style,
        placeOf(laneIndex, top: box.top, height: box.height),
      );
    }
  }

  /// Where a sign or a widget of a line is.
  Rect placeOf(int laneIndex, {required double top, required double height}) {
    final (left, width) = _placeOf(laneIndex);
    return Rect.fromLTWH(left, top, width, height);
  }

  /// Where a lane begins and how wide it is, whatever the look of a sign says.
  (double left, double width) _placeOf(int laneIndex) {
    final options = context.configuration.options;
    final EditorLayoutInfo(
      :glyphMarginLeft,
      :glyphMarginWidth,
      :glyphMarginDecorationLaneCount,
    ) = options.get(
      .layoutInfo,
    );
    return (
      (glyphMarginLeft + laneIndex * options.get(.lineHeight)).toDouble(),
      (glyphMarginWidth / glyphMarginDecorationLaneCount).roundToDouble(),
    );
  }

  /// Whether a sign of the line covers [x]. The lines around one can go beyond its
  /// lane. The view has to be prepared.
  bool covers(int lineNumber, double x) {
    final FontInfo(:pixelRatio) = context.configuration.options.get(.fontInfo);
    return (_styles[lineNumber] ?? const {}).entries.any((it) {
      final (left, width) = _placeOf(it.key);
      final end = left + width;
      return x >= left &&
          x < end + it.value.widthOfLinesOutside(pixelRatio: pixelRatio);
    });
  }
}
