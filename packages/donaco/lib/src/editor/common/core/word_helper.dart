import 'dart:math' as math;

import 'package:meta/meta.dart';

const kUsualWordSeparators = '`~!@#\$%^&*()-=+[{]}\\|;:\'",.<>/?';

/// Word inside a model.
@immutable
class const WordAtPosition({
  /// The word.
  required final String word,

  /// The column where the word starts.
  required final int startColumn,

  /// The column where the word ends.
  required final int endColumn,
}) {
  @override
  bool operator ==(Object other) =>
      other is WordAtPosition &&
      word == other.word &&
      startColumn == other.startColumn &&
      endColumn == other.endColumn;

  @override
  int get hashCode => Object.hash(word, startColumn, endColumn);
}

/// Create a word definition regular expression based on default word
/// separators.
///
/// It looks like this:
/// ```txt
/// (-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\-\=\+\[\{\]\}\\\|\;\:\'\"\,\.\<\>\/\?\s]+)
/// ```
RegExp _createWordRegExp() {
  final separators = kUsualWordSeparators.split('').map((sep) => '\\$sep');
  return RegExp('(-?\\d*\\.\\d\\w*)|([^${separators.join()}\\s]+)');
}

/// catches numbers (including floating numbers) in the first group, and
/// alphanum in the second
final RegExp kDefaultWordRegExp = _createWordRegExp();

/// The limits of [getWordAtText].
class const GetWordAtTextConfig({
  /// Of a longer text only the part around the column is searched.
  final int maxLen = 1000,

  /// How much further to the left each search starts.
  final int windowSize = 15,

  /// Milliseconds after which no new search starts.
  final int timeBudget = 150,
});

/// Finds the word at [column] of a line, of which [text] is the part that
/// starts at [textOffset].
WordAtPosition? getWordAtText(
  int column,
  RegExp wordDefinition,
  String text,
  int textOffset, {
  GetWordAtTextConfig config = const GetWordAtTextConfig(),
}) {
  if (text.length > config.maxLen) {
    // don't throw strings that long at the regexp
    // but use a sub-string in which a word must occur
    var start = column - config.maxLen ~/ 2;
    if (start < 0) {
      start = 0;
    } else {
      textOffset += start;
    }
    text = text.substring(
      math.min(start, text.length),
      (column + config.maxLen ~/ 2).clamp(0, text.length),
    );
    return getWordAtText(
      column,
      wordDefinition,
      text,
      textOffset,
      config: config,
    );
  }

  final watch = Stopwatch()..start();
  final pos = column - 1 - textOffset;

  var prevRegexIndex = -1;
  RegExpMatch? match;

  for (var i = 1; ; i++) {
    // check time budget
    if (watch.elapsedMilliseconds >= config.timeBudget) {
      break;
    }

    // reset the index at which the regexp should start matching, also know
    // where it should stop so that subsequent search don't repeat previous
    // searches
    final regexIndex = pos - config.windowSize * i;
    final thisMatch = _findRegexMatchEnclosingPosition(
      wordDefinition,
      text,
      startPos: math.max(0, regexIndex),
      pos: pos,
      stopPos: prevRegexIndex,
    );

    if (thisMatch == null && match != null) {
      // stop: we have something
      break;
    }

    match = thisMatch;

    // stop: searched at start
    if (regexIndex <= 0) {
      break;
    }
    prevRegexIndex = regexIndex;
  }

  if (match == null) {
    return null;
  }
  return WordAtPosition(
    word: match[0]!,
    startColumn: textOffset + 1 + match.start,
    endColumn: textOffset + 1 + match.end,
  );
}

RegExpMatch? _findRegexMatchEnclosingPosition(
  RegExp wordDefinition,
  String text, {
  required int startPos,
  required int pos,
  required int stopPos,
}) {
  if (startPos > text.length) {
    return null;
  }
  for (final match in wordDefinition.allMatches(text, startPos)) {
    if (match.start <= pos && match.end >= pos) {
      return match;
    } else if (stopPos > 0 && match.start > stopPos) {
      return null;
    }
  }
  return null;
}
