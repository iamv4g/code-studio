import 'dart:ui';

import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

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
  /// The blocks that begin or go on in view.
  @visibleForTesting
  List<DecorationBlock> get blocks => _blocks;
  List<DecorationBlock> _blocks = const [];

  /// Whether it had something the last time that it was painted.
  bool _hadBlocks = false;
  bool _hasMoved = true;
  bool _hasChanged = false;

  @override
  bool get hasChanged => _hasChanged && (_hadBlocks || _blocks.isNotEmpty);

  @override
  bool handleEvent(ViewEvent event) {
    switch (event) {
      case ViewScrollChangedEvent(:final source):
        return source.scrollTopChanged && (_hasMoved = true);
      case ViewConfigurationChangedEvent() ||
          ViewThemeChangedEvent() ||
          ViewFlushedEvent():
        return _hasMoved = true;
      case ViewDecorationsChangedEvent() || ViewZonesChangedEvent():
        return true;
      case _:
        return false;
    }
  }

  @override
  void prepareRender(RenderingContext context) {
    final before = _blocks;
    final hasMoved = _hasMoved;
    // Should this fail, nothing is left of what was there.
    _blocks = const [];
    _hasMoved = _hasChanged = true;
    _blocks = this.context.viewLayout.findBlocks(
      context.viewport.getDecorationsInViewport(),
    );
    _hasChanged = hasMoved || !listEquals(before, _blocks);
    _hasMoved = false;
  }

  @override
  void paint(Canvas canvas, Size size) => paintAll(() {
    _hadBlocks = _blocks.isNotEmpty;
    final EditorLayoutInfo(
      :contentLeft,
      :contentWidth,
      :verticalScrollbarWidth,
    ) = context.configuration.options.get(
      .layoutInfo,
    );
    final width = contentWidth - verticalScrollbarWidth;
    final scrollTop = context.viewLayout.currentScrollTop;
    final styles = <String, DecorationStyle?>{};
    for (final (:className, :left, :beyondRight, :top, :height) in _blocks) {
      if (styles.putIfAbsent(className, () => findStyle(className))
          case final style?) {
        paintStyle(
          canvas,
          style,
          snap(
            Rect.fromLTWH(
              contentLeft + left,
              top - scrollTop,
              width - left + beyondRight,
              height,
            ),
          ),
        );
      }
    }
  });
}
