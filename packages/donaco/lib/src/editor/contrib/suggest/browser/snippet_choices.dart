import 'dart:async';

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/glob.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../base/common/observable.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/core/position.dart';
import '../../../common/language_selector.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../snippet/browser/snippet_controller.dart';
import '../../snippet/browser/snippet_parser.dart';
import 'suggest_controller.dart';

/// Shows the options of a choice in the list when the user comes to it in a snippet. Who
/// takes one is in the next placeholder.
class SnippetChoices(
  final CodeEditor _editor,
  final SnippetController _snippets,
  final SuggestController _suggest,
) extends Disposable {
  /// As long as the user is in a choice nobody else suggests something for the text.
  final _registration = MutableDisposable<IDisposable>();

  this {
    registerDisposable(_registration);
    registerDisposable(
      autorun((reader) => _onDidChangeChoice(_snippets.choice.read(reader))),
    );
  }

  void _onDidChangeChoice(Choice? choice) {
    _registration.clear();
    if (choice == null || !_editor.hasOpenText) return;
    final provider = _ChoiceProvider(_editor, _snippets);
    final text = _editor.text;
    _registration.value = _editor.services.languageFeatures.completion.register(
      LanguageFilter(
        language: text.languageId,
        scheme: text.uri.scheme,
        pattern: GlobPattern(text.uri.fsPath),
        isExclusive: true,
      ),
      provider,
    );
    // The snippet is not there to its end yet.
    scheduleMicrotask(() {
      if (!identical(choice, _snippets.choice.get()) || !_editor.hasOpenText) {
        return;
      }
      _suggest.trigger(only: {provider}, showsAllKinds: true);
    });
  }
}

class _ChoiceProvider(
  final CodeEditor _editor,
  final SnippetController _snippets,
) with CompletionItemProviderDefaults {
  @override
  String get debugDisplayName => 'snippetChoiceCompletions';

  @override
  CompletionList? provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) {
    final choice = _snippets.choice.get();
    final range = _snippets.choiceRange;
    if (choice == null ||
        range == null ||
        !_editor.hasOpenText ||
        !identical(model, _editor.text) ||
        position != _editor.position) {
      return null;
    }
    final word = model.getValueInRange(range);
    // The one that stands there does not keep the others away.
    final isOption = choice.options.any((it) => it == word);
    return CompletionList([
      for (final (i, option) in choice.options.indexed)
        CompletionItem(
          label: option,
          kind: .value,
          insertText: option,
          sortText: 'a' * (i + 1),
          filterText: isOption ? '${word}_$option' : null,
          range: range,
          command: const Command(id: 'jumpToNextSnippetPlaceholder', title: ''),
        ),
    ]);
  }
}
