// Not in upstream, whose tests of the layout are in
// editor_layout_provider_test.dart.
import 'package:donaco/src/editor/common/config/editor_layout_info.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/config/font_info.dart';
import 'package:test/test.dart';

import '../test_font_info.dart';

EnvironmentalOptions _environment({
  double outerWidth = 1000,
  double outerHeight = 100,
  FontInfo? fontInfo,
  double pixelRatio = 1,
}) => EnvironmentalOptions(
  outerWidth: outerWidth,
  outerHeight: outerHeight,
  fontInfo: fontInfo ?? createTestFontInfo(),
  emptySelectionClipboard: true,
  pixelRatio: pixelRatio,
);

ComputedEditorOptions _compute(
  EditorOptions options,
  EnvironmentalOptions environment,
) => options.validate().compute(environment);

void main() {
  test('nothing has a size before the editor has one', () {
    const layout = EditorLayoutInfo(width: 0, height: 0);
    expect([
      layout.glyphMarginLeft,
      layout.glyphMarginWidth,
      layout.glyphMarginDecorationLaneCount,
      layout.lineNumbersLeft,
      layout.lineNumbersWidth,
      layout.decorationsLeft,
      layout.decorationsWidth,
      layout.contentLeft,
      layout.contentWidth,
      layout.viewportColumn,
      layout.verticalScrollbarWidth,
      layout.horizontalScrollbarHeight,
      layout.overviewRuler.width,
      layout.overviewRuler.height,
      layout.overviewRuler.top,
      layout.overviewRuler.right,
    ], everyElement(0));
    expect(layout.isWordWrapMinified, isFalse);
    expect(layout.isViewportWrapping, isFalse);
    expect(layout.wrappingColumn, -1);

    final minimap = layout.minimap;
    expect(minimap.renderMinimap, RenderMinimap.none);
    expect(minimap.minimapHeightIsEditorHeight, isFalse);
    expect(minimap.minimapIsSampling, isFalse);
    expect((minimap.minimapScale, minimap.minimapLineHeight), (1, 1));
    expect([
      minimap.minimapLeft,
      minimap.minimapWidth,
      minimap.minimapCanvasInnerWidth,
      minimap.minimapCanvasInnerHeight,
      minimap.minimapCanvasOuterWidth,
      minimap.minimapCanvasOuterHeight,
    ], everyElement(0));
  });

  test('with a font without a width all columns fit', () {
    int wrappingColumn(EditorWordWrap wordWrap, double outerWidth) => _compute(
      EditorOptions(wordWrap: wordWrap),
      _environment(outerWidth: outerWidth, fontInfo: const FontInfo.unknown()),
    ).get(.layoutInfo).wrappingColumn;
    expect(wrappingColumn(.on, 1000), greaterThan(1000000000));
    expect(wrappingColumn(.bounded, 1000), 80);
    expect(wrappingColumn(.off, 1000), -1);
    // Without any room
    expect(wrappingColumn(.on, 0), 1);
  });

  test('a size below 0 counts as none', () {
    for (final height in [-6.0, 0.0]) {
      final EditorLayoutInfo(:width, height: actual, :minimap) = _compute(
        EditorOptions(minimap: const EditorMinimapOptions(size: .fill)),
        _environment(outerWidth: -5, outerHeight: height),
      ).get(.layoutInfo);
      expect((width, actual), (0, 0));
      expect(minimap.minimapCanvasInnerHeight, 0);
    }
  });

  test('a size without a limit counts as none', () {
    for (final size in [double.infinity, double.nan]) {
      final options = _compute(
        EditorOptions(),
        _environment(outerWidth: size, outerHeight: size),
      );
      final EditorLayoutInfo(:width, :height) = options.get(.layoutInfo);
      expect((width, height), (0, 0));
    }
  });

  test('with a font without a width the place for one pixel is enough', () {
    int viewportColumn(double outerWidth) => _compute(
      EditorOptions(
        minimap: const EditorMinimapOptions(enabled: false),
        lineNumbers: .off,
        glyphMargin: false,
        folding: false,
        lineDecorationsWidth: const .pixels(0),
        scrollbar: const EditorScrollbarOptions(verticalScrollbarSize: 10),
      ),
      _environment(outerWidth: outerWidth, fontInfo: const FontInfo.unknown()),
    ).get(.layoutInfo).viewportColumn;
    // 10 for the scrollbar and 2 for the cursor
    expect(viewportColumn(12), 1);
    expect(viewportColumn(13), greaterThan(1000000000));
  });

  test('the minimap is twice as large from a pixel ratio of 2 on', () {
    for (final (pixelRatio, scale, expected) in [
      (1.0, 2, 2),
      (1.4, 2, 2),
      (1.5, 2, 3),
      (2.0, 2, 4),
      (2.5, 2, 4),
      (3.0, 1, 2),
    ]) {
      final EditorLayoutInfo(:minimap) = _compute(
        EditorOptions(minimap: EditorMinimapOptions(scale: scale)),
        _environment(pixelRatio: pixelRatio),
      ).get(.layoutInfo);
      expect(minimap.minimapScale, expected, reason: '$pixelRatio, $scale');
    }
  });

  test('the minimap fills the editor once a line has a height', () {
    for (final (lineHeight, fills) in [(0, false), (1, true)]) {
      final EditorLayoutInfo(:minimap) = _compute(
        EditorOptions(minimap: const EditorMinimapOptions(size: .fill)),
        _environment(fontInfo: createTestFontInfo(lineHeight: lineHeight)),
      ).get(.layoutInfo);
      expect(minimap.minimapHeightIsEditorHeight, fills);
    }
  });
}
