import 'strings.dart';

/// What the port needs of regular expressions beyond the SDK.
extension RegExpMatches on RegExp {
  /// Like [allMatches], but nothing is found when [start] is after the end of
  /// [text], and also right on the web for a pattern with `unicode: true` that
  /// matches an empty text: there the iterator of Dart 3.14.3 may repeat such a
  /// match without an end, or miss one.
  Iterable<RegExpMatch> matchesFrom(String text, [int start = 0]) sync* {
    while (start <= text.length) {
      // Only the first match of each iterator is safe.
      final match = allMatches(text, start).firstOrNull;
      if (match == null) {
        return;
      }
      yield match;
      start = match.end;
      if (match.start == match.end) {
        start += isUnicode && _isSurrogatePair(text, start) ? 2 : 1;
      }
    }
  }
}

bool _isSurrogatePair(String text, int index) =>
    index + 1 < text.length &&
    isHighSurrogate(text.codeUnitAt(index)) &&
    isLowSurrogate(text.codeUnitAt(index + 1));
