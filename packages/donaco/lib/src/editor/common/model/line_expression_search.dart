import 'dart:math';

import '../../../base/common/char_code.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/word_character_classifier.dart';
import '../model.dart';
import 'search_budget.dart';
import 'text_model_search.dart';

/// Searches many lines at once for a regular expression whose matches do not leave their
/// line.
///
/// To ask for each line takes a call of the [RegExp], and most lines have no match.
class LineExpressionSearch._(final ITextModel _model, final RegExp _regex) {
  /// About so many characters are searched at once, so that a large text is not copied
  /// as a whole.
  static const _maxPartLength = 1 << 16;

  /// For fewer lines it is not worth another expression.
  static const minLineCount = 500;

  /// Null if [regex] could find something else when it sees more than the line, or if it
  /// would take longer for [lineCount] lines.
  ///
  /// [regex] has the flag `u`, so that nothing in it has two meanings.
  static LineExpressionSearch? of(
    ITextModel model,
    RegExp regex, {
    required int lineCount,
  }) {
    final source = regex.pattern;
    final pattern = withoutLineBreaks(source);
    if (pattern == null) return null;
    final hasEdges = source.contains('^') || source.contains(r'$');
    if (pattern == source && !hasEdges) return ._(model, regex);
    // With the flag m the edges are also at these, which are in a line here.
    if (lineCount < minLineCount ||
        hasEdges && model.mightContainUnusualLineTerminators) {
      return null;
    }
    return ._(
      model,
      RegExp(
        pattern,
        caseSensitive: regex.isCaseSensitive,
        multiLine: true,
        unicode: true,
      ),
    );
  }

  /// The first [limit] matches in [range], only whole words if there are
  /// [wordSeparators].
  ///
  /// Null if one is empty. What comes after it depends on where the line ends. Null also
  /// if [range] begins or ends in the middle of a character, as the text would come with
  /// all of it, and as soon as the [budget] is over.
  List<FindMatch>? find(
    Range range,
    WordCharacterClassifier? wordSeparators, {
    required bool captureMatches,
    required int limit,
    SearchBudget? budget,
  }) {
    final partLength = budget?.partLength ?? _maxPartLength;
    final result = <FindMatch>[];
    final end = _model.getOffsetAt(range.endPosition);
    var from = range.startPosition;
    while (true) {
      final start = _model.getOffsetAt(from);
      final lineNumber = end - start <= partLength
          ? range.endLineNumber
          // Without the line that is too much, if it is not the only one.
          : max(
              from.lineNumber,
              _model.getPositionAt(start + partLength).lineNumber - 1,
            );
      final to = lineNumber == range.endLineNumber
          ? range.endPosition
          : Position(lineNumber, _model.getLineMaxColumn(lineNumber));
      final text = _model.getValueInRange(.fromPositions(from, to));
      if (text.length != _model.getOffsetAt(to) - start) return null;
      if (budget != null && !budget.allows(text)) return null;
      for (final match in _regex.allMatches(text)) {
        final Match(start: matchStart, end: matchEnd) = match;
        final length = matchEnd - matchStart;
        if (length == 0) return null;
        if (wordSeparators != null &&
            !isValidMatch(wordSeparators, text, matchStart, length)) {
          continue;
        }
        final Position(:lineNumber, :column) = _model.getPositionAt(
          start + matchStart,
        );
        result.add(
          createFindMatch(
            Range(lineNumber, column, lineNumber, column + length),
            match,
            captureMatches: captureMatches,
          ),
        );
        if (result.length >= limit) return result;
      }
      if (lineNumber == range.endLineNumber) return result;
      from = Position(lineNumber + 1, 1);
    }
  }
}

/// Changes a regular expression so that no part of it matches a line break, but so that
/// it matches the same as [pattern] in a line. `^` and `$` have to have the flag `m`.
///
/// Null if that is not known.
String? withoutLineBreaks(String pattern) {
  final result = StringBuffer();
  void addWithoutLineBreak(String part) => result
    ..write(r'(?:(?![\n\r])')
    ..write(part)
    ..write(')');

  for (var i = 0; i < pattern.length; i++) {
    switch (pattern.codeUnitAt(i)) {
      case CharCode.backslash:
        if (++i == pattern.length) return null;
        switch (pattern[i]) {
          case 's' || 'D':
            addWithoutLineBreak('\\${pattern[i]}');
          case 'p' || 'P':
            final end = pattern.indexOf('}', i);
            if (end == -1) return null;
            addWithoutLineBreak(pattern.substring(i - 1, end + 1));
            i = end;
          case final char when _isHarmlessEscape(char):
            result.write('\\$char');
          default:
            return null;
        }
      case CharCode.openSquareBracket:
        final end = _endOfClass(pattern, i);
        if (end == null) return null;
        final part = pattern.substring(i, end + 1);
        if (!_canHaveLineBreak(part)) {
          result.write(part);
        } else if (pattern.contains(r'$')) {
          // Before the end of the text a RegExp overlooks a character of two code units
          // there, as in V8. With the flag m it does not.
          return null;
        } else {
          addWithoutLineBreak(part);
        }
        i = end;
      case CharCode.openParen
          when pattern.startsWith('(?', i) &&
              !pattern.startsWith('(?:', i) &&
              !_startOfName.hasMatch(pattern.substring(i)):
        // What looks around could see another line, and the flag m can be off.
        return null;
      case CharCode.carriageReturn || CharCode.lineFeed:
        return null;
      case final char:
        result.writeCharCode(char);
    }
  }
  return result.toString();
}

/// Not `(?<=` and `(?<!`.
final _startOfName = RegExp(r'^\(\?<[^=!]');

/// Characters that stand for themselves, classes without a line break, edges of words,
/// and what a group has matched, whose number goes on behind.
bool _isHarmlessEscape(String char) =>
    r'^$\.*+?()[]{}|/dwSbBtfvk123456789'.contains(char);

/// The place of the `]` for the `[` at [start].
int? _endOfClass(String pattern, int start) {
  for (var i = start + 1; i < pattern.length; i++) {
    switch (pattern.codeUnitAt(i)) {
      case CharCode.backslash:
        i++;
      case CharCode.closeSquareBracket:
        return i;
    }
  }
  return null;
}

/// Without a negation, an escape and a control character a class begins and ends each of
/// its ranges behind the line breaks.
bool _canHaveLineBreak(String characterClass) =>
    characterClass.codeUnitAt(1) == CharCode.caret ||
    characterClass.codeUnits.any(
      (char) => char == CharCode.backslash || char < CharCode.space,
    );
