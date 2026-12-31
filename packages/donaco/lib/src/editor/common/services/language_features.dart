import '../language_feature_registry.dart';
import '../languages.dart';

/// Who tells of the text of each language what the editor does not know itself, one
/// registry for each kind of question.
class LanguageFeatures() {
  /// Asked when the user expands the selection.
  final selectionRange = LanguageFeatureRegistry<ISelectionRangeProvider>();
}
