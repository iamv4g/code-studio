import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/word_distance.dart';

/// A provider that answers with [_provide].
class TestProvider(
  final ProviderResult<CompletionList> Function(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  )
  _provide, {
  @override final List<String> triggerCharacters = const [],
  final ProviderResult<CompletionItem> Function(
    CompletionItem item,
    CancellationToken token,
  )?
  resolve,
}) implements ICompletionItemProvider {
  /// One that has always the same.
  new of(List<CompletionItem> items)
    : this((_, _, _, _) => CompletionList(items));

  @override
  String get debugDisplayName => 'test';

  @override
  ProviderResult<CompletionItem> Function(
    CompletionItem item,
    CancellationToken token,
  )?
  get resolveCompletionItem => resolve;

  @override
  ProviderResult<CompletionList> provideCompletionItems(
    ITextModel model,
    Position position,
    CompletionContext context,
    CancellationToken token,
  ) => _provide(model, position, context, token);
}

SuggestItem createSuggestItem(
  String label,
  int overwriteBefore, {
  CompletionItemKind kind = .property,
  bool isIncomplete = false,
  Position position = const Position(1, 1),
  String? sortText,
  String? filterText,
  bool preselect = false,
}) {
  final range = Range(
    position.lineNumber,
    position.column - overwriteBefore,
    position.lineNumber,
    position.column,
  );
  final item = CompletionItem(
    label: label,
    kind: kind,
    insertText: label,
    sortText: sortText,
    filterText: filterText,
    preselect: preselect,
    range: range,
  );
  return SuggestItem(
    item,
    SuggestAnswer(
      TestProvider((_, _, _, _) => null),
      CompletionList([item], isIncomplete: isIncomplete),
      position,
    ),
    defaultRange: range,
    defaultInsertRange: range,
  );
}

CompletionModel createCompletionModel(
  List<SuggestItem> items,
  String leadingContent, {
  int column = 1,
  int characterCountDelta = 0,
  SnippetSuggestions snippets = .inline,
  WordDistance distance = .none,
  bool filterGraceful = true,
}) => CompletionModel(
  items,
  column: column,
  line: (
    leadingContent: leadingContent,
    characterCountDelta: characterCountDelta,
  ),
  snippetSuggestions: snippets,
  wordDistance: distance,
  filterGraceful: filterGraceful,
  matchOnWordStartOnly: true,
);

extension LabelsOfSuggestItems on Iterable<SuggestItem> {
  List<String> get labels => [for (final item in this) item.completion.label];
}
