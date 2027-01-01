import 'dart:async';

import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/services/language_features.dart';
import '../../snippet/browser/snippet_parser.dart';
import 'suggest_item.dart';
import 'suggestion_sorter.dart';

/// What the providers of a text have suggested.
class Suggestions(
  /// Sorted, see [SuggestionSorter].
  final List<SuggestItem> items,
  final List<CompletionList> _lists, {

  /// Whether one of them inserts the clipboard.
  required final bool needsClipboard,
}) implements IDisposable {
  @override
  void dispose() {
    for (final list in _lists) {
      list.dispose();
    }
  }
}

/// Asks the providers of [model] what the user may want to type at [position]: those that
/// fit best, and the next ones only if they have nothing.
///
/// Null if [token] is cancelled, at once and not when the last of them has answered. An
/// error of a provider is reported and is no answer. Lists that nobody gets are disposed
/// of. Much work is done in slices.
Future<Suggestions?> provideSuggestions(
  LanguageFeatures features,
  ITextModel model,
  Position position, {
  CompletionContext context = const CompletionContext(triggerKind: .invoke),
  CancellationToken token = .none,

  /// Where snippets come, or that there are none.
  SnippetSuggestions snippets = .bottom,
  Set<CompletionItemKind> hiddenKinds = const {},
  bool showDeprecated = true,

  /// Only these are asked, unless it is empty.
  Set<ICompletionItemProvider> only = const {},

  /// What these have said before counts still.
  Map<ICompletionItemProvider, List<SuggestItem>> reused = const {},
}) async {
  if (token.isCancellationRequested) return null;
  final word = model.getWordAtPosition(position);
  final replaceRange = word == null
      ? Range.fromPositions(position)
      : Range(
          position.lineNumber,
          word.startColumn,
          position.lineNumber,
          word.endColumn,
        );
  final insertRange = replaceRange.setEndPosition(
    position.lineNumber,
    position.column,
  );

  FutureOr<CompletionList?> ask(ICompletionItemProvider provider) {
    CompletionList? report(Object error, StackTrace stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
      return null;
    }

    if (only.isNotEmpty && !only.contains(provider)) return null;
    try {
      final answer = provider.provideCompletionItems(
        model,
        position,
        context,
        token,
      );
      if (answer is! Future<CompletionList?>) return answer;
      return answer.then((list) {
        if (!token.isCancellationRequested) return list;
        list?.dispose();
        return null;
      }, onError: report);
    } catch (error, stackTrace) {
      return report(error, stackTrace);
    }
  }

  final cancelled = Completer<void>();
  final listener = token.onCancellationRequested.listen((_) {
    if (!cancelled.isCompleted) cancelled.complete();
  });
  final items = <SuggestItem>[];
  final lists = <CompletionList>[];
  var needsClipboard = false;

  /// Adds the items from the one at [next] on, until the slice is over, and returns the
  /// next one.
  int addSome(SuggestAnswer answer, int next, TimeSlices slices) {
    final completions = answer.list.suggestions;
    final length = completions.length;
    for (; next < length; next++) {
      if (next & 0xff == 0xff && slices.isOver) break;
      final completion = completions[next];
      final kind = completion.kind;
      if (hiddenKinds.contains(kind) ||
          kind == .snippet && snippets == .none ||
          !showDeprecated && completion.isDeprecated) {
        continue;
      }
      needsClipboard =
          needsClipboard ||
          completion.insertAsSnippet &&
              SnippetParser.guessNeedsClipboard(completion.insertText);
      items.add(
        SuggestItem(
          completion,
          answer,
          defaultRange: replaceRange,
          defaultInsertRange: insertRange,
        ),
      );
    }
    return next;
  }

  /// Waits for the lists of [providers], and adds them in this order. It says whether
  /// one of them has something.
  Future<bool> add(List<ICompletionItemProvider> providers) async {
    final answers = [
      for (final provider in providers)
        reused.containsKey(provider) ? null : ask(provider),
    ];
    final received = List<CompletionList?>.filled(answers.length, null);
    await Future.any([
      cancelled.future,
      Future.wait([
        for (final (i, answer) in answers.indexed)
          if (answer is Future<CompletionList?>)
            answer.then((list) {
              received[i] = list;
              if (list != null) lists.add(list);
            })
          else if (answer != null)
            Future<void>.value().then((_) {
              received[i] = answer;
              lists.add(answer);
            }),
      ]),
    ]);

    final slices = TimeSlices();
    // The snippets can come between two slices, and do not count here.
    var hasAdded = false;
    for (final (i, provider) in providers.indexed) {
      if (reused[provider] case final known?) {
        items.addAll(known);
        hasAdded |= known.isNotEmpty;
        continue;
      }
      final list = received[i];
      if (list == null) continue;
      final answer = SuggestAnswer(provider, list, position);
      var next = 0;
      while (true) {
        final before = items.length;
        next = addSome(answer, next, slices);
        hasAdded |= items.length > before;
        if (next >= list.suggestions.length) break;
        await slices.rest();
        if (token.isCancellationRequested) return false;
      }
    }
    return hasAdded;
  }

  List<SuggestItem>? sorted;
  try {
    final snippetProvider =
        snippets == .none || hiddenKinds.contains(CompletionItemKind.snippet)
        ? null
        : features.snippetCompletion;
    // Both are asked at the same time.
    final ofSnippets = snippetProvider == null ? null : add([snippetProvider]);
    for (final group in features.completion.orderedGroups(model)) {
      if (await add(group) || token.isCancellationRequested) break;
    }
    await ofSnippets;
    if (!token.isCancellationRequested) {
      final sorter = SuggestionSorter(items, snippets);
      final slices = TimeSlices();
      while (!sorter.run(slices)) {
        await slices.rest();
        if (token.isCancellationRequested) return null;
      }
      sorted = sorter.sorted;
    }
  } finally {
    listener.dispose();
    if (sorted == null) {
      for (final list in lists) {
        list.dispose();
      }
    }
  }
  return sorted == null
      ? null
      : Suggestions(sorted, lists, needsClipboard: needsClipboard);
}
