import '../core/clamped_substring.dart';
import '../core/word_helper.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../tokens/line_tokens.dart';

/// The part of a line in one language, with the word definition of it.
typedef LineWordScope = ({int offset, String text, RegExp wordDefinition});

/// At a language boundary prefer the word on the right, then try the language
/// on the left.
WordAtPosition? getWordAtColumn(
  int column,
  int originalColumn,
  LineWordScope Function(int offset) getScope,
) {
  WordAtPosition? lookup(LineWordScope scope) {
    final word = getWordAtText(
      column,
      scope.wordDefinition,
      scope.text,
      scope.offset,
    );
    return word != null &&
            word.startColumn <= originalColumn &&
            originalColumn <= word.endColumn
        ? word
        : null;
  }

  final right = getScope(column - 1);
  return lookup(right) ??
      (right.offset > 0 && right.offset == column - 1
          ? lookup(getScope(right.offset - 1))
          : null);
}

/// The tokens of a line that are together and of one language.
class ScopedLineTokens._(
  final LineTokens _actual, {
  required final String languageId,
  required final int _firstTokenIndex,
  required final int _lastTokenIndex,
  required final int firstCharOffset,
  required final int _lastCharOffset,
}) {
  /// The tokens around [offset] in [context].
  factory atOffset(LineTokens context, int offset) {
    final tokenCount = context.count;
    final tokenIndex = context.findTokenIndexAtOffset(offset);
    final desiredLanguageId = context.getLanguageId(tokenIndex);

    var lastTokenIndex = tokenIndex;
    while (lastTokenIndex + 1 < tokenCount &&
        context.getLanguageId(lastTokenIndex + 1) == desiredLanguageId) {
      lastTokenIndex++;
    }

    var firstTokenIndex = tokenIndex;
    while (firstTokenIndex > 0 &&
        context.getLanguageId(firstTokenIndex - 1) == desiredLanguageId) {
      firstTokenIndex--;
    }

    return ._(
      context,
      languageId: desiredLanguageId,
      firstTokenIndex: firstTokenIndex,
      lastTokenIndex: lastTokenIndex + 1,
      firstCharOffset: context.getStartOffset(firstTokenIndex),
      lastCharOffset: tokenCount == 0
          ? context.textLength
          : context.getEndOffset(lastTokenIndex),
    );
  }

  ILanguageIdCodec get languageIdCodec => _actual.languageIdCodec;

  String get lineContent =>
      _actual.lineContent.clampedSubstring(firstCharOffset, _lastCharOffset);

  /// Returns this part of the line for [getWordAtColumn], with the word
  /// definition of [languageId].
  LineWordScope getWordScope(RegExp wordDefinition) => (
    offset: firstCharOffset,
    text: lineContent,
    wordDefinition: wordDefinition,
  );

  int get lineLength => _lastCharOffset - firstCharOffset;

  /// Returns the text of the whole line before [offset] in this part.
  String getActualLineContentBefore(int offset) =>
      _actual.lineContent.clampedSubstring(0, firstCharOffset + offset);

  int get tokenCount => _lastTokenIndex - _firstTokenIndex;

  int findTokenIndexAtOffset(int offset) =>
      _actual.findTokenIndexAtOffset(offset + firstCharOffset) -
      _firstTokenIndex;

  StandardTokenType getStandardTokenType(int tokenIndex) =>
      _actual.getStandardTokenType(tokenIndex + _firstTokenIndex);

  IViewLineTokens toIViewLineTokens() =>
      _actual.sliceAndInflate(firstCharOffset, _lastCharOffset, 0);
}

/// Whether brackets in such a token are only text.
bool ignoreBracketsInToken(StandardTokenType standardTokenType) =>
    standardTokenType != .other;
