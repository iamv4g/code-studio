import 'letter_case.dart';

/// [pattern] with the case that [match] has: all in capitals, all small, or with the
/// first letter of [match]. It is changed word by word if both have as many words, which
/// `-` or `_` joins.
///
/// Null or an empty [match] leaves it as it is, and so does a first character without
/// case before letters of both.
String buildReplaceStringWithCasePreserved(String? match, String pattern) {
  if (match == null || match.isEmpty || pattern.isEmpty) return pattern;
  final hasHyphens = _hasSameParts(match, pattern, '-');
  if (hasHyphens != _hasSameParts(match, pattern, '_')) {
    final separator = hasHyphens ? '-' : '_';
    final matches = match.split(separator);
    final patterns = pattern.split(separator);
    return [
      for (final (i, part) in patterns.indexed)
        buildReplaceStringWithCasePreserved(matches[i], part),
    ].join(separator);
  }
  if (toUpperCase(match) == match) return toUpperCase(pattern);
  if (toLowerCase(match) == match) return toLowerCase(pattern);
  final first = _firstCharacterOf(match);
  if (toLowerCase(first) != first) {
    return _changeFirst(pattern, toUpperCase);
  }
  if (toUpperCase(first) != first) {
    return _changeFirst(pattern, toLowerCase);
  }
  return pattern;
}

bool _hasSameParts(String match, String pattern, String separator) =>
    match.contains(separator) &&
    pattern.contains(separator) &&
    match.split(separator).length == pattern.split(separator).length;

/// Both halves of a character with two.
String _firstCharacterOf(String text) => String.fromCharCode(text.runes.first);

String _changeFirst(String text, String Function(String) change) {
  final first = _firstCharacterOf(text);
  return change(first) + text.substring(first.length);
}
