import 'package:dextmate/dextmate.dart' hide StandardTokenType;
import 'package:donaco/donaco.dart';
import 'package:donaco/tokenizer.dart';

/// Tokenizes the lines of one language with its grammar.
class TextMateTokenizationSupport({
  required final Grammar _grammar,

  /// Makes the tokens from the scopes. Another one gives other colors, but the lines
  /// that have their tokens keep them.
  required var TokenEncoder encoder,
  required final LanguageId _languageId,

  /// Is told of each language that a line has within this one, once.
  required final void Function(LanguageId languageId) _onEmbeddedLanguage,

  /// Whether there can be such a language.
  required final bool _hasEmbeddedLanguages,
  required final int _maxLineLength,
}) implements ITokenizationSupport {
  late final Set<int> _seenLanguages = {_languageId.value};

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IState getInitialState() => const _State(null);

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnsupportedError('A grammar only gives encoded tokens');

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    if (line.length >= _maxLineLength) {
      return nullTokenizeEncoded(_languageId, state);
    }
    final before = state as _State;
    final found = _grammar.tokenizeLine(line, before.line);
    final EncodedLine(:tokens, :fonts) = encoder.encode(found);
    if (_hasEmbeddedLanguages) _tellLanguages(tokens);
    final after = _State(found.state);
    return EncodedTokenizationResult(
      tokens,
      [
        for (final (:start, :end, :font) in fonts)
          FontToken(
            startIndex: start,
            endIndex: end,
            fontFamily: font.family,
            fontSizeMultiplier: font.size?.toDouble(),
            lineHeightMultiplier: font.lineHeight?.toDouble(),
          ),
      ],
      // Most lines end as they began. Then the text keeps only one of them.
      before.equals(after) ? before : after,
    );
  }

  void _tellLanguages(List<int> tokens) {
    final count = tokens.length ~/ 2;
    for (var i = 0; i < count; i++) {
      final languageId = EncodedTokenAttributes(tokens[2 * i + 1]).languageId;
      if (_seenLanguages.add(languageId)) {
        _onEmbeddedLanguage(LanguageId(languageId));
      }
    }
  }

  /// Leaves the work to the tokenizer of the text itself.
  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => null;
}

/// What a line leaves for the next one. Before the first one there is none.
class const _State(final LineState? line) implements IState {
  /// Nothing changes it.
  @override
  IState clone() => this;

  @override
  bool equals(IState other) =>
      other is _State &&
      switch ((line, other.line)) {
        (final own?, final others?) => own.equals(others),
        (final own, final others) => identical(own, others),
      };
}
