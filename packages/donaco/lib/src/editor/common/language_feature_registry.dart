import 'dart:collection';

import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import '../../base/common/uri.dart';
import 'language_selector.dart';
import 'model.dart';

/// Finds the notebook of which the text at an address is a part.
typedef NotebookInfoResolver = NotebookInfo? Function(ResourceUri uri);

class _Entry<T>(final LanguageSelector selector, final T provider);

/// The question for which the providers were put in order last.
class _Candidate(
  final ResourceUri uri,
  final String languageId, {
  required final bool isSynchronized,
  required final NotebookInfo? notebook,
  required final bool recursive,
}) {
  bool hasSameAnswerAs(_Candidate other) =>
      recursive == other.recursive &&
      isSynchronized == other.isSynchronized &&
      languageId == other.languageId &&
      uri == other.uri &&
      notebook?.type == other.notebook?.type &&
      notebook?.uri == other.notebook?.uri;
}

/// The providers of one feature, such as completion, for all languages.
class LanguageFeatureRegistry<T>([
  final NotebookInfoResolver? _notebookInfoResolver,
]) {
  /// In the order of their registration.
  final List<_Entry<T>> _entries = [];

  /// The groups for [_lastCandidate].
  List<List<T>> _groups = const [];
  List<T> _ordered = const [];
  _Candidate? _lastCandidate;

  final _onDidChange = Emitter<int>();

  /// Fires the number of the providers when one was added or removed.
  Event<int> get onDidChange => _onDidChange.event;

  /// Adds [provider] until the result is disposed of.
  IDisposable register(LanguageSelector selector, T provider) {
    final entry = _Entry(selector, provider);
    _entries.add(entry);
    _didChange();

    return toDisposable(() {
      _entries.remove(entry);
      _didChange();
    });
  }

  void _didChange() {
    _lastCandidate = null;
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
  List<T> ordered(ITextModel model, {bool recursive = false}) {
    _update(model, recursive: recursive);
    return _ordered;
  }

  /// The providers for [model] in the order of [ordered], with those of the
  /// same score in one list.
  List<List<T>> orderedGroups(ITextModel model) {
    _update(model, recursive: false);
    return _groups;
  }

  void _update(ITextModel model, {required bool recursive}) {
    final candidate = _Candidate(
      model.uri,
      model.languageId,
      isSynchronized: shouldSynchronizeModel(model),
      // use the uri (scheme, pattern) of the notebook info iff we have one
      // otherwise it's the model's/document's uri
      notebook: _notebookInfoResolver?.call(model.uri),
      recursive: recursive,
    );
    if (_lastCandidate?.hasSameAnswerAs(candidate) ?? false) {
      // nothing has changed
      return;
    }

    // The scores from the highest to the lowest
    final byScore = SplayTreeMap<int, List<_Entry<T>>>((a, b) => b - a);
    for (final entry in _entries.reversed) {
      var score = entry.selector.score(
        candidate.uri,
        candidate.languageId,
        isSynchronized: candidate.isSynchronized,
        notebook: candidate.notebook,
      );
      if (score > 0 && entry.selector.isExclusive) {
        score = recursive ? 0 : _kExclusiveScore;
      }
      if (score > 0) {
        (byScore[score] ??= []).add(entry);
      }
    }
    final groups = [
      ?byScore[_kExclusiveScore],
      if (!byScore.containsKey(_kExclusiveScore)) ...byScore.values,
    ];
    _groups = .unmodifiable([
      for (final group in groups)
        List<T>.unmodifiable([
          for (final isBuiltin in const [false, true])
            for (final entry in group)
              if (entry.selector.isBuiltin == isBuiltin) entry.provider,
        ]),
    ]);
    _ordered = .unmodifiable(_groups.expand((group) => group));
    _lastCandidate = candidate;
  }
}

/// More than any selector gives.
const _kExclusiveScore = 1000;
