import '../../../../platform/theme/common/color_registry.dart';
import '../../../common/core/editor_color_registry.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/model/text_model.dart';

/// The marks of the other places with a symbol or with what is selected.
abstract final class HighlightDecorations {
  static ModelDecorationOptions _options(
    String description,
    String className, {
    ColorContribution? inOverviewRuler,
  }) => ModelDecorationOptions(
    description: description,
    stickiness: .neverGrowsWhenTypingAtEdges,
    className: className,
    overviewRuler: inOverviewRuler == null
        ? null
        : ModelDecorationOverviewRulerOptions(
            color: ThemeDecorationColor(inOverviewRuler),
          ),
    minimap: inOverviewRuler == null
        ? null
        : const ModelDecorationMinimapOptions(
            color: ThemeDecorationColor(kMinimapSelectionOccurrenceHighlight),
            position: .inline,
          ),
  );

  static final _write = _options(
    'word-highlight-strong',
    'wordHighlightStrong',
    inOverviewRuler: kEditorOverviewRulerWordHighlightStrongForeground,
  );
  static final _text = _options(
    'word-highlight-text',
    'wordHighlightText',
    inOverviewRuler: kEditorOverviewRulerWordHighlightTextForeground,
  );
  static final _read = _options(
    'word-highlight',
    'wordHighlight',
    inOverviewRuler: kEditorOverviewRulerWordHighlightForeground,
  );
  static final _selection = _options(
    'selection-highlight-overview',
    'selectionHighlight',
    inOverviewRuler: kOverviewRulerSelectionHighlightForeground,
  );
  static final _selectionInTextOnly = _options(
    'selection-highlight',
    'selectionHighlight',
  );

  /// The mark of a symbol. Without a [kind] it counts as read.
  static ModelDecorationOptions of(DocumentHighlightKind? kind) =>
      switch (kind) {
        .write => _write,
        .text => _text,
        .read || null => _read,
      };

  /// The mark of a place with what is selected. If the text has marks for symbols, only
  /// those are in the overview ruler.
  static ModelDecorationOptions forSelection({required bool hasSymbolMarks}) =>
      hasSymbolMarks ? _selectionInTextOnly : _selection;
}
