import 'dart:math' as math;

import '../../base/common/glob.dart';
import '../../base/common/path.dart';
import '../../base/common/uri.dart';

/// Says for which texts a provider is there: a [LanguageFilter], or several of
/// them as [LanguageFilters].
sealed class const LanguageSelector() {
  /// How well this fits a text: 0 for not at all, 5 for a `*` and 10 for the
  /// language, the scheme or the pattern itself.
  ///
  /// [isSynchronized] is false for a text that only what runs in the same
  /// isolate can see, see [LanguageFilter.hasAccessToAllModels].
  int score(
    ResourceUri uri,
    String languageId, {
    required bool isSynchronized,
    NotebookInfo? notebook,
  });

  /// Whether a provider with this selector takes the place of all others where
  /// it fits.
  bool get isExclusive;

  /// Whether a provider with this selector comes behind all others with the
  /// same score.
  bool get isBuiltin;

  /// The languages that are named, with `*` for any.
  Iterable<String> get languageIds;
}

/// The texts for which all is true that is given here.
///
/// `LanguageFilter(language: 'dart')` stands for upstream's `'dart'`.
class const LanguageFilter({
  /// The id of a language, or `*` for any.
  final String? language,

  /// The scheme of the address, such as `file`, or `*` for any.
  final String? scheme,

  /// What the path of the address has to match.
  final GlobPattern? pattern,

  /// The type of the notebook of which the text is a part, or `*` for any.
  /// [scheme] and [pattern] then are about the notebook.
  final String? notebookType,

  /// Whether the provider also gets the texts that are not synchronized: those
  /// that are too large and those of simple input fields.
  final bool hasAccessToAllModels = false,
  @override final bool isExclusive = false,

  /// Whether the provider comes with the application and not from somebody who
  /// extends it.
  @override final bool isBuiltin = false,
}) extends LanguageSelector {
  @override
  int score(
    ResourceUri uri,
    String languageId, {
    required bool isSynchronized,
    NotebookInfo? notebook,
  }) {
    if (!isSynchronized && !hasAccessToAllModels) {
      return 0;
    }

    var result = 0;

    /// Whether [candidate] is [wanted]. What is not wanted always fits.
    bool fits(String? wanted, String? candidate) {
      if (wanted == null || wanted.isEmpty) {
        return true;
      }
      if (wanted == candidate) {
        result = 10;
        return true;
      }
      if (wanted == '*' && candidate != null) {
        result = math.max(result, 5);
        return true;
      }
      return false;
    }

    // selector targets a notebook -> use the notebook uri instead
    // of the "normal" document uri.
    final notebookType = this.notebookType ?? '';
    if (notebookType.isNotEmpty && notebook != null) {
      uri = notebook.uri;
    }

    if (!fits(scheme, uri.scheme) ||
        !fits(language, languageId) ||
        !fits(notebookType, notebook?.type)) {
      return 0;
    }
    return switch (pattern) {
      null || GlobPattern(base: null, pattern: '') => result,
      final pattern => _matches(pattern, uri.fsPath) ? 10 : 0,
    };
  }

  static bool _matches(GlobPattern pattern, String path) {
    final base = pattern.base;
    if (base == null) {
      return pattern.pattern == path || pattern.matches(path);
    }
    // The base is compared with a path that has the separators of the system.
    // Refs: https://github.com/microsoft/vscode/issues/99938
    final normalized = PathStyle.platform.normalize(base);
    return (normalized == base
            ? pattern
            : GlobPattern(pattern.pattern, base: normalized))
        .matches(path);
  }

  @override
  Iterable<String> get languageIds => [
    if (language case final language? when language.isNotEmpty) language,
  ];
}

/// The texts that fit one of the [filters], with the best of their scores.
class const LanguageFilters(final List<LanguageFilter> filters)
    extends LanguageSelector {
  @override
  int score(
    ResourceUri uri,
    String languageId, {
    required bool isSynchronized,
    NotebookInfo? notebook,
  }) {
    var result = 0;
    for (final filter in filters) {
      final score = filter.score(
        uri,
        languageId,
        isSynchronized: isSynchronized,
        notebook: notebook,
      );
      if (score == 10) {
        return score; // already at the highest
      }
      result = math.max(result, score);
    }
    return result;
  }

  @override
  bool get isExclusive => filters.every((filter) => filter.isExclusive);

  @override
  bool get isBuiltin => filters.any((filter) => filter.isBuiltin);

  @override
  Iterable<String> get languageIds =>
      filters.expand((filter) => filter.languageIds);
}

/// The notebook of which a text is a part.
class const NotebookInfo({
  required final ResourceUri uri,
  required final String type,
});
