import '../language_configuration.dart';

/// The pairs of a language that are closed or put around a selection while
/// typing.
class CharacterPairSupport(LanguageConfiguration config) {
  static const defaultAutocloseBeforeLanguageDefinedQuotes = ';:.,=}])> \n\t';
  static const defaultAutocloseBeforeLanguageDefinedBrackets =
      '\'"`;:.,=}])> \n\t';
  static const defaultAutocloseBeforeWhitespace = ' \n\t';

  final List<StandardAutoClosingPairConditional> autoClosingPairs = [
    if (config.autoClosingPairs case final pairs?)
      for (final pair in pairs) StandardAutoClosingPairConditional(pair)
    else
      for (final (:open, :close) in config.brackets ?? const <CharacterPair>[])
        StandardAutoClosingPairConditional(
          AutoClosingPairConditional(open: open, close: close),
        ),
    // DocComment is legacy, only partially supported
    if (config.docComment case DocComment(:final open, :final close))
      StandardAutoClosingPairConditional(
        AutoClosingPairConditional(open: open, close: close),
      ),
  ];

  List<AutoClosingPair> get surroundingPairs =>
      _surroundingPairs ?? autoClosingPairs;

  final List<AutoClosingPair>? _surroundingPairs = config.surroundingPairs;

  final String _autoCloseBeforeForQuotes =
      config.autoCloseBefore ?? defaultAutocloseBeforeLanguageDefinedQuotes;
  final String _autoCloseBeforeForBrackets =
      config.autoCloseBefore ?? defaultAutocloseBeforeLanguageDefinedBrackets;

  /// Returns the characters before which a pair is closed.
  String getAutoCloseBeforeSet({required bool forQuotes}) =>
      forQuotes ? _autoCloseBeforeForQuotes : _autoCloseBeforeForBrackets;
}
