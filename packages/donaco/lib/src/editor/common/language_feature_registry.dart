import 'dart:math' as math;

import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/uri.dart';
import 'language_selector.dart';
import 'model.dart';

/// Finds the notebook of which the text at an address is a part.
typedef NotebookInfoResolver = NotebookInfo? Function(ResourceUri uri);

class _Entry<T>(final LanguageSelector selector, final T provider);

/// All on which the providers for a text and their order depend.
class _Question(
  final ResourceUri uri,
  final String languageId, {
  required final bool isSynchronized,
  required final NotebookInfo? notebook,
  required final bool recursive,
}) {
  bool isSameAs(_Question other) =>
      recursive == other.recursive &&
      isSynchronized == other.isSynchronized &&
      languageId == other.languageId &&
      uri == other.uri &&
      notebook?.type == other.notebook?.type &&
      notebook?.uri == other.notebook?.uri;
}

class _Answer<T>(final _Question question, final List<List<T>> groups) {
  final List<T> ordered = .unmodifiable(groups.expand((group) => group));
}

/// The providers of one feature, such as completion, for all languages.
class LanguageFeatureRegistry<T>([
  final NotebookInfoResolver? _notebookInfoResolver,
]) {
  /// In the order of their registration.
  final List<_Entry<T>> _entries = [];

  /// Some answers since something changed, and the one that was given last.
  final List<_Answer<T>> _answers = [];
  _Answer<T>? _lastAnswer;

  final _onDidChange = Emitter<int>();

  /// Fires the number of the providers when one was added or removed.
  Event<int> get onDidChange => _onDidChange.event;

  /// Adds [provider] until the result is disposed of.
  IDisposable register(LanguageSelector selector, T provider) {
    final entry = _Entry(selector, provider);
    _entries.add(entry);
    _didChange();

    return toDisposable(() {
      // Often one of the last
      _entries.removeAt(
        _entries.lastIndexWhere((other) => identical(other, entry)),
      );
      _didChange();
    });
  }

  void _didChange() {
    if (_lastAnswer != null) {
      _lastAnswer = null;
      _answers.clear();
    }
    _onDidChange.fire(_entries.length);
  }

  bool has(ITextModel model) => all(model).isNotEmpty;

  /// The providers for [model], in the order of [ordered].
  List<T> all(ITextModel model) => ordered(model);

  /// All providers in the order of their registration.
  List<T> allNoModel() => [for (final entry in _entries) entry.provider];

  /// The languages that the selectors name, with `*` for any.
  Set<String> get registeredLanguageIds => {
    for (final entry in _entries) ...entry.selector.languageIds,
  };

  /// The providers for [model], the one that fits best first and of equal ones
  /// the one that was registered last. Those that are built in come behind the
  /// others with the same score.
  ///
  /// Exclusive providers take the place of all others. With [recursive] they
  /// are left out instead: an exclusive provider asks so for the others.
  ///
  /// Nobody can change the list, and later registrations do not either.
  List<T> ordered(ITextModel model, {bool recursive = false}) =>
      _answerFor(model, recursive: recursive).ordered;

  /// The providers for [model] in the order of [ordered], with those of the
  /// same score in one list.
  List<List<T>> orderedGroups(ITextModel model) =>
      _answerFor(model, recursive: false).groups;

  _Answer<T> _answerFor(ITextModel model, {required bool recursive}) {
    final question = _Question(
      model.uri,
      model.languageId,
      isSynchronized: shouldSynchronizeModel(model),
      // use the uri (scheme, pattern) of the notebook info iff we have one
      // otherwise it's the model's/document's uri
      notebook: _notebookInfoResolver?.call(model.uri),
      recursive: recursive,
    );
    if (_lastAnswer case final answer?
        when answer.question.isSameAs(question)) {
      return answer;
    }
    for (final answer in _answers) {
      if (answer.question.isSameAs(question)) {
        return _lastAnswer = answer;
      }
    }
    if (_answers.length == _kKeptAnswers) {
      _answers.removeAt(0);
    }
    final answer = _Answer(question, _findGroups(question));
    _answers.add(answer);
    return _lastAnswer = answer;
  }

  List<List<T>> _findGroups(_Question question) {
    // The last registered comes first.
    final entries = _entries.reversed.toList();
    final scores = [
      for (final _Entry(:selector) in entries)
        switch (selector.score(
          question.uri,
          question.languageId,
          isSynchronized: question.isSynchronized,
          notebook: question.notebook,
        )) {
          > 0 when selector.isExclusive =>
            question.recursive ? 0 : _kExclusiveScore,
          final score => score,
        },
    ];

    final groups = <List<T>>[];
    var score = scores.fold(0, math.max);
    while (score > 0) {
      groups.add(
        .unmodifiable([
          for (final isBuiltin in const [false, true])
            for (final (index, entry) in entries.indexed)
              if (scores[index] == score &&
                  entry.selector.isBuiltin == isBuiltin)
                entry.provider,
        ]),
      );
      if (score == _kExclusiveScore) {
        break;
      }
      score = scores.where((other) => other < score).fold(0, math.max);
    }
    return .unmodifiable(groups);
  }
}

/// More than any selector gives.
const _kExclusiveScore = 1000;

/// Some more than the texts that are usually visible at the same time.
const _kKeptAnswers = 8;
