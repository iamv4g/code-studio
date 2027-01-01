// Upstream has no tests for this. The expected values are those of its
// highlightDecorations.ts.
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/contrib/word_highlighter/browser/highlight_decorations.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  test('each kind has its mark', () {
    String? idOf(DecorationColor? color) => switch (color) {
      ThemeDecorationColor(:final color) => color.id,
      _ => null,
    };
    for (final (options, description, className, color) in [
      (
        HighlightDecorations.of(.write),
        'word-highlight-strong',
        'wordHighlightStrong',
        'editorOverviewRuler.wordHighlightStrongForeground',
      ),
      (
        HighlightDecorations.of(.text),
        'word-highlight-text',
        'wordHighlightText',
        'editorOverviewRuler.wordHighlightTextForeground',
      ),
      for (final kind in [null, DocumentHighlightKind.read])
        (
          HighlightDecorations.of(kind),
          'word-highlight',
          'wordHighlight',
          'editorOverviewRuler.wordHighlightForeground',
        ),
      (
        HighlightDecorations.forSelection(hasSymbolMarks: false),
        'selection-highlight-overview',
        'selectionHighlight',
        'editorOverviewRuler.selectionHighlightForeground',
      ),
      (
        HighlightDecorations.forSelection(hasSymbolMarks: true),
        'selection-highlight',
        'selectionHighlight',
        null,
      ),
    ]) {
      expect(options.description, description);
      expect(options.className, className);
      expect(
        options.stickiness,
        TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
      );
      expect(idOf(options.overviewRuler?.color), color);
      expect(
        options.overviewRuler?.position,
        color == null ? null : OverviewRulerLane.center,
      );
      expect(
        idOf(options.minimap?.color),
        color == null ? null : 'minimap.selectionOccurrenceHighlight',
      );
      expect(
        options.minimap?.position,
        color == null ? null : MinimapPosition.inline,
      );
    }
  });
}
