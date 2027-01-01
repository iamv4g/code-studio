import '../../../../base/common/cancellation.dart';
import '../../../../base/common/uri.dart';
import '../../../common/core/position.dart';
import '../../../common/core/word_helper.dart';
import '../../../common/language_selector.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';

/// Finds the word at the cursor wherever it is in the text, for a language of which
/// nobody knows more.
class const TextualHighlightProvider()
    implements IDocumentHighlightProvider, IMultiDocumentHighlightProvider {
  @override
  LanguageSelector get selector => const LanguageFilter(language: '*');

  @override
  List<DocumentHighlight>? provideDocumentHighlights(
    ITextModel model,
    Position position,
    CancellationToken token,
  ) {
    if (model.isDisposed) return null;
    final word = model.getWordAtPosition(position);
    return word == null ? const [] : _find(model, word.word);
  }

  @override
  Map<ResourceUri, List<DocumentHighlight>>? provideMultiDocumentHighlights(
    ITextModel primaryModel,
    Position position,
    List<ITextModel> otherModels,
    CancellationToken token,
  ) {
    if (primaryModel.isDisposed) return null;
    final word = primaryModel.getWordAtPosition(position);
    return {
      if (word != null)
        for (final model in [primaryModel, ...otherModels])
          if (!model.isDisposed) model.uri: _find(model, word.word),
    };
  }

  static List<DocumentHighlight> _find(ITextModel model, String word) => [
    for (final match in model.findMatches(
      word,
      isRegex: false,
      matchCase: true,
      wordSeparators: kUsualWordSeparators,
      captureMatches: false,
    ))
      DocumentHighlight(match.range, kind: .text),
  ];
}
