import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../view/rendering_context.dart';
import '../../view/view_part.dart';
import '../decorations/decoration_overlay.dart';
import '../decorations/decoration_style.dart';

/// Paints the boxes of decorations that go around whole lines, with the spaces between
/// them. They are in front of the text.
class BlockDecorations(
  super.context, {
  @override required final DecorationStyle? Function(String className)? styleOf,
}) extends ViewPart with DecorationPainter {
  /// Those that begin or go on in view, each with its place in the editor.
  List<(DecorationStyle, Rect)> _boxes = const [];

  @override
  bool get hasChanged => _hasChanged;
  late bool _hasChanged;

  @override
  bool handleEvent(ViewEvent event) => switch (event) {
    ViewScrollChangedEvent(:final source) => source.scrollTopChanged,
    ViewConfigurationChangedEvent() ||
    ViewThemeChangedEvent() ||
    ViewFlushedEvent() ||
    ViewDecorationsChangedEvent() ||
    ViewZonesChangedEvent() => true,
    _ => false,
  };

  @override
  void prepareRender(RenderingContext context) {
    final before = _boxes;
    // Should this fail, nothing is left of what was there.
    _boxes = const [];
    _boxes = _findBoxes(context.viewport);
    _hasChanged = !listEquals(before, _boxes);
  }

  List<(DecorationStyle, Rect)> _findBoxes(ViewportData viewport) {
    final EditorLayoutInfo(
      :contentLeft,
      :contentWidth,
      :verticalScrollbarWidth,
    ) = context.configuration.options.get(
      .layoutInfo,
    );
    final width = contentWidth - verticalScrollbarWidth;
    final layout = context.viewLayout;
    final styles = <String, DecorationStyle?>{};
    return [
      for (final (:className, :left, :beyondRight, :top, :height)
          in layout.findBlocks(viewport.getDecorationsInViewport()))
        if (styles.putIfAbsent(className, () => findStyle(className))
            case final style?)
          (
            style,
            Rect.fromLTWH(
              contentLeft + left,
              top - layout.currentScrollTop,
              width - left + beyondRight,
              height,
            ),
          ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) => paintAll(() {
    for (final (style, box) in _boxes) {
      // Its lines lie inside, whatever the look says, as in the CSS of VS Code.
      paintStyle(canvas, style, box, keepsBox: true);
    }
  });
}
