import '../language_feature_registry.dart';
import '../languages.dart';

/// Who tells of the text of each language what the editor does not know itself, one
/// registry for each kind of question.
class LanguageFeatures() {
  /// Asked for the other places with the symbol at the cursor.
  final documentHighlight =
      LanguageFeatureRegistry<IDocumentHighlightProvider>();

  /// Asked instead of them if the option `occurrencesHighlight` is `multiFile` and other
  /// texts are open.
  final multiDocumentHighlight =
      LanguageFeatureRegistry<IMultiDocumentHighlightProvider>();

  /// Asked which lines of a text can be folded.
  final foldingRange = LanguageFeatureRegistry<IFoldingRangeProvider>();

  /// Asked when the user expands the selection.
  final selectionRange = LanguageFeatureRegistry<ISelectionRangeProvider>();
}
