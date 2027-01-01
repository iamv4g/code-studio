import 'dart:async';

import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/filters.dart';
import '../../../../base/common/letter_case.dart';
import '../../../../base/common/strings.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/languages.dart';

/// What one provider has answered.
class SuggestAnswer(
  final ICompletionItemProvider provider,
  final CompletionList list,

  /// Where the cursor was when it was asked.
  final Position position,
);

/// An item of a provider, with what the list needs to find and to sort it.
class SuggestItem(
  CompletionItem completion,
  final SuggestAnswer answer, {

  /// What an item without a range replaces, and how much of that if the user inserts.
  required Range defaultRange,
  required Range defaultInsertRange,
}) {
  /// The item as the provider gave it, with more in it after [resolve].
  CompletionItem get completion => _completion;
  CompletionItem _completion = completion;

  ICompletionItemProvider get provider => answer.provider;
  Position get position => answer.position;

  /// What it replaces begins here and ends at [insertEndColumn], or at
  /// [replaceEndColumn] if the user replaces.
  final int startColumn = (completion.range ?? defaultRange).startColumn;
  final int insertEndColumn =
      (completion.insertRange ?? completion.range ?? defaultInsertRange)
          .endColumn;
  final int replaceEndColumn = (completion.range ?? defaultRange).endColumn;

  /// The label as it was when the list came. [resolve] can bring another one, and what was
  /// found stays found.
  final String label = completion.label;
  late final String labelLow;

  /// What was typed has to fit this.
  final String filterText = completion.filterText ?? completion.label;
  late final String filterLow;

  /// It is sorted by this among those that fit equally well.
  late final String sortLow;

  /// One bit for each of the characters of [filterLow], of which some share one. A word
  /// with a bit that is not there does not fit.
  late final int characters;

  /// Whether the provider made a mistake, so that it is not shown.
  late final bool isInvalid;

  this {
    labelLow = toLowerCase(label);
    filterLow = identical(filterText, label)
        ? labelLow
        : toLowerCase(filterText);
    sortLow = switch (completion.sortText) {
      null || '' => labelLow,
      final sort => identical(sort, label) ? labelLow : toLowerCase(sort),
    };
    characters = charactersOf(filterLow);

    bool isHere(Range range) =>
        range.startLineNumber == position.lineNumber &&
        range.endLineNumber == position.lineNumber;
    isInvalid =
        label.isEmpty ||
        switch (completion) {
          CompletionItem(range: null) => false,
          CompletionItem(:final range!, insertRange: null) => !isHere(range),
          CompletionItem(:final range!, :final insertRange!) =>
            !isHere(range) ||
                !isHere(insertRange) ||
                range.startColumn != insertRange.startColumn,
        };
  }

  /// How well it fits what was typed.
  int score = kNothingTyped;

  /// What was typed, null if that is nothing.
  SuggestWord? word;

  /// The characters of the label that were typed.
  List<({int start, int end})> get matches {
    final word = this.word;
    if (word == null) return const [];
    if (compareIgnoreCase(filterText, label) != 0) {
      // It was found by another text, of which the label may have a part.
      return word.pattern.anyMatchIn(label, labelLow).ranges;
    }
    return word.matchIn(filterText, filterLow)?.ranges ?? const [];
  }

  // region More about it

  _Request? _request;

  /// Whether the provider has nothing more to say.
  bool get isResolved =>
      provider.resolveCompletionItem == null || (_request?.isDone ?? false);

  /// Asks the provider for the rest, which is then in [completion].
  ///
  /// It is asked once. If all who wait have cancelled their token before it answers, it
  /// is told so, and asked again the next time, unless it answers all the same. An error
  /// is no answer.
  Future<void> resolve(CancellationToken token) async {
    final ask = provider.resolveCompletionItem;
    if (ask == null || token.isCancellationRequested) return;
    final request = _request ??= _Request();
    if (request.isDone) return;

    request.waiting++;
    final listener = token.onCancellationRequested.listen((_) {
      if (--request.waiting > 0 || request.isDone) return;
      if (identical(request, _request)) _request = null;
      request.source.cancel();
    });
    try {
      await (request.answer ??= _ask(ask, request));
    } finally {
      listener.dispose();
    }
  }

  Future<void> _ask(
    ProviderResult<CompletionItem> Function(CompletionItem, CancellationToken)
    ask,
    _Request request,
  ) async {
    try {
      final answer = await ask(_completion, request.source.token);
      if (!identical(request, _request)) {
        if (answer == null || _request != null) return;
        _request = request;
      }
      if (answer != null) _completion = answer;
    } on CancellationError {
      if (identical(request, _request)) _request = null;
      return;
    } catch (error, stackTrace) {
      onUnexpectedExternalError(error, stackTrace);
    }
    request.isDone = true;
    request.source.dispose();
  }

  // endregion
}

/// A question to a provider for the rest of an item.
class _Request() {
  final source = CancellationTokenSource();
  Future<void>? answer;

  /// How many still want to know.
  int waiting = 0;
  bool isDone = false;
}

/// The score while nothing is typed: no word has one that is as low.
const kNothingTyped = -100;

/// What was typed for the items that begin in the same column.
class SuggestWord(
  final FuzzyPattern pattern, {

  /// Whether two letters in the wrong order find what was meant.
  required final bool _isGraceful,
}) {
  /// The bits that an item needs to fit. None if the lower case is longer, as of `İ`:
  /// then not all of it counts.
  final int characters = switch (toLowerCase(pattern.text)) {
    final low when low.length == pattern.text.length => charactersOf(
      low,
      from: pattern.start,
      to: FuzzyPattern.maxLength,
    ),
    _ => 0,
  };

  int? scoreOf(String word, String wordLow) => _isGraceful
      ? pattern.gracefulScoreOf(word, wordLow)
      : pattern.scoreOf(word, wordLow);

  FuzzyMatch? matchIn(String word, String wordLow) => _isGraceful
      ? pattern.gracefulMatchIn(word, wordLow)
      : pattern.matchIn(word, wordLow);
}

/// A bit for each letter from a to z, and the other characters share the rest. Both forms
/// of the small sigma have the same.
int charactersOf(String low, {int from = 0, int? to}) {
  final end = to == null || to > low.length ? low.length : to;
  var result = 0;
  for (var i = from; i < end; i++) {
    final unit = low.codeUnitAt(i);
    result |=
        1 << (unit >= 97 && unit <= 122 ? unit - 97 : 26 + (unit >> 1) % 6);
  }
  return result;
}
