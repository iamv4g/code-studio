import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../platform/configuration/common/configuration.dart';
import '../../../browser/services/editor_services.dart';
import '../../../common/core/position.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import 'text_words.dart';

/// Suggests the words of the open texts when no other provider has something.
///
/// The setting `editor.wordBasedSuggestions` says which texts: `off`, `currentDocument`,
/// `allDocuments`, or else those with the same language.
class WordSuggestions(final EditorServices _services)
    extends Disposable
    with CompletionItemProviderDefaults {
  static const _limit = 10000;

  bool _isDisposed = false;

  /// Of the texts that were asked for, as long as they are open.
  final Map<ITextModel, TextWords> _kept = {};

  @override
  String get debugDisplayName => 'wordbasedCompletions';

  @override
  Future<CompletionList?> provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) async {
    final languageId = model.languageId;
    final setting = _services.configuration.getValue(
      'editor.wordBasedSuggestions',
      ConfigurationOverrides(
        // That of a part, such as a script in a page, can have settings of its own.
        overrideIdentifier: model.getLanguageIdAtPosition(
          position.lineNumber,
          position.column,
        ),
        resource: model.uri,
      ),
    );
    if (setting == 'off') return null;
    final texts = [
      model,
      if (setting != 'currentDocument')
        for (final text in _services.texts)
          if (text != model &&
              (setting == 'allDocuments' || text.languageId == languageId))
            text,
    ];

    final definition = _services.languageConfigurations
        .getLanguageConfiguration(languageId)
        .wordDefinition;
    // That at the cursor is not its own suggestion.
    final typed = model.getWordAtPosition(position)?.word;
    final slices = TimeSlices();
    final found = <String>{};
    for (final text in texts) {
      if (text.isDisposed || text.isTooLargeForSyncing) continue;
      final words = _wordsOf(text, definition);
      await words.read(slices, token: token);
      if (token.isCancellationRequested || _isDisposed) return null;
      found.addAll(words.words);
      if (found.length > _limit) break;
    }
    found.remove(typed);

    final items = <CompletionItem>[];
    final words = found.toList(growable: false);
    final parts = inParts(words.length, (from, to) {
      for (var i = from; i < to; i++) {
        final word = words[i];
        items.add(CompletionItem(label: word, kind: .text, insertText: word));
      }
    });
    for (final _ in parts) {
      if (!slices.isOver) continue;
      await slices.rest();
      if (token.isCancellationRequested) return null;
    }
    return CompletionList(items);
  }

  TextWords _wordsOf(ITextModel text, RegExp definition) {
    if (_kept[text] case final kept? when kept.definition == definition) {
      return kept;
    }
    _forget(text);
    final words = TextWords(text, definition, limit: _limit);
    words.registerDisposable(text.onWillDispose.listen((_) => _forget(text)));
    return _kept[text] = words;
  }

  void _forget(ITextModel text) => _kept.remove(text)?.dispose();

  @override
  void dispose() {
    _isDisposed = true;
    [..._kept.keys].forEach(_forget);
    super.dispose();
  }
}
