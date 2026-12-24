import 'dart:collection';

import '../language_configuration.dart';
import 'rich_edit_brackets.dart';

/// Captures all bracket related configurations for a single language.
/// Immutable.
class LanguageBracketsConfiguration(
  final String languageId,
  LanguageConfiguration config,
) {
  this {
    final bracketPairs = _filterValidBrackets(config.brackets ?? const []);
    for (final pair in bracketPairs) {
      _addPair(pair);
    }

    // Treat colorized brackets as brackets, and mark them as colorized.
    final colorizedBracketPairs = switch (config.colorizedBracketPairs) {
      final pairs? => _filterValidBrackets(pairs),
      // If not configured: Take all brackets except `<` ... `>`
      // Many languages set < ... > as bracket pair, even though they also use
      // it as comparison operator.
      // This leads to problems when colorizing this bracket, so we exclude it if
      // not explicitly configured otherwise.
      // https://github.com/microsoft/vscode/issues/132476
      null => bracketPairs.where((pair) => pair != (open: '<', close: '>')),
    };
    for (final pair in colorizedBracketPairs) {
      final (:opening, :closing) = _addPair(pair);
      closing._openingColorizedBrackets.add(opening);
    }
  }

  final Map<String, OpeningBracketKind> _openingBrackets = {};
  final Map<String, ClosingBracketKind> _closingBrackets = {};

  ({OpeningBracketKind opening, ClosingBracketKind closing}) _addPair(
    CharacterPair pair,
  ) {
    final opening = _openingBrackets[pair.open] ??= ._(this, pair.open);
    final closing = _closingBrackets[pair.close] ??= ._(this, pair.close);
    opening._openedBrackets.add(closing);
    closing._openingBrackets.add(opening);
    return (opening: opening, closing: closing);
  }

  /// No two brackets have the same bracket text.
  Iterable<OpeningBracketKind> get openingBrackets => _openingBrackets.values;

  /// No two brackets have the same bracket text.
  Iterable<ClosingBracketKind> get closingBrackets => _closingBrackets.values;

  OpeningBracketKind? getOpeningBracketInfo(String bracketText) =>
      _openingBrackets[bracketText];

  ClosingBracketKind? getClosingBracketInfo(String bracketText) =>
      _closingBrackets[bracketText];

  BracketKind? getBracketInfo(String bracketText) =>
      getOpeningBracketInfo(bracketText) ?? getClosingBracketInfo(bracketText);

  /// A regular expression that finds any of the brackets.
  late final RegExp bracketRegExp = createBracketOrRegExp([
    ..._openingBrackets.keys,
    ..._closingBrackets.keys,
  ]);

  static List<CharacterPair> _filterValidBrackets(
    List<CharacterPair> bracketPairs,
  ) => [
    for (final pair in bracketPairs)
      if (pair.open.isNotEmpty && pair.close.isNotEmpty) pair,
  ];
}

/// A bracket of a [LanguageBracketsConfiguration].
sealed class BracketKind(
  final LanguageBracketsConfiguration _config,
  final String bracketText,
) {
  String get languageId => _config.languageId;
}

class OpeningBracketKind._(super._config, super.bracketText)
    extends BracketKind {
  final Set<ClosingBracketKind> _openedBrackets = {};

  late final Set<ClosingBracketKind> openedBrackets = UnmodifiableSetView(
    _openedBrackets,
  );
}

class ClosingBracketKind._(super._config, super.bracketText)
    extends BracketKind {
  final Set<OpeningBracketKind> _openingBrackets = {};
  final Set<OpeningBracketKind> _openingColorizedBrackets = {};

  /// Non empty set of all opening brackets this bracket closes.
  late final Set<OpeningBracketKind> openingBrackets = UnmodifiableSetView(
    _openingBrackets,
  );

  /// Checks if this bracket closes the given other bracket.
  /// If the bracket infos come from different configurations, this method will
  /// return false.
  bool closes(OpeningBracketKind other) => _openingBrackets.contains(other);

  bool closesColorized(OpeningBracketKind other) =>
      _openingColorizedBrackets.contains(other);
}
