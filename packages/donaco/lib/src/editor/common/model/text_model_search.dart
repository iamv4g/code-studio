import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart';
import '../core/range.dart';
import '../core/word_character_classifier.dart';
import '../model.dart';

FindMatch createFindMatch(
  Range range,
  RegExpMatch rawMatches, {
  required bool captureMatches,
}) => FindMatch(
  range,
  captureMatches
      ? [for (var i = 0; i <= rawMatches.groupCount; i++) rawMatches[i]]
      : null,
);

bool _leftIsWordBoundary(
  WordCharacterClassifier wordSeparators,
  String text,
  int matchStartIndex,
  int matchLength,
) {
  if (matchStartIndex == 0) {
    // Match starts at start of string
    return true;
  }

  final charBefore = text.codeUnitAt(matchStartIndex - 1);
  if (wordSeparators.get(charBefore) != .regular) {
    // The character before the match is a word separator
    return true;
  }

  if (charBefore == CharCode.carriageReturn ||
      charBefore == CharCode.lineFeed) {
    // The character before the match is line break or carriage return.
    return true;
  }

  // The first character inside the match is a word separator
  return matchLength > 0 &&
      wordSeparators.get(text.codeUnitAt(matchStartIndex)) != .regular;
}

bool _rightIsWordBoundary(
  WordCharacterClassifier wordSeparators,
  String text,
  int matchStartIndex,
  int matchLength,
) {
  final matchEndIndex = matchStartIndex + matchLength;
  if (matchEndIndex == text.length) {
    // Match ends at end of string
    return true;
  }

  final charAfter = text.codeUnitAt(matchEndIndex);
  if (wordSeparators.get(charAfter) != .regular) {
    // The character after the match is a word separator
    return true;
  }

  if (charAfter == CharCode.carriageReturn || charAfter == CharCode.lineFeed) {
    // The character after the match is line break or carriage return.
    return true;
  }

  // The last character in the match is a word separator
  return matchLength > 0 &&
      wordSeparators.get(text.codeUnitAt(matchEndIndex - 1)) != .regular;
}

/// Whether the match is a whole word of [text].
bool isValidMatch(
  WordCharacterClassifier wordSeparators,
  String text,
  int matchStartIndex,
  int matchLength,
) =>
    _leftIsWordBoundary(wordSeparators, text, matchStartIndex, matchLength) &&
    _rightIsWordBoundary(wordSeparators, text, matchStartIndex, matchLength);

/// Finds one match after the other, only whole words if there are
/// [wordSeparators].
class Searcher(
  final WordCharacterClassifier? wordSeparators,
  final RegExp _searchRegex,
) {
  /// Where the next search starts. A [RegExp] of Dart does not keep this.
  int _lastIndex = 0;
  int _prevMatchStartIndex = -1;
  int _prevMatchLength = 0;

  /// Whether a match may depend on any text before it.
  late final bool looksBehind =
      _searchRegex.pattern.contains('(?<=') ||
      _searchRegex.pattern.contains('(?<!');

  void reset(int lastIndex) {
    _lastIndex = lastIndex;
    _prevMatchStartIndex = -1;
    _prevMatchLength = 0;
  }

  /// The matches in [text] from [start] on.
  Iterable<RegExpMatch> matchesIn(String text, [int start = 0]) sync* {
    reset(start);
    for (var match = next(text); match != null; match = next(text)) {
      yield match;
    }
  }

  RegExpMatch? next(String text) {
    // Until the end of the line is reached
    while (_prevMatchStartIndex + _prevMatchLength != text.length) {
      final match = _lastIndex > text.length
          ? null
          : _searchRegex.allMatches(text, _lastIndex).firstOrNull;
      if (match == null) {
        _lastIndex = 0;
        return null;
      }
      _lastIndex = match.end;

      final matchStartIndex = match.start;
      final matchLength = match.end - matchStartIndex;
      if (matchStartIndex == _prevMatchStartIndex &&
          matchLength == _prevMatchLength) {
        if (matchLength == 0) {
          // the search result is an empty string and won't advance the index,
          // so the search would be stuck here
          // we attempt to recover from that by advancing by two if surrogate
          // pair found and by one otherwise
          _lastIndex += getNextCodePoint(text, text.length, _lastIndex) > 0xFFFF
              ? 2
              : 1;
          continue;
        }
        // Exit early if the regex matches the same range twice
        return null;
      }
      _prevMatchStartIndex = matchStartIndex;
      _prevMatchLength = matchLength;

      final wordSeparators = this.wordSeparators;
      if (wordSeparators == null ||
          isValidMatch(wordSeparators, text, matchStartIndex, matchLength)) {
        return match;
      }
    }
    return null;
  }
}
