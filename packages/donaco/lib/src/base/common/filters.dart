import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'char_code.dart';
import 'letter_case.dart';
import 'strings.dart';

/// How well a word fits what was typed, and which of its characters do.
@immutable
class const FuzzyMatch(
  /// The greater, the better. It can be negative.
  final int score,

  /// The places in the word, from the first to the last.
  final List<int> positions,
) {
  /// The places, with those beside each other in one range.
  List<({int start, int end})> get ranges {
    final result = <({int start, int end})>[];
    for (final position in positions) {
      if (result.isNotEmpty && result.last.end == position) {
        result.last = (start: result.last.start, end: position + 1);
      } else {
        result.add((start: position, end: position + 1));
      }
    }
    return result;
  }
}

/// What was typed, to find the words that have its characters in the same order, such as
/// `console` for `cno`.
///
/// It is made once for all words of a list. Who sorts and filters only asks for the
/// scores, and for the places ([matchIn]) in the words that are shown.
///
/// Each word is given with its lower case, which a list knows already. Only the first
/// 128 characters of both count.
class FuzzyPattern(
  final String text, {

  /// Where in [text] the characters begin that are looked for.
  final int start = 0,

  /// Whether the first character may be anywhere in a word. Otherwise it is at the
  /// beginning of the word or of one of its parts, as the `C` of `camelCase`.
  final bool firstMatchCanBeWeak = false,

  /// Whether a word that has no other characters gets more.
  final bool boostFullMatch = true,
}) {
  final String _low = toLowerCase(text);
  final int _length = math.min(text.length, maxLength);

  /// What the user may have meant: with two characters beside each other swapped.
  late final List<FuzzyPattern> _permutations = [
    if (text.length >= 3)
      for (var i = start + 1; i < math.min(7, text.length - 1); i++)
        if (text.codeUnitAt(i) != text.codeUnitAt(i + 1))
          FuzzyPattern(
            text.replaceRange(i, i + 2, text[i + 1] + text[i]),
            start: start,
            firstMatchCanBeWeak: firstMatchCanBeWeak,
            boostFullMatch: boostFullMatch,
          ),
  ];

  /// How well [word] fits, or null if it does not. [wordStart] is where in [word] the
  /// search begins.
  int? scoreOf(String word, String wordLow, {int wordStart = 0}) =>
      _score(word, wordLow, wordStart);

  /// [scoreOf] for somebody who makes mistakes: also with two characters in the wrong
  /// order, for which a word gets less.
  int? gracefulScoreOf(String word, String wordLow, {int wordStart = 0}) =>
      _bestPermutation(word, wordLow, wordStart)?.score;

  FuzzyMatch? matchIn(String word, String wordLow, {int wordStart = 0}) =>
      _match(word, wordLow, wordStart);

  FuzzyMatch? gracefulMatchIn(
    String word,
    String wordLow, {
    int wordStart = 0,
  }) {
    final best = _bestPermutation(word, wordLow, wordStart);
    if (best == null) return null;
    final match = best.pattern.matchIn(word, wordLow, wordStart: wordStart)!;
    return FuzzyMatch(best.score, match.positions);
  }

  /// The places in [word] of as much of the pattern as there is: without its first
  /// characters, if it does not fit with them. At most 12 are left out.
  FuzzyMatch anyMatchIn(String word, String wordLow, {int wordStart = 0}) {
    for (var i = start; i < math.min(13, text.length); i++) {
      final rest = FuzzyPattern(text, start: i, firstMatchCanBeWeak: true);
      if (rest.matchIn(word, wordLow, wordStart: wordStart) case final match?) {
        return match;
      }
    }
    return const FuzzyMatch(0, []);
  }

  ({FuzzyPattern pattern, int score})? _bestPermutation(
    String word,
    String wordLow,
    int wordStart,
  ) {
    var score = scoreOf(word, wordLow, wordStart: wordStart);
    var best = this;
    for (final candidate in _permutations) {
      final other = candidate.scoreOf(word, wordLow, wordStart: wordStart);
      // For what the user did not type there is less.
      if (other != null && (score == null || other - 3 > score)) {
        score = other - 3;
        best = candidate;
      }
    }
    return score == null ? null : (pattern: best, score: score);
  }

  /// Finds for each character of the pattern the first and the last place in the word
  /// that it can have, [_first] and [_last]. False if the word does not have them all.
  bool _findPlaces(String wordLow, int wordStart, int wordLength) {
    final low = _low;
    final length = _length;
    if (start >= length || length - start > wordLength - wordStart) {
      return false;
    }
    final first = _first;
    for (var i = start, at = wordStart; i < length; i++, at++) {
      final unit = low.codeUnitAt(i);
      while (at < wordLength && wordLow.codeUnitAt(at) != unit) {
        at++;
      }
      if (at == wordLength) return false;
      first[i] = at;
    }
    final last = _last;
    for (var i = length - 1, at = wordLength - 1; i >= start; i--, at--) {
      final unit = low.codeUnitAt(i);
      while (wordLow.codeUnitAt(at) != unit) {
        at--;
      }
      last[i] = at;
    }
    return true;
  }

  /// What character [i] of the pattern gives at [at] in the word, which has it there.
  /// It is less at the beginning of a gap, and [isAfterMatch] says that it is none.
  int _scoreAt(
    int i,
    int at,
    String word,
    String wordLow, {
    required int wordStart,
    required int wordLength,
    required bool isAfterMatch,
  }) {
    final isGap = _isGap(word, wordLow, at);
    var score = _baseScoreAt(i, at, word, wordLow);
    if (i == start) {
      // The characters before the first one are a gap.
      if (at > wordStart) score -= isGap ? 3 : 5;
    } else if (!isAfterMatch) {
      // A gap is better where a part of the word begins,
      if (isGap) score += 2;
    } else if (!isGap) {
      // and everywhere else it is better to go on.
      score += 1;
    }
    // As if there were a gap behind the word, or its last character would be better than
    // the others.
    if (at + 1 == wordLength) score -= isGap ? 3 : 5;
    return score;
  }

  /// More than 1 where the word or a part of it begins.
  int _baseScoreAt(int i, int at, String word, String wordLow) {
    if (at == i - start || _beginsUpperCase(word, wordLow, at)) {
      return text.codeUnitAt(i) == word.codeUnitAt(at) ? 7 : 5;
    }
    return _beginsSeparators(wordLow, at) || _isAfterSeparator(wordLow, at)
        ? 5
        : 1;
  }

  /// The score of [_match], without the way there.
  ///
  /// It only looks at the places that have the character. From one of them to the next all
  /// cells of the table of [_match] are the same.
  int? _score(String word, String wordLow, int wordStart) {
    final wordLength = math.min(word.length, maxLength);
    if (!_findPlaces(wordLow, wordStart, wordLength)) return null;

    final low = _low;
    final length = _length;
    var isStrong = firstMatchCanBeWeak;
    // The places of the character before, with the best score there, how many characters
    // match beside each other up to there, and the score behind it.
    var (above, row) = (_rowA, _rowB);
    var aboveCount = 0;
    var origin = 0;
    var score = 0;
    for (var i = start; i < length; i++) {
      final unit = low.codeUnitAt(i);
      final from = _first[i];
      final to = _last[i];
      var count = 0;
      var next = 0;
      // The two cells before [at]: score, characters beside each other, and the place of
      // the last match.
      var (score1, run1, origin1) = (0, 0, 0);
      var (score2, run2, origin2) = (0, 0, 0);
      for (var at = from; at <= to + 1; at++) {
        final isMatch = at <= to && wordLow.codeUnitAt(at) == unit;
        // Behind a cell without a match nothing changes until the next one with one.
        if (!isMatch && run1 == 0) {
          if (at > to) break;
          (score2, run2, origin2) = (score1, run1, origin1);
          continue;
        }

        // The best way that leaves this place out, and of two the one that is earlier.
        var best = score1 - (run1 > 0 ? 5 : 0);
        var bestOrigin = origin1;
        if (run1 > 0 && at > from + 1) {
          final other = score2 - (run2 > 0 ? 5 : 0);
          if (other >= best) {
            best = other;
            bestOrigin = origin2;
          }
        }
        var run = 0;
        if (isMatch) {
          var (aboveScore, aboveRun) = (0, 0);
          if (i > start) {
            while (next + 1 < aboveCount && above[(next + 1) * 4] < at) {
              next++;
            }
            final cell = next * 4;
            if (above[cell] == at - 1) {
              aboveScore = above[cell + 1];
              aboveRun = above[cell + 2];
            } else {
              aboveScore = above[cell + 3];
            }
          } else if (!isStrong) {
            isStrong = _baseScoreAt(i, at, word, wordLow) > 1;
          }
          final diagonal =
              aboveScore +
              _scoreAt(
                i,
                at,
                word,
                wordLow,
                wordStart: wordStart,
                wordLength: wordLength,
                isAfterMatch: aboveRun > 0,
              );
          if (at == from || diagonal > best) {
            best = diagonal;
            bestOrigin = at;
            run = aboveRun + 1;
          }
          final cell = count++ * 4;
          row[cell] = at;
          row[cell + 1] = row[cell + 3] = best;
          row[cell + 2] = run;
        } else {
          row[count * 4 - 1] = best;
        }
        (score2, run2, origin2) = (score1, run1, origin1);
        (score1, run1, origin1) = (best, run, bestOrigin);
        if (at < wordLength) {
          score = best;
          origin = bestOrigin;
        }
      }
      (above, row) = (row, above);
      aboveCount = count;
    }
    if (!isStrong) return null;
    if (wordLength - wordStart == length && boostFullMatch) score += 2;
    return score - (origin - wordStart + 1 - length);
  }

  FuzzyMatch? _match(String word, String wordLow, int wordStart) {
    final wordLength = math.min(word.length, maxLength);
    if (!_findPlaces(wordLow, wordStart, wordLength)) return null;

    final low = _low;
    final length = _length;
    final first = _first;
    final last = _last;
    // One row for each character of the pattern, and one column for each of the word.
    // A cell has the best way to there.
    final scores = _scores;
    final arrows = _arrows;
    final diagonals = _diagonals;
    var isStrong = firstMatchCanBeWeak;
    for (var i = start; i < length; i++) {
      final unit = low.codeUnitAt(i);
      final from = first[i];
      final to = last[i];
      final end = i + 1 < length ? last[i + 1] : wordLength;
      final row = (i - start + 1) * _width + 1 - wordStart;
      for (var at = from; at < end; at++) {
        final cell = row + at;
        final above = cell - _width - 1;

        int? diagonal;
        if (at <= to && wordLow.codeUnitAt(at) == unit) {
          isStrong |= i == start && _baseScoreAt(i, at, word, wordLow) > 1;
          final score = _scoreAt(
            i,
            at,
            word,
            wordLow,
            wordStart: wordStart,
            wordLength: wordLength,
            isAfterMatch: diagonals[above] > 0,
          );
          diagonal = score + scores[above];
        }

        int? left;
        int? leftLeft;
        if (at > from) {
          final isAfterMatch = diagonals[cell - 1] > 0;
          left = scores[cell - 1] - (isAfterMatch ? 5 : 0);
          if (at > from + 1 && isAfterMatch) {
            leftLeft = scores[cell - 2] - (diagonals[cell - 2] > 0 ? 5 : 0);
          }
        }

        // Of ways that are as good the one that is earlier in the word.
        if (leftLeft != null &&
            leftLeft >= left! &&
            (diagonal == null || leftLeft >= diagonal)) {
          scores[cell] = leftLeft;
          arrows[cell] = 2;
          diagonals[cell] = 0;
        } else if (left != null && (diagonal == null || left >= diagonal)) {
          scores[cell] = left;
          arrows[cell] = 1;
          diagonals[cell] = 0;
        } else {
          scores[cell] = diagonal!;
          arrows[cell] = 0;
          diagonals[cell] = diagonals[above] + 1;
        }
      }
    }
    if (!isStrong) return null;

    var row = length - start;
    var column = wordLength - wordStart;
    var score = scores[row * _width + column];
    if (column == length && boostFullMatch) score += 2;

    // Back on the best way. The end of it says how many characters were left out.
    final positions = List.filled(row, 0);
    var run = 0;
    while (row >= 1) {
      var matched = column;
      while (matched >= 1) {
        final arrow = arrows[row * _width + matched];
        if (arrow == 0) break;
        matched -= arrow;
      }
      // More characters beside each other, if the way back finds them.
      if (run > 1 &&
          low.codeUnitAt(start + row - 1) ==
              wordLow.codeUnitAt(wordStart + column - 1) &&
          !_isUpperCase(word, wordLow, wordStart + matched - 1) &&
          run + 1 > diagonals[row * _width + matched]) {
        matched = column;
      }
      if (row == positions.length) score -= matched - length;
      run = matched == column ? run + 1 : 1;
      row--;
      column = matched - 1;
      positions[row] = wordStart + column;
    }
    return FuzzyMatch(score, positions);
  }

  /// More of a pattern or a word does not count.
  static const maxLength = 128;
  static const _width = maxLength + 1;

  // One search is over before the next one begins, so that all have the same tables. The
  // first row and the first column stay 0.
  static final _first = Uint8List(maxLength);
  static final _rowA = Int32List(4 * maxLength);
  static final _rowB = Int32List(4 * maxLength);
  static final _last = Uint8List(maxLength);
  static final _scores = Int16List(_width * _width);

  /// How many columns to the left the way came from, 0 for a match.
  static final _arrows = Uint8List(_width * _width);

  /// How many characters beside each other match up to here.
  static final _diagonals = Uint8List(_width * _width);
}

// Where the parts of a word such as `camelCase` or `snake_case` begin.

bool _isUpperCase(String word, String low, int at) =>
    word.codeUnitAt(at) != low.codeUnitAt(at);

bool _beginsUpperCase(String word, String low, int at) =>
    _isUpperCase(word, low, at) &&
    (at == 0 || !_isUpperCase(word, low, at - 1));

bool _beginsSeparators(String low, int at) =>
    _isSeparator(low, at) && (at == 0 || !_isSeparator(low, at - 1));

bool _isAfterSeparator(String low, int at) =>
    at > 0 &&
    (_isSeparator(low, at - 1) || low.codeUnitAt(at - 1) == CharCode.tab);

/// Whether what comes before may well be left out.
bool _isGap(String word, String low, int at) =>
    _isUpperCase(word, low, at) || _isAfterSeparator(low, at);

bool _isSeparator(String low, int at) => switch (low.codeUnitAt(at)) {
  CharCode.underline ||
  CharCode.dash ||
  CharCode.period ||
  CharCode.space ||
  CharCode.slash ||
  CharCode.backslash ||
  CharCode.singleQuote ||
  CharCode.doubleQuote ||
  CharCode.colon ||
  CharCode.dollarSign ||
  CharCode.lessThan ||
  CharCode.greaterThan ||
  CharCode.openParen ||
  CharCode.closeParen ||
  CharCode.openSquareBracket ||
  CharCode.closeSquareBracket ||
  CharCode.openCurlyBrace ||
  CharCode.closeCurlyBrace => true,
  < 128 => false,
  _ => isEmojiImprecise(getNextCodePoint(low, low.length, at)),
};
