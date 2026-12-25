// Upstream: src/vs/editor/test/browser/config/editorLayoutProvider.test.ts
import 'dart:math' as math;

import 'package:donaco/src/editor/common/config/editor_layout_info.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:test/test.dart';

import '../../../../base/test/common/utils.dart';
import '../../common/test_font_info.dart';

/// Computes a layout. The defaults are those of the first tests.
EditorLayoutInfo computeLayoutInfo({
  required int outerWidth,
  required int outerHeight,
  bool showGlyphMargin = false,
  int lineHeight = 16,
  required bool showLineNumbers,
  required int lineNumbersMinChars,
  required int lineNumbersDigitCount,
  int? maxLineNumber,
  int lineDecorationsWidth = 10,
  required double typicalHalfwidthCharacterWidth,
  required double maxDigitWidth,
  required int verticalScrollbarWidth,
  required bool verticalScrollbarHasArrows,
  required int scrollbarArrowSize,
  required int horizontalScrollbarHeight,
  bool minimap = false,
  MinimapSide minimapSide = .right,
  bool minimapRenderCharacters = true,
  int minimapMaxColumn = 150,
  MinimapSize minimapSize = .proportional,
  int minimapScale = 1,
  double pixelRatio = 1,
  EditorWordWrap wordWrap = .off,
  int wordWrapColumn = 80,
  bool wordWrapIndicator = false,
}) {
  final fontInfo = createTestFontInfo(
    lineHeight: lineHeight,
    typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
    maxDigitWidth: maxDigitWidth,
  );
  return EditorOptions(
        glyphMargin: showGlyphMargin,
        lineNumbersMinChars: lineNumbersMinChars,
        lineDecorationsWidth: .pixels(lineDecorationsWidth),
        folding: false,
        minimap: EditorMinimapOptions(
          enabled: minimap,
          size: minimapSize,
          side: minimapSide,
          renderCharacters: minimapRenderCharacters,
          maxColumn: minimapMaxColumn,
          scale: minimapScale,
        ),
        // Upstream has no value for it in these tests, which counts as false.
        scrollBeyondLastLine: false,
        scrollbar: EditorScrollbarOptions(
          arrowSize: scrollbarArrowSize,
          verticalHasArrows: verticalScrollbarHasArrows,
          horizontalScrollbarSize: horizontalScrollbarHeight,
          verticalScrollbarSize: verticalScrollbarWidth,
        ),
        lineNumbers: showLineNumbers ? .on : .off,
        wordWrap: wordWrap,
        wordWrapColumn: wordWrapColumn,
        wordWrapIndicator: wordWrapIndicator,
      )
      .validate()
      .compute(
        EnvironmentalOptions(
          outerWidth: outerWidth.toDouble(),
          outerHeight: outerHeight.toDouble(),
          fontInfo: fontInfo,
          emptySelectionClipboard: true,
          pixelRatio: pixelRatio,
          viewLineCount:
              maxLineNumber ?? math.pow(10, lineNumbersDigitCount).toInt() - 1,
          lineNumbersDigitCount: lineNumbersDigitCount,
        ),
      )
      .get(.layoutInfo);
}

/// The layout of the first tests, which have no minimap.
EditorLayoutInfo createLayoutWithoutMinimap({
  required int width,
  required int height,
  required int lineNumbersWidth,
  required int decorationsLeft,
  required int contentLeft,
  required int contentWidth,
  required int minimapHeight,
  required int viewportColumn,
  required int verticalScrollbarWidth,
  required int horizontalScrollbarHeight,
  required OverviewRulerPosition overviewRuler,
}) => EditorLayoutInfo(
  width: width,
  height: height,
  glyphMarginDecorationLaneCount: 1,
  lineNumbersWidth: lineNumbersWidth,
  decorationsLeft: decorationsLeft,
  decorationsWidth: 10,
  contentLeft: contentLeft,
  contentWidth: contentWidth,
  minimap: EditorMinimapLayoutInfo(
    minimapCanvasInnerHeight: minimapHeight,
    minimapCanvasOuterHeight: minimapHeight.toDouble(),
  ),
  viewportColumn: viewportColumn,
  verticalScrollbarWidth: verticalScrollbarWidth,
  horizontalScrollbarHeight: horizontalScrollbarHeight,
  overviewRuler: overviewRuler,
);

EditorLayoutInfo computeLayoutWithMinimap({
  required int lineNumbersDigitCount,
  int? maxLineNumber,
  required MinimapSide minimapSide,
  MinimapSize minimapSize = .proportional,
  int minimapScale = 1,
  required double pixelRatio,
}) => computeLayoutInfo(
  outerWidth: 1000,
  outerHeight: 800,
  showLineNumbers: false,
  lineNumbersMinChars: 0,
  lineNumbersDigitCount: lineNumbersDigitCount,
  maxLineNumber: maxLineNumber,
  typicalHalfwidthCharacterWidth: 10,
  maxDigitWidth: 10,
  verticalScrollbarWidth: 0,
  horizontalScrollbarHeight: 0,
  scrollbarArrowSize: 0,
  verticalScrollbarHasArrows: false,
  minimap: true,
  minimapSide: minimapSide,
  minimapSize: minimapSize,
  minimapScale: minimapScale,
  pixelRatio: pixelRatio,
);

EditorLayoutInfo createLayoutWithMinimap({
  required int glyphMarginLeft,
  required int lineNumbersLeft,
  required int decorationsLeft,
  required int contentLeft,
  required int contentWidth,
  required EditorMinimapLayoutInfo minimap,
  required int viewportColumn,
}) => EditorLayoutInfo(
  width: 1000,
  height: 800,
  glyphMarginLeft: glyphMarginLeft,
  glyphMarginDecorationLaneCount: 1,
  lineNumbersLeft: lineNumbersLeft,
  decorationsLeft: decorationsLeft,
  decorationsWidth: 10,
  contentLeft: contentLeft,
  contentWidth: contentWidth,
  minimap: minimap,
  viewportColumn: viewportColumn,
  overviewRuler: const OverviewRulerPosition(
    top: 0,
    width: 0,
    height: 800,
    right: 0,
  ),
);

void main() {
  group('Editor ViewLayout - EditorLayoutProvider', () {
    ensureNoDisposablesAreLeakedInTestSuite();

    test('EditorLayoutProvider 1', () {
      expect(
        computeLayoutInfo(
          outerWidth: 1000,
          outerHeight: 800,
          showLineNumbers: false,
          lineNumbersMinChars: 0,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 1000,
          height: 800,
          lineNumbersWidth: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 990,
          minimapHeight: 800,
          viewportColumn: 98,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 800,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 1.1', () {
      expect(
        computeLayoutInfo(
          outerWidth: 1000,
          outerHeight: 800,
          showLineNumbers: false,
          lineNumbersMinChars: 0,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 11,
          horizontalScrollbarHeight: 12,
          scrollbarArrowSize: 13,
          verticalScrollbarHasArrows: true,
        ),
        createLayoutWithoutMinimap(
          width: 1000,
          height: 800,
          lineNumbersWidth: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 990,
          minimapHeight: 800,
          viewportColumn: 97,
          verticalScrollbarWidth: 11,
          horizontalScrollbarHeight: 12,
          overviewRuler: const OverviewRulerPosition(
            top: 13,
            width: 11,
            height: 774,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 2', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 800,
          showLineNumbers: false,
          lineNumbersMinChars: 0,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 800,
          lineNumbersWidth: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 890,
          minimapHeight: 800,
          viewportColumn: 88,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 800,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 3', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: false,
          lineNumbersMinChars: 0,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 890,
          minimapHeight: 900,
          viewportColumn: 88,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 4', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: false,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 890,
          minimapHeight: 900,
          viewportColumn: 88,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 5', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 50,
          decorationsLeft: 50,
          contentLeft: 60,
          contentWidth: 840,
          minimapHeight: 900,
          viewportColumn: 83,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 6', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 5,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 50,
          decorationsLeft: 50,
          contentLeft: 60,
          contentWidth: 840,
          minimapHeight: 900,
          viewportColumn: 83,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 7', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 60,
          decorationsLeft: 60,
          contentLeft: 70,
          contentWidth: 830,
          minimapHeight: 900,
          viewportColumn: 82,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 8', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
          typicalHalfwidthCharacterWidth: 5,
          maxDigitWidth: 5,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 30,
          decorationsLeft: 30,
          contentLeft: 40,
          contentWidth: 860,
          minimapHeight: 900,
          viewportColumn: 171,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 8 - rounds floats', () {
      expect(
        computeLayoutInfo(
          outerWidth: 900,
          outerHeight: 900,
          showLineNumbers: true,
          lineNumbersMinChars: 5,
          lineNumbersDigitCount: 6,
          typicalHalfwidthCharacterWidth: 5.05,
          maxDigitWidth: 5.05,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          scrollbarArrowSize: 0,
          verticalScrollbarHasArrows: false,
        ),
        createLayoutWithoutMinimap(
          width: 900,
          height: 900,
          lineNumbersWidth: 30,
          decorationsLeft: 30,
          contentLeft: 40,
          contentWidth: 860,
          minimapHeight: 900,
          viewportColumn: 169,
          verticalScrollbarWidth: 0,
          horizontalScrollbarHeight: 0,
          overviewRuler: const OverviewRulerPosition(
            top: 0,
            width: 0,
            height: 900,
            right: 0,
          ),
        ),
      );
    });

    test('EditorLayoutProvider 9 - render minimap', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 1,
          minimapSide: .right,
          pixelRatio: 1,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 893,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 903,
            minimapWidth: 97,
            minimapHeightIsEditorHeight: false,
            minimapIsSampling: false,
            minimapScale: 1,
            minimapLineHeight: 2,
            minimapCanvasInnerWidth: 97,
            minimapCanvasInnerHeight: 800,
            minimapCanvasOuterWidth: 97,
          ),
          viewportColumn: 89,
        ),
      );
    });

    test('EditorLayoutProvider 9 - render minimap with pixelRatio = 2', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 1,
          minimapSide: .right,
          pixelRatio: 2,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 893,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 903,
            minimapWidth: 97,
            minimapHeightIsEditorHeight: false,
            minimapIsSampling: false,
            minimapScale: 2,
            minimapLineHeight: 4,
            minimapCanvasInnerWidth: 194,
            minimapCanvasInnerHeight: 1600,
            minimapCanvasOuterWidth: 97,
          ),
          viewportColumn: 89,
        ),
      );
    });

    test('EditorLayoutProvider 9 - render minimap with pixelRatio = 4', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 1,
          minimapSide: .right,
          pixelRatio: 4,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 935,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 945,
            minimapWidth: 55,
            minimapHeightIsEditorHeight: false,
            minimapIsSampling: false,
            minimapScale: 2,
            minimapLineHeight: 4,
            minimapCanvasInnerWidth: 220,
            minimapCanvasInnerHeight: 3200,
            minimapCanvasOuterWidth: 55,
          ),
          viewportColumn: 93,
        ),
      );
    });

    test('EditorLayoutProvider 10 - render minimap to left', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 1,
          minimapSide: .left,
          pixelRatio: 4,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 55,
          lineNumbersLeft: 55,
          decorationsLeft: 55,
          contentLeft: 65,
          contentWidth: 935,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 0,
            minimapWidth: 55,
            minimapHeightIsEditorHeight: false,
            minimapIsSampling: false,
            minimapScale: 2,
            minimapLineHeight: 4,
            minimapCanvasInnerWidth: 220,
            minimapCanvasInnerHeight: 3200,
            minimapCanvasOuterWidth: 55,
          ),
          viewportColumn: 93,
        ),
      );
    });

    test('EditorLayoutProvider 11 - minimap mode cover without sampling', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 3,
          maxLineNumber: 120,
          minimapSide: .right,
          minimapSize: .fill,
          pixelRatio: 2,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 893,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 903,
            minimapWidth: 97,
            minimapHeightIsEditorHeight: true,
            minimapIsSampling: false,
            minimapScale: 3,
            minimapLineHeight: 13,
            minimapCanvasInnerWidth: 291,
            minimapCanvasInnerHeight: 1560,
            minimapCanvasOuterWidth: 97,
          ),
          viewportColumn: 89,
        ),
      );
    });

    test('EditorLayoutProvider 12 - minimap mode cover with sampling', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 4,
          maxLineNumber: 2500,
          minimapSide: .right,
          minimapSize: .fill,
          pixelRatio: 2,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 935,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 945,
            minimapWidth: 55,
            minimapHeightIsEditorHeight: true,
            minimapIsSampling: true,
            minimapScale: 1,
            minimapLineHeight: 1,
            minimapCanvasInnerWidth: 110,
            minimapCanvasInnerHeight: 1600,
            minimapCanvasOuterWidth: 55,
          ),
          viewportColumn: 93,
        ),
      );
    });

    test('EditorLayoutProvider 13 - minimap mode contain without sampling', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 3,
          maxLineNumber: 120,
          minimapSide: .right,
          minimapSize: .fit,
          pixelRatio: 2,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 893,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 903,
            minimapWidth: 97,
            minimapHeightIsEditorHeight: false,
            minimapIsSampling: false,
            minimapScale: 2,
            minimapLineHeight: 4,
            minimapCanvasInnerWidth: 194,
            minimapCanvasInnerHeight: 1600,
            minimapCanvasOuterWidth: 97,
          ),
          viewportColumn: 89,
        ),
      );
    });

    test('EditorLayoutProvider 14 - minimap mode contain with sampling', () {
      expect(
        computeLayoutWithMinimap(
          lineNumbersDigitCount: 4,
          maxLineNumber: 2500,
          minimapSide: .right,
          minimapSize: .fit,
          pixelRatio: 2,
        ),
        createLayoutWithMinimap(
          glyphMarginLeft: 0,
          lineNumbersLeft: 0,
          decorationsLeft: 0,
          contentLeft: 10,
          contentWidth: 935,
          minimap: const EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapCanvasOuterHeight: 800,
            minimapLeft: 945,
            minimapWidth: 55,
            minimapHeightIsEditorHeight: true,
            minimapIsSampling: true,
            minimapScale: 1,
            minimapLineHeight: 1,
            minimapCanvasInnerWidth: 110,
            minimapCanvasInnerHeight: 1600,
            minimapCanvasOuterWidth: 55,
          ),
          viewportColumn: 93,
        ),
      );
    });

    test('issue #236999: the minimap scale does not jump when the pixel ratio crosses 2', () {
      final actual = [
        for (final minimapScale in [1, 2, 3])
          [
            for (final pixelRatio in [
              1.0,
              1.25,
              1.5,
              1.75,
              1.96,
              1.9999998,
              2.0,
              2.5,
            ])
              computeLayoutWithMinimap(
                lineNumbersDigitCount: 1,
                minimapSide: .right,
                minimapScale: minimapScale,
                pixelRatio: pixelRatio,
              ).minimap.minimapScale,
          ],
      ];
      expect(actual, [
        [1, 1, 1, 1, 2, 2, 2, 2],
        [2, 2, 3, 3, 4, 4, 4, 4],
        [3, 3, 4, 5, 6, 6, 6, 6],
      ]);
    });

    test('issue #31312: When wrapping, leave 2px for the cursor', () {
      expect(
        computeLayoutInfo(
          outerWidth: 1201,
          outerHeight: 422,
          showGlyphMargin: true,
          lineHeight: 30,
          showLineNumbers: true,
          lineNumbersMinChars: 3,
          lineNumbersDigitCount: 1,
          lineDecorationsWidth: 26,
          typicalHalfwidthCharacterWidth: 12.04296875,
          maxDigitWidth: 12.04296875,
          verticalScrollbarWidth: 14,
          horizontalScrollbarHeight: 10,
          scrollbarArrowSize: 11,
          verticalScrollbarHasArrows: false,
          minimap: true,
          minimapMaxColumn: 120,
          pixelRatio: 2,
        ),
        const EditorLayoutInfo(
          width: 1201,
          height: 422,
          glyphMarginWidth: 30,
          glyphMarginDecorationLaneCount: 1,
          lineNumbersLeft: 30,
          lineNumbersWidth: 36,
          decorationsLeft: 66,
          decorationsWidth: 26,
          contentLeft: 92,
          contentWidth: 1018,
          minimap: EditorMinimapLayoutInfo(
            renderMinimap: .text,
            minimapLeft: 1096,
            minimapWidth: 91,
            minimapScale: 2,
            minimapLineHeight: 4,
            minimapCanvasInnerWidth: 182,
            minimapCanvasInnerHeight: 844,
            minimapCanvasOuterWidth: 91,
            minimapCanvasOuterHeight: 422,
          ),
          viewportColumn: 83,
          verticalScrollbarWidth: 14,
          horizontalScrollbarHeight: 10,
          overviewRuler: OverviewRulerPosition(
            top: 0,
            width: 14,
            height: 422,
            right: 0,
          ),
        ),
      );
    });

    test('leaves the rightmost column for the word wrap indicator when wrapping to the viewport', () {
      // 990px of content at 10px per character hold 98 columns once the 2px
      // kept free for the cursor are taken off. The indicator occupies the
      // rightmost column, so wrapped text needs to stop one column earlier
      // rather than overlap the glyph.
      (int viewportColumn, int wrappingColumn) wrappingOf(
        EditorWordWrap wordWrap, {
        required bool hasIndicator,
        int wordWrapColumn = 40,
      }) {
        final layoutInfo = computeLayoutInfo(
          outerWidth: 1000,
          outerHeight: 800,
          showLineNumbers: false,
          lineNumbersMinChars: 0,
          lineNumbersDigitCount: 1,
          typicalHalfwidthCharacterWidth: 10,
          maxDigitWidth: 10,
          verticalScrollbarWidth: 0,
          verticalScrollbarHasArrows: false,
          scrollbarArrowSize: 0,
          horizontalScrollbarHeight: 0,
          wordWrap: wordWrap,
          wordWrapColumn: wordWrapColumn,
          wordWrapIndicator: hasIndicator,
        );
        // `viewportColumn` keeps describing how many columns the viewport
        // holds, so that the minimap, which is sized from the same width, is
        // unaffected by the indicator.
        return (layoutInfo.viewportColumn, layoutInfo.wrappingColumn);
      }

      expect(wrappingOf(.off, hasIndicator: true), (98, -1));
      expect(wrappingOf(.on, hasIndicator: false), (98, 98));
      expect(wrappingOf(.on, hasIndicator: true), (98, 97));
      // Both bound the wrapping column well below the viewport, so there already
      // is spare width for the glyph to land in.
      expect(wrappingOf(.bounded, hasIndicator: false), (98, 40));
      expect(wrappingOf(.bounded, hasIndicator: true), (98, 40));
      expect(wrappingOf(.wordWrapColumn, hasIndicator: true), (98, 40));
      expect(
        wrappingOf(.wordWrapColumn, hasIndicator: true, wordWrapColumn: 120),
        (98, 120),
      );
    });
  });
}
