import 'dart:typed_data';

/// Finds the words of lines, without those that are only a number.
///
/// The [definition] of most languages, and that of a language without one, is a number
/// with a point or else all up to one of some signs. Such words are found without the
/// expression, which takes several times as long.
class WordFinder(final Pattern definition) {
  final Uint8List? _ends = _endsOf(definition);

  WordsOfLine wordsIn(String line) => switch (_ends) {
    final ends? => _UsualWords(line, ends),
    null => _WordsOfExpression(definition.allMatches(line).iterator),
  };

  static final _form = RegExp(
    r'^\(-\?\\d\*\\\.\\d\\w\*\)\|\(\[\^((?:\\[^\w\s]|[^\w\s\\\]-])*)\\s\]\+\)$',
  );

  /// A one for each character of ASCII that ends a word, or null if [definition] has
  /// another form.
  static Uint8List? _endsOf(Pattern definition) {
    // `\w` of an expression with both of these flags has two letters more.
    if (definition is! RegExp ||
        definition.isUnicode && !definition.isCaseSensitive) {
      return null;
    }
    final signs = _form.firstMatch(definition.pattern)?[1];
    if (signs == null || signs.codeUnits.any((unit) => unit >= 128)) {
      return null;
    }
    final ends = Uint8List(128)..fillRange(9, 14, 1);
    ends[0x20] = 1;
    for (var i = 0; i < signs.length; i++) {
      if (signs[i] == r'\') i++;
      ends[signs.codeUnitAt(i)] = 1;
    }
    return ends;
  }
}

/// Goes from word to word. It is no iterator, which would need an object for each.
sealed class WordsOfLine() {
  /// Empty if there was only a number, or so much else that it may be time for a pause.
  String word = '';

  /// The offset of [word] in the line.
  int start = 0;

  /// Goes on, and is false at the end of the line.
  bool moveNext();
}

class _WordsOfExpression(final Iterator<Match> _matches) extends WordsOfLine {
  @override
  bool moveNext() {
    if (!_matches.moveNext()) return false;
    final match = _matches.current;
    word = match[0]!;
    // Upstream ends with such a match too.
    if (word.isEmpty) return false;
    if (isNumber(word)) word = '';
    start = match.start;
    return true;
  }
}

class _UsualWords(final String _line, final Uint8List _ends)
    extends WordsOfLine {
  static const _maxOthers = 64;

  int _end = 0;

  @override
  bool moveNext() {
    final line = _line;
    for (var others = 0; _end < line.length; others++) {
      start = _end;
      _end = _endOfNumber(line, start);
      if (_end == start) {
        while (_end < line.length && !_isEnd(_ends, line.codeUnitAt(_end))) {
          _end++;
        }
      }
      if (_end > start) {
        word = line.substring(start, _end);
        if (isNumber(word)) word = '';
        return true;
      }
      _end++;
      if (others == _maxOthers) {
        word = '';
        return true;
      }
    }
    return false;
  }

  static bool _isEnd(Uint8List ends, int unit) =>
      unit < 128 ? ends[unit] == 1 : _isSpace(unit);

  /// Whether `\s` has [unit], which is not ASCII.
  static bool _isSpace(int unit) => switch (unit) {
    0xA0 || 0x1680 || 0x2028 || 0x2029 || 0x202F || 0x205F => true,
    0x3000 || 0xFEFF => true,
    _ => unit >= 0x2000 && unit <= 0x200A,
  };

  /// Where the number with a point ends that begins at [start], or [start].
  static int _endOfNumber(String line, int start) {
    int at(int i) => i < line.length ? line.codeUnitAt(i) : 0;
    var i = start;
    if (at(i) == 0x2D) i++;
    while (_isDigit(at(i))) {
      i++;
    }
    if (at(i) != 0x2E || !_isDigit(at(i + 1))) return start;
    i += 2;
    while (_isDigit(at(i)) || _isLetter(at(i))) {
      i++;
    }
    return i;
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  static bool _isLetter(int unit) =>
      unit == 0x5F || (unit | 0x20) >= 0x61 && (unit | 0x20) <= 0x7A;
}

/// Whether JavaScript reads [word] as a number.
bool isNumber(String word) {
  // Most words begin with a letter that no number has, and most numbers have only digits.
  final first = word.codeUnitAt(0);
  if (first >= 0x3A && first < 0x80 && first != 0x49) return false;
  for (var i = 0; i < word.length; i++) {
    if (word.codeUnitAt(i) case < 0x30 || > 0x39) return _number.hasMatch(word);
  }
  return true;
}

final _number = RegExp(
  r'^\s*(?:0[xX][\da-fA-F]+|0[bB][01]+|0[oO][0-7]+|'
  r'[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?))?\s*$',
);
