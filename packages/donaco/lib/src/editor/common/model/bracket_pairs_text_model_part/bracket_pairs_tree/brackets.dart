import '../../../languages/language_configuration_registry.dart';
import '../../../languages/supports/language_brackets_configuration.dart';
import 'ast.dart';
import 'length.dart';
import 'small_immutable_set.dart';
import 'tokenizer.dart';

/// The brackets of one language as tokens.
class BracketTokens._(final Map<String, BracketToken> _tokens) {
  /// The [denseKeyProvider] gives the opening brackets of all languages their
  /// ids.
  factory fromLanguage(
    ResolvedLanguageConfiguration configuration,
    DenseKeyProvider<String> denseKeyProvider,
  ) {
    int getId(BracketKind bracket) => denseKeyProvider.getKey(
      '${bracket.languageId}:::${bracket.bracketText}',
    );

    final tokens = <String, BracketToken>{};
    for (final bracket in configuration.bracketsNew.openingBrackets) {
      final id = getId(bracket);
      tokens[bracket.bracketText] = OpeningBracketToken(
        BracketAstNode(
          Length(0, bracket.bracketText.length),
          bracket,
          SmallImmutableSet.empty.add(id),
        ),
        bracketId: id,
      );
    }
    for (final bracket in configuration.bracketsNew.closingBrackets) {
      final ids = [
        for (final opening in bracket.openingBrackets) getId(opening),
      ];
      tokens[bracket.bracketText] = ClosingBracketToken(
        BracketAstNode(
          Length(0, bracket.bracketText.length),
          bracket,
          ids.fold(.empty, (set, id) => set.add(id)),
        ),
        bracketId: ids.first,
      );
    }
    return ._(tokens);
  }

  /// The pattern of a regular expression that finds any of the brackets, or
  /// null if there are none.
  late final String? regExpPattern = _tokens.isEmpty
      ? null
      : (_tokens.keys.toList()..sort()).reversed
            .map(_prepareBracketForRegExp)
            .join('|');

  /// A regular expression that finds any of the brackets, or null if there are
  /// none.
  late final RegExp? regExp = switch (regExpPattern) {
    final pattern? => RegExp(pattern, caseSensitive: false),
    null => null,
  };

  /// The token of the bracket [value], which [regExp] found.
  ///
  /// As upstream, there is none for a bracket whose text in the configuration
  /// has upper case letters.
  BracketToken? getToken(String value) => _tokens[value.toLowerCase()];

  /// The brackets that start with each sign of ASCII, in the order of
  /// [regExpPattern].
  ///
  /// Null if a bracket has something else than such signs. Then only [regExp]
  /// knows the borders of words and the letters in upper case.
  late final List<List<BracketToken>?>? _tokensBySign = _createTokensBySign();

  List<List<BracketToken>?>? _createTokensBySign() {
    final signs = RegExp(r'^(?:(?!\w)[!-~])+$');
    if (!_tokens.keys.every(signs.hasMatch)) {
      return null;
    }
    final result = List<List<BracketToken>?>.filled(128, null);
    for (final text in (_tokens.keys.toList()..sort()).reversed) {
      (result[text.codeUnitAt(0)] ??= []).add(_tokens[text]!);
    }
    return result;
  }

  /// Whether [getTokenAt] finds all that [regExp] finds, which is much faster.
  bool get hasOnlySigns => _tokensBySign != null;

  /// The token of the bracket in [text] that starts at [offset] and is not
  /// longer than up to [end]. Only for brackets that [hasOnlySigns].
  BracketToken? getTokenAt(String text, int offset, int end) {
    final sign = text.codeUnitAt(offset);
    final tokens = sign < 128 ? _tokensBySign![sign] : null;
    if (tokens == null) {
      return null;
    }
    for (final token in tokens) {
      final length = token.length.columnCount;
      if (length == 1 ||
          offset + length <= end &&
              text.startsWith(token.astNode.text, offset)) {
        return token;
      }
    }
    return null;
  }

  /// The text of the first closing bracket that closes one of the opening
  /// brackets with [openingBracketIds].
  String? findClosingTokenText(SmallImmutableSet openingBracketIds) {
    for (final MapEntry(key: text, value: token) in _tokens.entries) {
      if (token is ClosingBracketToken &&
          token.bracketIds.intersects(openingBracketIds)) {
        return text;
      }
    }
    return null;
  }

  bool get isEmpty => _tokens.isEmpty;
}

final _startsWithLetters = RegExp(r'^[\w ]+');
final _endsWithLetters = RegExp(r'[\w ]+$');

String _prepareBracketForRegExp(String str) => [
  // These bracket pair delimiters start or end with letters
  // see https://github.com/microsoft/vscode/issues/132162
  // https://github.com/microsoft/vscode/issues/150440
  if (_startsWithLetters.hasMatch(str)) r'\b',
  RegExp.escape(str),
  if (_endsWithLetters.hasMatch(str)) r'\b',
].join();

/// The brackets of all languages as tokens.
class LanguageAgnosticBracketTokens(
  final DenseKeyProvider<String> _denseKeyProvider,
  final ResolvedLanguageConfiguration Function(String languageId)
  _getLanguageConfiguration,
) {
  final Map<String, BracketTokens> _languageIdToBracketTokens = {};

  /// Whether the brackets of this language were asked for, so that they are
  /// out of date when its configuration changes.
  bool didLanguageChange(String languageId) =>
      _languageIdToBracketTokens.containsKey(languageId);

  BracketTokens getSingleLanguageBracketTokens(String languageId) =>
      _languageIdToBracketTokens[languageId] ??= .fromLanguage(
        _getLanguageConfiguration(languageId),
        _denseKeyProvider,
      );

  BracketToken? getToken(String value, String languageId) =>
      getSingleLanguageBracketTokens(languageId).getToken(value);
}
