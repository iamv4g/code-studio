import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../base/common/uint.dart';
import 'editor_options.dart';

/// Where the overview ruler is, in pixels from the edges of the editor.
@immutable
class const OverviewRulerPosition({
  required final int width,
  required final int height,
  required final int top,
  required final int right,
}) {
  Object get _fields => (width, height, top, right);

  @override
  bool operator ==(Object other) =>
      other is OverviewRulerPosition && _fields == other._fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() => 'OverviewRulerPosition$_fields';
}

/// How the minimap draws the characters.
enum RenderMinimap { none, text, blocks }

/// The place and the size of the minimap.
@immutable
class const EditorMinimapLayoutInfo({
  final RenderMinimap renderMinimap = .none,
  final int minimapLeft = 0,
  final int minimapWidth = 0,

  /// Whether the minimap is as high as the editor, so that it does not scroll.
  final bool minimapHeightIsEditorHeight = false,

  /// Whether there are more lines than the minimap has pixels, so that it only
  /// shows some of them.
  final bool minimapIsSampling = false,

  /// How many pixels of the screen a character is wide.
  final int minimapScale = 1,

  /// In pixels of the screen. So are the inner sizes of the canvas.
  final double minimapLineHeight = 1,
  final int minimapCanvasInnerWidth = 0,
  final int minimapCanvasInnerHeight = 0,
  final double minimapCanvasOuterWidth = 0,
  final double minimapCanvasOuterHeight = 0,
}) {
  Object get _fields => (
    renderMinimap: renderMinimap,
    minimapLeft: minimapLeft,
    minimapWidth: minimapWidth,
    minimapHeightIsEditorHeight: minimapHeightIsEditorHeight,
    minimapIsSampling: minimapIsSampling,
    minimapScale: minimapScale,
    minimapLineHeight: minimapLineHeight,
    minimapCanvasInnerWidth: minimapCanvasInnerWidth,
    minimapCanvasInnerHeight: minimapCanvasInnerHeight,
    minimapCanvasOuterWidth: minimapCanvasOuterWidth,
    minimapCanvasOuterHeight: minimapCanvasOuterHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorMinimapLayoutInfo && _fields == other._fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() => 'EditorMinimapLayoutInfo$_fields';
}

/// The place and the size of the parts of an editor, in pixels.
@immutable
class const EditorLayoutInfo({
  /// Full editor width.
  required final int width,

  /// Full editor height.
  required final int height,

  /// Left position for the glyph margin.
  final int glyphMarginLeft = 0,
  final int glyphMarginWidth = 0,

  /// The number of decoration lanes to render in the glyph margin.
  final int glyphMarginDecorationLaneCount = 0,
  final int lineNumbersLeft = 0,
  final int lineNumbersWidth = 0,
  final int decorationsLeft = 0,
  final int decorationsWidth = 0,

  /// Left position for the content (actual text)
  final int contentLeft = 0,

  /// The width of the content (actual text)
  final int contentWidth = 0,
  final EditorMinimapLayoutInfo minimap = const EditorMinimapLayoutInfo(),

  /// The number of columns (of typical characters) fitting on a viewport line.
  final int viewportColumn = 0,

  /// Whether lines are wrapped only because the model is dominated by long
  /// lines.
  final bool isWordWrapMinified = false,

  /// Whether lines are wrapped where the viewport ends.
  final bool isViewportWrapping = false,

  /// How many columns a line may have, or -1 if it is not wrapped.
  final int wrappingColumn = -1,
  final int verticalScrollbarWidth = 0,
  final int horizontalScrollbarHeight = 0,
  final OverviewRulerPosition overviewRuler = const OverviewRulerPosition(
    width: 0,
    height: 0,
    top: 0,
    right: 0,
  ),
}) {
  /// Computes the layout from [options], of which those that are declared
  /// before it are known.
  factory compute(EnvironmentalOptions env, ComputedEditorOptions options) {
    final outerWidth = math.max(0, _toWhole(env.outerWidth));
    final outerHeight = math.max(0, _toWhole(env.outerHeight));
    final fontInfo = env.fontInfo;

    final override2 = options.get(.wordWrapOverride2);
    final override1 = override2 == .inherit
        ? options.get(.wordWrapOverride1)
        : override2;
    final EditorWordWrap wordWrap = switch (override1) {
      .inherit => options.get(.wordWrap),
      .on => .on,
      .off => .off,
    };
    final wordWrapColumn = options.get(.wordWrapColumn);

    final scrollbar = options.get(.scrollbar);
    final verticalScrollbarWidth = scrollbar.verticalScrollbarSize;

    final hasFoldingControls =
        options.get(.folding) && options.get(.showFoldingControls) != .never;
    final decorationsWidth =
        options.get(.lineDecorationsWidth).toPixels(fontInfo) +
        (hasFoldingControls ? 16 : 0);
    final lineNumbersWidth = options.get(.lineNumbers) == .off
        ? 0
        : (math.max(
                    env.lineNumbersDigitCount,
                    options.get(.lineNumbersMinChars),
                  ) *
                  fontInfo.maxDigitWidth)
              .round();
    final glyphMarginWidth = options.get(.glyphMargin)
        ? fontInfo.lineHeight * env.glyphMarginDecorationLaneCount
        : 0;
    final remainingWidth =
        outerWidth - glyphMarginWidth - lineNumbersWidth - decorationsWidth;

    // Force viewport width wrapping if model is dominated by long lines
    final isWordWrapMinified =
        options.get(.accessibilitySupport) == .enabled &&
        override1 == .inherit &&
        env.isDominatedByLongLines;
    final isViewportWrapping =
        isWordWrapMinified || wordWrap == .on || wordWrap == .bounded;

    final minimap = _MinimapInput(
      env,
      options,
      outerWidth: outerWidth,
      outerHeight: outerHeight,
      remainingWidth: remainingWidth,
      isViewportWrapping: isViewportWrapping,
    ).compute();
    // If the minimap is rendered to the left, everything moves to the right.
    final left = minimap.renderMinimap != .none && minimap.minimapLeft == 0
        ? minimap.minimapWidth
        : 0;
    final contentWidth = remainingWidth - minimap.minimapWidth;

    // (leaving 2px for the cursor to have space after the last character)
    final widthForText = contentWidth - verticalScrollbarWidth - 2;
    final characterWidth = fontInfo.typicalHalfwidthCharacterWidth;
    // A font that was not measured yet has no width. Then all columns fit.
    final viewportColumn = characterWidth == 0 && widthForText > 0
        ? kMaxSafeSmallInteger
        : math.max(1, _toWhole(widthForText / characterWidth));
    var wrappingColumn = -1;
    if (isViewportWrapping) {
      // (leaving the rightmost column for the word wrap indicator so that it
      // does not overlap the wrapped text or end up underneath the vertical
      // scrollbar)
      wrappingColumn = math.max(
        1,
        viewportColumn - (options.get(.wordWrapIndicator) ? 1 : 0),
      );
      if (wordWrap == .bounded) {
        wrappingColumn = math.min(wrappingColumn, wordWrapColumn);
      }
    } else if (wordWrap == .wordWrapColumn) {
      wrappingColumn = wordWrapColumn;
    }

    final arrowSize = scrollbar.verticalHasArrows ? scrollbar.arrowSize : 0;
    return EditorLayoutInfo(
      width: outerWidth,
      height: outerHeight,
      glyphMarginLeft: left,
      glyphMarginWidth: glyphMarginWidth,
      glyphMarginDecorationLaneCount: env.glyphMarginDecorationLaneCount,
      lineNumbersLeft: left + glyphMarginWidth,
      lineNumbersWidth: lineNumbersWidth,
      decorationsLeft: left + glyphMarginWidth + lineNumbersWidth,
      decorationsWidth: decorationsWidth,
      contentLeft: left + outerWidth - remainingWidth,
      contentWidth: contentWidth,
      minimap: minimap,
      viewportColumn: viewportColumn,
      isWordWrapMinified: isWordWrapMinified,
      isViewportWrapping: isViewportWrapping,
      wrappingColumn: wrappingColumn,
      verticalScrollbarWidth: verticalScrollbarWidth,
      horizontalScrollbarHeight: scrollbar.horizontalScrollbarSize,
      overviewRuler: OverviewRulerPosition(
        width: verticalScrollbarWidth,
        height: outerHeight - 2 * arrowSize,
        top: arrowSize,
        right: 0,
      ),
    );
  }

  Object get _fields => (
    width: width,
    height: height,
    glyphMarginLeft: glyphMarginLeft,
    glyphMarginWidth: glyphMarginWidth,
    glyphMarginDecorationLaneCount: glyphMarginDecorationLaneCount,
    lineNumbersLeft: lineNumbersLeft,
    lineNumbersWidth: lineNumbersWidth,
    decorationsLeft: decorationsLeft,
    decorationsWidth: decorationsWidth,
    contentLeft: contentLeft,
    contentWidth: contentWidth,
    minimap: minimap,
    viewportColumn: viewportColumn,
    isWordWrapMinified: isWordWrapMinified,
    isViewportWrapping: isViewportWrapping,
    wrappingColumn: wrappingColumn,
    verticalScrollbarWidth: verticalScrollbarWidth,
    horizontalScrollbarHeight: horizontalScrollbarHeight,
    overviewRuler: overviewRuler,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorLayoutInfo && _fields == other._fields;

  @override
  int get hashCode => _fields.hashCode;

  @override
  String toString() => 'EditorLayoutInfo$_fields';
}

/// The whole pixels or columns of [value]. A size without a limit, as a parent
/// in Flutter can give it, counts as 0.
int _toWhole(double value) => value.isFinite ? value.toInt() : 0;

/// What the computation of the layout remembers of the last time.
///
/// With lines that wrap at the viewport there is a loop: the number of lines
/// decides the scale of the minimap, that decides the width of the text, and
/// that the number of lines. To break it, a scale that became smaller stays.
class ComputeOptionsMemory {
  Object? _minimapKey;
  late int _maxMinimapScale;
  late int _remainingWidth;
}

/// Computes the layout of the minimap.
class _MinimapInput(
  final EnvironmentalOptions _env,
  final ComputedEditorOptions _options, {
  required final int _outerWidth,
  required final int _outerHeight,
  required final int _remainingWidth,
  required final bool _isViewportWrapping,
}) {
  /// The space between the text and the minimap.
  static const _gutterWidth = 8;

  final EditorMinimapOptions _minimap = _options.get(.minimap);
  final int _verticalScrollbarWidth = _options
      .get(.scrollbar)
      .verticalScrollbarSize;

  /// What has to be the same so that the memory counts. The number of the lines
  /// and the widths are left out on purpose.
  Object get _key => (
    _outerHeight,
    _env.fontInfo.lineHeight,
    _env.fontInfo.typicalHalfwidthCharacterWidth,
    _env.pixelRatio,
    _options.get(.scrollBeyondLastLine),
    _options.get(.padding),
    _minimap,
    _verticalScrollbarWidth,
    _isViewportWrapping,
  );

  /// How many pixels of the screen a character is wide. The option is doubled
  /// on high DPI screens, and grows with the pixel ratio in between. The
  /// tolerance keeps a ratio slightly below a whole step at that step.
  int get _configuredScale {
    final scale = _minimap.scale;
    final pixelRatio = _env.pixelRatio;
    return pixelRatio >= 2
        ? scale * 2
        : math.max(scale, _toWhole(scale * pixelRatio + 0.125));
  }

  EditorMinimapLayoutInfo compute() {
    final pixelRatio = _env.pixelRatio;
    var canvasInnerHeight = _toWhole(pixelRatio * _outerHeight);
    if (!_minimap.enabled) {
      return EditorMinimapLayoutInfo(
        minimapCanvasInnerHeight: canvasInnerHeight,
        minimapCanvasOuterHeight: _outerHeight.toDouble(),
      );
    }
    final canvasOuterHeight = canvasInnerHeight / pixelRatio;
    final charHeight = _minimap.renderCharacters ? 2 : 3;
    final configuredScale = _configuredScale;

    var heightIsEditorHeight = false;
    var isSampling = false;
    var scale = configuredScale;
    var minimapLineHeight = (charHeight * scale).toDouble();
    var widthMultiplier = 1.0;

    final lineHeight = _env.fontInfo.lineHeight;
    // Without a height of the lines nothing can fit.
    if (_minimap.size != .proportional && lineHeight > 0) {
      final viewportLineCount = _outerHeight / lineHeight;
      final padding = _options.get(.padding);
      final linesBefore = padding.top ~/ lineHeight;
      final paddingLines = padding.bottom ~/ lineHeight;
      final linesBeyond = _options.get(.scrollBeyondLastLine)
          ? math.max(paddingLines, viewportLineCount - 1)
          : paddingLines;
      final lineCount = _env.viewLineCount;
      final allLines = linesBefore + lineCount + linesBeyond;
      // How many lines have to go into one pixel
      final desiredRatio = allLines / (pixelRatio * _outerHeight);
      if (_toWhole(lineCount / desiredRatio) < lineCount) {
        heightIsEditorHeight = true;
        isSampling = true;
        scale = 1;
        minimapLineHeight = 1;
      } else {
        final memory = _env.memory;
        final usesMemory =
            memory != null &&
            _isViewportWrapping &&
            memory._minimapKey == _key &&
            _remainingWidth <= memory._remainingWidth;
        if (_minimap.size == .fill ||
            usesMemory ||
            (allLines * minimapLineHeight).ceil() > canvasInnerHeight) {
          heightIsEditorHeight = true;
          minimapLineHeight = math.min(
            lineHeight * pixelRatio,
            math.max(1, (1 / desiredRatio).floorToDouble()),
          );
          scale = math.min(
            usesMemory ? memory._maxMinimapScale : configuredScale + 1,
            math.max(1, minimapLineHeight ~/ charHeight),
          );
          // At most 2, as the scale is at most one more.
          widthMultiplier = math.max(1, scale / configuredScale);
          canvasInnerHeight =
              (math.max(viewportLineCount, allLines) * minimapLineHeight)
                  .ceil();
          memory
            ?.._minimapKey = _isViewportWrapping ? _key : null
            .._remainingWidth = _remainingWidth
            .._maxMinimapScale = scale;
        }
      }
    }

    // The minimap has as many columns as the text, whose width is what the
    // minimap leaves:
    //   width = columns * charWidth
    //   columns = (remainingWidth - width - scrollbar - 2) / typicalWidth
    final charWidth = scale / pixelRatio / widthMultiplier;
    final width = math.min(
      _toWhole(_minimap.maxColumn * charWidth),
      math.max(
            0,
            _toWhole(
              (_remainingWidth - _verticalScrollbarWidth - 2) *
                  charWidth /
                  (_env.fontInfo.typicalHalfwidthCharacterWidth + charWidth),
            ),
          ) +
          _gutterWidth,
    );
    final canvasInnerWidth = _toWhole(pixelRatio * width);
    return EditorMinimapLayoutInfo(
      renderMinimap: _minimap.renderCharacters ? .text : .blocks,
      minimapLeft: _minimap.side == .left
          ? 0
          : _outerWidth - width - _verticalScrollbarWidth,
      minimapWidth: width,
      minimapHeightIsEditorHeight: heightIsEditorHeight,
      minimapIsSampling: isSampling,
      minimapScale: scale,
      minimapLineHeight: minimapLineHeight,
      minimapCanvasInnerWidth: _toWhole(canvasInnerWidth * widthMultiplier),
      minimapCanvasInnerHeight: canvasInnerHeight,
      minimapCanvasOuterWidth: canvasInnerWidth / pixelRatio,
      minimapCanvasOuterHeight: canvasOuterHeight,
    );
  }
}
