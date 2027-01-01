/// The words of a line, without those that are only a number.
Iterable<({String word, int start})> wordsIn(
  String line,
  RegExp definition,
) sync* {
  for (final match in definition.allMatches(line)) {
    final word = match[0]!;
    // Upstream ends with such a match too.
    if (word.isEmpty) return;
    if (!isNumber(word)) yield (word: word, start: match.start);
  }
}

/// Whether JavaScript reads [word] as a number.
bool isNumber(String word) => _number.hasMatch(word);

final _number = RegExp(
  r'^(?:0[xX][\da-fA-F]+|0[bB][01]+|0[oO][0-7]+|'
  r'[+-]?(?:Infinity|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?))$',
);
