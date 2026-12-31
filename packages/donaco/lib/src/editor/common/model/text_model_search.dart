import 'package:collection/collection.dart';

import '../../../base/common/char_code.dart';
import '../../../base/common/platform.dart';
import '../../../base/common/strings.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/word_character_classifier.dart';
import '../model.dart';
import 'line_expression_search.dart';
import 'search_budget.dart';

/// How many matches a search backward over several lines looks at, divided by
/// 10.
const _kLimitFindCount = 999;

/// What a user searches for.
class const SearchParams(
  final String searchString, {
  required final bool isRegex,
  required final bool matchCase,

  /// The characters that separate words, to find only whole words. Null or
  /// empty finds parts of words too.
  required final String? wordSeparators,
}) {
  /// Returns null if there is nothing to search for, or if [searchString] is
  /// not a valid regular expression.
  SearchData? parseSearchRequest() {
    if (searchString.isEmpty) {
      return null;
    }

    // Try to create a RegExp out of the params
    final multiline = isRegex
        ? isMultilineRegexSource(searchString)
        : searchString.contains('\n');

    final RegExp regex;
    try {
      regex = createRegExp(
        searchString,
        isRegex: isRegex,
        matchCase: matchCase,
        multiline: multiline,
        unicode: true,
      );
    } on FormatException {
      return null;
    }

    final canUseSimpleSearch =
        !isRegex &&
        !multiline &&
        (matchCase || !_hasCase.hasMatch(searchString));

    return SearchData(regex, switch (wordSeparators) {
      final separators? when separators.isNotEmpty => .forSeparators(
        separators,
        const [],
      ),
      _ => null,
    }, canUseSimpleSearch ? searchString : null);
  }
}

/// A character for which casing makes a difference.
///
/// Not `toLowerCase` and `toUpperCase`, which leave out many letters on the VM
/// that a [RegExp] knows.
final _hasCase = RegExp(r'\p{Changes_When_Casemapped}', unicode: true);

/// Whether a match of the regular expression [searchString] can go over the end
/// of a line.
bool isMultilineRegexSource(String searchString) {
  for (var i = 0; i < searchString.length; i++) {
    final chCode = searchString.codeUnitAt(i);

    if (chCode == CharCode.lineFeed) {
      return true;
    }

    if (chCode == CharCode.backslash) {
      // move to next char
      i++;

      if (i >= searchString.length) {
        // string ends with a \
        break;
      }

      final nextChCode = searchString.codeUnitAt(i);
      if (nextChCode == CharCode.lowerN ||
          nextChCode == CharCode.lowerR ||
          nextChCode == CharCode.upperW) {
        return true;
      }
    }
  }

  return false;
}

FindMatch createFindMatch(
  Range range,
  Match rawMatches, {
  required bool captureMatches,
}) => FindMatch(
  range,
  captureMatches
      ? [for (var i = 0; i <= rawMatches.groupCount; i++) rawMatches[i]]
      : null,
);

/// The places of the `\n` in a text.
class _LineFeedCounter(String text) {
  final List<int> _lineFeedsOffsets = [
    for (var i = text.indexOf('\n'); i != -1; i = text.indexOf('\n', i + 1)) i,
  ];

  int findLineFeedCountBeforeOffset(int offset) {
    var min = 0;
    var max = _lineFeedsOffsets.length;
    while (min < max) {
      final mid = (min + max) ~/ 2;
      if (_lineFeedsOffsets[mid] < offset) {
        min = mid + 1;
      } else {
        max = mid;
      }
    }
    return min;
  }
}

/// Searches in the lines of [_model].
///
/// The ranges and positions it is given have to be in the text.
class const TextModelSearch(final ITextModel _model) {
  /// Finds the first [limitResultCount] matches in [searchRange].
  List<FindMatch> findMatches(
    SearchParams searchParams,
    Range searchRange, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) {
      return [];
    }

    return searchData.regex.isMultiLine
        ? _findMatchesMultiline(
            searchRange,
            Searcher(searchData.wordSeparators, searchData.regex),
            captureMatches: captureMatches,
            limitResultCount: limitResultCount,
          )
        : _findMatchesLineByLine(
            searchRange,
            searchData,
            captureMatches: captureMatches,
            limitResultCount: limitResultCount,
          );
  }

  /// Finds the first [limitResultCount] matches of an expression in each of [ranges],
  /// or returns null if that takes longer than [timeLimit], or could.
  List<FindMatch>? findMatchesInTime(
    SearchParams searchParams,
    List<Range> ranges, {
    required bool captureMatches,
    required int limitResultCount,
    required Duration timeLimit,
  }) {
    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) return [];
    final budget = SearchBudget.of(
      searchParams.searchString,
      matchCase: searchParams.matchCase,
      limit: timeLimit,
    );
    if (budget == null) return null;
    final result = <FindMatch>[];
    for (final range in ranges) {
      if (searchData.regex.isMultiLine) {
        if (!budget.allowsLength(_model.getValueLengthInRange(range))) {
          return null;
        }
        result.addAll(
          _findMatchesMultiline(
            range,
            Searcher(searchData.wordSeparators, searchData.regex),
            captureMatches: captureMatches,
            limitResultCount: limitResultCount,
          ),
        );
      } else {
        result.addAll(
          _findMatchesLineByLine(
            range,
            searchData,
            captureMatches: captureMatches,
            limitResultCount: limitResultCount,
            budget: budget,
          ),
        );
        if (budget.isOver) return null;
      }
    }
    return result;
  }

  /// The matches in [scope] from [start] on, which has to be in it, one after the other.
  ///
  /// An expression sees what is before [start] on its line, and so does the search for
  /// whole words. A match that begins there does not hide one that begins at [start].
  /// They end as soon as the [budget] is over.
  Iterable<FindMatch> findMatchesFrom(
    SearchParams searchParams,
    Range scope,
    Position start, {
    required bool captureMatches,
    SearchBudget? budget,
  }) sync* {
    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) return;
    final isMultiLine = searchData.regex.isMultiLine;
    final searcher = Searcher(searchData.wordSeparators, searchData.regex);
    final last = isMultiLine ? start.lineNumber : scope.endLineNumber;
    for (var line = start.lineNumber; line <= last; line++) {
      final textStart = Position(
        line,
        line == scope.startLineNumber ? scope.startColumn : 1,
      );
      final text = isMultiLine
          ? _model.getValueInRange(
              .fromPositions(textStart, scope.endPosition),
              .lf,
            )
          : _model
                .getLineContent(line)
                .substring(
                  textStart.column - 1,
                  line == scope.endLineNumber ? scope.endColumn - 1 : null,
                );
      if (budget != null &&
          !(isMultiLine
              ? budget.allowsLength(text.length)
              : budget.allows(text))) {
        return;
      }
      final offset = _model.getOffsetAt(textStart);
      final lfCounter = isMultiLine && _model.eol == '\r\n'
          ? _LineFeedCounter(text)
          : null;
      searcher.reset(
        line == start.lineNumber ? start.column - textStart.column : 0,
      );
      for (
        var match = searcher.next(text);
        match != null;
        match = searcher.next(text)
      ) {
        yield createFindMatch(
          _getMultilineMatchRange(offset, lfCounter, match),
          match,
          captureMatches: captureMatches,
        );
      }
    }
  }

  /// Multiline search always executes on the lines concatenated with \n.
  /// We must therefore compensate for the count of \n in case the model is CRLF
  Range _getMultilineMatchRange(
    int deltaOffset,
    _LineFeedCounter? lfCounter,
    Match match,
  ) {
    var startOffset = deltaOffset + match.start;
    var endOffset = deltaOffset + match.end;
    if (lfCounter != null) {
      // add as many \r as there were \n
      startOffset += lfCounter.findLineFeedCountBeforeOffset(match.start);
      endOffset += lfCounter.findLineFeedCountBeforeOffset(match.end);
    }
    return .fromPositions(
      _model.getPositionAt(startOffset),
      _model.getPositionAt(endOffset),
    );
  }

  List<FindMatch> _findMatchesMultiline(
    Range searchRange,
    Searcher searcher, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    final deltaOffset = _model.getOffsetAt(searchRange.startPosition);
    // We always execute multiline search over the lines joined with \n
    // This makes it that \n will match the EOL for both CRLF and LF models
    // We compensate for offset errors in `_getMultilineMatchRange`
    final text = _model.getValueInRange(searchRange, .lf);
    final lfCounter = _model.eol == '\r\n' ? _LineFeedCounter(text) : null;

    final result = <FindMatch>[];
    searcher.reset(0);
    for (
      var match = searcher.next(text);
      match != null;
      match = searcher.next(text)
    ) {
      result.add(
        createFindMatch(
          _getMultilineMatchRange(deltaOffset, lfCounter, match),
          match,
          captureMatches: captureMatches,
        ),
      );
      if (result.length >= limitResultCount) {
        return result;
      }
    }
    return result;
  }

  /// What it returns when the [budget] is over is not all.
  List<FindMatch> _findMatchesLineByLine(
    Range searchRange,
    SearchData searchData, {
    required bool captureMatches,
    required int limitResultCount,
    SearchBudget? budget,
  }) {
    final Range(:startLineNumber, :startColumn, :endLineNumber, :endColumn) =
        searchRange;
    final atOnce =
        LineExpressionSearch.of(
          _model,
          searchData.regex,
          lineCount: endLineNumber - startLineNumber + 1,
        )?.find(
          searchRange,
          searchData.wordSeparators,
          captureMatches: captureMatches,
          limit: limitResultCount,
          budget: budget,
        );
    if (atOnce != null) return atOnce;
    if (budget != null && budget.isOver) return [];

    final searcher = Searcher(searchData.wordSeparators, searchData.regex);
    final result = <FindMatch>[];

    for (
      var lineNumber = startLineNumber;
      lineNumber <= endLineNumber;
      lineNumber++
    ) {
      final line = _model.getLineContent(lineNumber);
      if (budget != null && !budget.allows(line)) break;
      final deltaOffset = lineNumber == startLineNumber ? startColumn - 1 : 0;
      _findMatchesInLine(
        searchData,
        searcher,
        line.substring(
          deltaOffset,
          lineNumber == endLineNumber ? endColumn - 1 : null,
        ),
        lineNumber,
        deltaOffset,
        result,
        captureMatches: captureMatches,
        limitResultCount: limitResultCount,
      );
      if (result.length >= limitResultCount) {
        break;
      }
    }
    return result;
  }

  void _findMatchesInLine(
    SearchData searchData,
    Searcher searcher,
    String text,
    int lineNumber,
    int deltaOffset,
    List<FindMatch> result, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    Range rangeOf(int start, int end) => Range(
      lineNumber,
      start + 1 + deltaOffset,
      lineNumber,
      end + 1 + deltaOffset,
    );

    if (searchData.simpleSearch case final searchString? when !captureMatches) {
      final wordSeparators = searchData.wordSeparators;
      final searchLength = searchString.length;
      for (
        var index = text.indexOf(searchString);
        index != -1;
        index = text.indexOf(searchString, index + searchLength)
      ) {
        if (wordSeparators == null ||
            isValidMatch(wordSeparators, text, index, searchLength)) {
          result.add(FindMatch(rangeOf(index, index + searchLength), null));
          if (result.length >= limitResultCount) {
            return;
          }
        }
      }
      return;
    }

    // Reset regex to search from the beginning
    searcher.reset(0);
    for (
      var match = searcher.next(text);
      match != null;
      match = searcher.next(text)
    ) {
      result.add(
        createFindMatch(
          rangeOf(match.start, match.end),
          match,
          captureMatches: captureMatches,
        ),
      );
      if (result.length >= limitResultCount) {
        return;
      }
    }
  }

  /// Finds the first match from [searchStart] on. After the end of the text it
  /// goes on at the top.
  FindMatch? findNextMatch(
    SearchParams searchParams,
    Position searchStart, {
    required bool captureMatches,
  }) {
    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) {
      return null;
    }

    final searcher = Searcher(searchData.wordSeparators, searchData.regex);

    return searchData.regex.isMultiLine
        ? _findNextMatchMultiline(
            searchStart,
            searcher,
            captureMatches: captureMatches,
          )
        : _findNextMatchLineByLine(
            searchStart,
            searcher,
            captureMatches: captureMatches,
          );
  }

  FindMatch? _findNextMatchMultiline(
    Position searchStart,
    Searcher searcher, {
    required bool captureMatches,
  }) {
    final searchTextStart = Position(searchStart.lineNumber, 1);
    final deltaOffset = _model.getOffsetAt(searchTextStart);
    // We always execute multiline search over the lines joined with \n
    // This makes it that \n will match the EOL for both CRLF and LF models
    // We compensate for offset errors in `_getMultilineMatchRange`
    final text = _model.getValueInRange(
      .fromPositions(searchTextStart, _model.fullModelRange.endPosition),
      .lf,
    );
    searcher.reset(searchStart.column - 1);
    if (searcher.next(text) case final match?) {
      final lfCounter = _model.eol == '\r\n' ? _LineFeedCounter(text) : null;
      return createFindMatch(
        _getMultilineMatchRange(deltaOffset, lfCounter, match),
        match,
        captureMatches: captureMatches,
      );
    }

    if (searchStart.lineNumber != 1 || searchStart.column != 1) {
      // Try again from the top
      return _findNextMatchMultiline(
        const Position(1, 1),
        searcher,
        captureMatches: captureMatches,
      );
    }

    return null;
  }

  FindMatch? _findNextMatchLineByLine(
    Position searchStart,
    Searcher searcher, {
    required bool captureMatches,
  }) {
    final lineCount = _model.lineCount;
    final startLineNumber = searchStart.lineNumber;

    // Look in first line
    if (_findFirstMatchInLine(
          searcher,
          startLineNumber,
          searchStart.column,
          captureMatches: captureMatches,
        )
        case final match?) {
      return match;
    }

    for (var i = 1; i <= lineCount; i++) {
      final lineIndex = (startLineNumber + i - 1) % lineCount;
      if (_findFirstMatchInLine(
            searcher,
            lineIndex + 1,
            1,
            captureMatches: captureMatches,
          )
          case final match?) {
        return match;
      }
    }

    return null;
  }

  FindMatch? _findFirstMatchInLine(
    Searcher searcher,
    int lineNumber,
    int fromColumn, {
    required bool captureMatches,
  }) {
    // Set regex to search from column
    searcher.reset(fromColumn - 1);
    return _createLineMatch(
      searcher.next(_model.getLineContent(lineNumber)),
      lineNumber,
      captureMatches: captureMatches,
    );
  }

  static FindMatch? _createLineMatch(
    Match? match,
    int lineNumber, {
    required bool captureMatches,
  }) => match == null
      ? null
      : createFindMatch(
          Range(lineNumber, match.start + 1, lineNumber, match.end + 1),
          match,
          captureMatches: captureMatches,
        );

  /// Finds the last match before [searchStart]. From the top of the text it
  /// goes on at the end.
  FindMatch? findPreviousMatch(
    SearchParams searchParams,
    Position searchStart, {
    required bool captureMatches,
  }) {
    final searchData = searchParams.parseSearchRequest();
    if (searchData == null) {
      return null;
    }

    final searcher = Searcher(searchData.wordSeparators, searchData.regex);

    return searchData.regex.isMultiLine
        ? _findPreviousMatchMultiline(
            searchStart,
            searcher,
            captureMatches: captureMatches,
          )
        : _findPreviousMatchLineByLine(
            searchStart,
            searcher,
            captureMatches: captureMatches,
          );
  }

  FindMatch? _findPreviousMatchMultiline(
    Position searchStart,
    Searcher searcher, {
    required bool captureMatches,
  }) {
    final matches = _findMatchesMultiline(
      .fromPositions(const Position(1, 1), searchStart),
      searcher,
      captureMatches: captureMatches,
      limitResultCount: 10 * _kLimitFindCount,
    );
    if (matches.isNotEmpty) {
      return matches.last;
    }

    final end = _model.fullModelRange.endPosition;
    if (searchStart != end) {
      // Try again with all content
      return _findPreviousMatchMultiline(
        end,
        searcher,
        captureMatches: captureMatches,
      );
    }

    return null;
  }

  FindMatch? _findPreviousMatchLineByLine(
    Position searchStart,
    Searcher searcher, {
    required bool captureMatches,
  }) {
    final lineCount = _model.lineCount;
    final startLineNumber = searchStart.lineNumber;

    // Look in first line
    if (_findLastMatchInLine(
          searcher,
          _model
              .getLineContent(startLineNumber)
              .substring(0, searchStart.column - 1),
          startLineNumber,
          captureMatches: captureMatches,
        )
        case final match?) {
      return match;
    }

    for (var i = 1; i <= lineCount; i++) {
      final lineIndex = (lineCount + startLineNumber - i - 1) % lineCount;
      if (_findLastMatchInLine(
            searcher,
            _model.getLineContent(lineIndex + 1),
            lineIndex + 1,
            captureMatches: captureMatches,
          )
          case final match?) {
        return match;
      }
    }

    return null;
  }

  FindMatch? _findLastMatchInLine(
    Searcher searcher,
    String text,
    int lineNumber, {
    required bool captureMatches,
  }) {
    Match? last;
    searcher.reset(0);
    for (
      var match = searcher.next(text);
      match != null;
      match = searcher.next(text)
    ) {
      last = match;
    }
    return _createLineMatch(last, lineNumber, captureMatches: captureMatches);
  }
}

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

/// Whether a match of [pattern] is always the same text without a line ending,
/// except for its case.
///
/// Not a regular expression, which takes a fifth of the time of a search.
bool _isPlainText(String pattern) {
  for (var i = 0; i < pattern.length; i++) {
    var char = pattern.codeUnitAt(i);
    final isEscaped = char == CharCode.backslash;
    if (isEscaped) {
      char = pattern.codeUnitAt(++i);
    }
    // What RegExp.escape escapes
    final isSyntax = switch (char) {
      CharCode.backslash ||
      CharCode.caret ||
      CharCode.dollarSign ||
      CharCode.period ||
      CharCode.asterisk ||
      CharCode.plus ||
      CharCode.questionMark ||
      CharCode.openParen ||
      CharCode.closeParen ||
      CharCode.openSquareBracket ||
      CharCode.closeSquareBracket ||
      CharCode.openCurlyBrace ||
      CharCode.closeCurlyBrace ||
      CharCode.pipe => true,
      _ => false,
    };
    if (isSyntax != isEscaped ||
        char == CharCode.carriageReturn ||
        char == CharCode.lineFeed) {
      return false;
    }
  }
  return pattern.isNotEmpty;
}

/// The two characters that match a letter of ASCII without regard to case.
const _kKelvinSign = 0x212a;
const _kLongS = 0x017f;

/// Letters outside of ASCII that match only themselves and their capital: all of
/// Vietnamese, and those of some other languages. `å` and `ß` have a third form.
const _kLettersWithTwoForms =
    'àáâãäæçèéêëìíîïñòóôõöøùúûüýÿœ'
    'ąćęłńśźżčďěňřšťůž'
    'ăđĩũơư'
    'ạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọ'
    'ỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ';

/// Finds the first of some [characters], each of one code unit.
///
/// It keeps the next place of each, so that one that is rare is not searched
/// for again after each place of a frequent one.
class FirstOfCharacters(final List<String> characters) {
  // No text is so long. A larger number is slower with dart2js.
  static const _none = 0x3fffffff;

  /// How far the first search in a text looks at first.
  static const _nearLength = 1024;

  String _text = '';
  int _start = 0;

  /// The next place of each of the [characters] in [_text], or [_none]. It is
  /// not known if it is before the last start.
  final List<int> _places = .filled(characters.length, _none);

  /// The first place from [start] on, or null.
  int? firstIndexIn(String text, int start) {
    if (start > text.length) {
      return null;
    }
    if (start < _start || text != _text) {
      if (_beginWith(text, start) case final near?) {
        return near;
      }
    }
    _start = start;
    var first = _none;
    // With `indexed` and `min` a match takes 1.4 times as long with dart2js.
    for (var i = 0; i < _places.length; i++) {
      var place = _places[i];
      if (place < start) {
        place = text.indexOf(characters[i], start);
        if (place < 0) {
          place = _none;
        }
        _places[i] = place;
      }
      if (place < first) {
        first = place;
      }
    }
    return first == _none ? null : first;
  }

  /// Forgets the places, and looks for the first one near [start].
  ///
  /// Who only wants the next match does not wait until a character that is
  /// missing was searched for in all of a long text.
  int? _beginWith(String text, int start) {
    _text = text;
    _start = start;
    _places.fillRange(0, _places.length, -1);
    final end = start + _nearLength;
    if (end >= text.length) {
      return null;
    }
    final part = text.substring(start, end);
    final near = [
      for (final character in characters)
        if (part.indexOf(character) case final place when place >= 0) place,
    ].minOrNull;
    return near == null ? null : start + near;
  }
}

/// Finds a single character, or one of its other forms.
///
/// A [RegExp] takes about ten times as long for it on the VM, and longer on the
/// web too. A find box searches for a single character after the first key.
class _CharacterSearch(
  final int _form,
  final int _secondForm,
  final int _thirdForm,
) {
  /// Whether the character has two bytes. The VM keeps a text without such
  /// characters in one byte each, and a [RegExp] knows at once that there is no
  /// match in it.
  final bool hasTwoBytes = _form > 0xff;

  /// Returns null if [regex], which has this [pattern], is not a single
  /// character whose forms are known.
  static _CharacterSearch? of(RegExp regex, String pattern) {
    // Most patterns are longer, and this is asked for each search.
    final char = switch (pattern.length) {
      1 => pattern.codeUnitAt(0),
      2 when pattern.codeUnitAt(0) == CharCode.backslash => pattern.codeUnitAt(
        1,
      ),
      _ => null,
    };
    if (char == null ||
        isHighSurrogate(char) ||
        isLowSurrogate(char) ||
        !regex.isUnicode ||
        !_isPlainText(pattern)) {
      return null;
    }
    if (regex.isCaseSensitive ||
        !_hasCase.hasMatch(String.fromCharCode(char))) {
      return _CharacterSearch(char, char, char);
    }
    if (char > 0x7f) {
      final letter = String.fromCharCode(char);
      final lower = letter.toLowerCase();
      if (!_kLettersWithTwoForms.contains(lower)) {
        return null;
      }
      final form = lower.codeUnitAt(0);
      return _CharacterSearch(form, letter.toUpperCase().codeUnitAt(0), form);
    }
    final lower = char | 0x20;
    return _CharacterSearch(lower, lower - 0x20, switch (lower) {
      CharCode.lowerK => _kKelvinSign,
      CharCode.lowerS => _kLongS,
      _ => lower,
    });
  }

  /// With dart2js the loop of [firstIndexIn] takes up to 86 times as long as
  /// this. On the VM `indexOf` is such a loop too, and would go through the text
  /// once for each form.
  final FirstOfCharacters? _forms = kIsDart2js
      ? FirstOfCharacters([
          for (final form in {_form, _secondForm, _thirdForm})
            .fromCharCode(form),
        ])
      : null;

  /// The first place from [start] on, or null.
  int? firstIndexIn(String text, int start) {
    if (_forms case final forms?) {
      return forms.firstIndexIn(text, start);
    }
    for (var i = start; i < text.length; i++) {
      final char = text.codeUnitAt(i);
      if (char == _form || char == _secondForm || char == _thirdForm) {
        return i;
      }
    }
    return null;
  }
}

/// The match of a single character.
class _CharacterMatch(@override final String input, @override final int start)
    implements Match {
  @override
  int get end => start + 1;

  @override
  Pattern get pattern => input[start];

  @override
  int get groupCount => 0;

  @override
  String? group(int group) =>
      group == 0 ? input[start] : throw RangeError.value(group);

  @override
  String? operator [](int group) => this.group(group);

  @override
  List<String?> groups(List<int> groupIndices) => [
    for (final index in groupIndices) group(index),
  ];
}

/// Finds one match after the other, only whole words if there are
/// [wordSeparators].
class Searcher(
  final WordCharacterClassifier? wordSeparators,
  final RegExp _searchRegex,
) {
  /// Kept because the VM leaves Dart each time to ask for it.
  final String _pattern = _searchRegex.pattern;

  late final _CharacterSearch? _character = .of(_searchRegex, _pattern);

  /// Where the next search starts. A [RegExp] of Dart does not keep this.
  int _lastIndex = 0;
  int _prevMatchStartIndex = -1;
  int _prevMatchLength = 0;

  /// Whether a match may depend on any text before it.
  late final bool looksBehind =
      _pattern.contains('(?<=') || _pattern.contains('(?<!');

  /// Whether the pattern is only a text without a line ending, so that a match
  /// does not depend on any other line.
  late final bool isPlainText = _isPlainText(_pattern);

  /// At least the length of a match, if [isPlainText]. The forms of a letter
  /// without regard to case are as long as the letter.
  int get patternLength => _pattern.length;

  /// The same search, but not only for whole words.
  late final Searcher ofAnyText = Searcher(null, _searchRegex);

  void reset(int lastIndex) {
    _lastIndex = lastIndex;
    _prevMatchStartIndex = -1;
    _prevMatchLength = 0;
  }

  /// The matches in [text] from [start] on.
  Iterable<Match> matchesIn(String text, [int start = 0]) =>
      _Matches(this, text, start);

  Match? next(String text) {
    final character = _character;
    return character != null && (!character.hasTwoBytes || _prevMatchLength > 0)
        ? _nextCharacter(character, text)
        : _nextOfRegex(text);
  }

  /// Does the same as [_nextOfRegex], for matches of one code unit.
  Match? _nextCharacter(_CharacterSearch character, String text) {
    while (_prevMatchStartIndex + _prevMatchLength != text.length) {
      final start = character.firstIndexIn(text, _lastIndex);
      if (start == null) {
        _lastIndex = 0;
        return null;
      }
      _lastIndex = start + 1;
      if (start == _prevMatchStartIndex) {
        return null;
      }
      _prevMatchStartIndex = start;
      _prevMatchLength = 1;

      final wordSeparators = this.wordSeparators;
      if (wordSeparators == null ||
          isValidMatch(wordSeparators, text, start, 1)) {
        return _CharacterMatch(text, start);
      }
    }
    return null;
  }

  RegExpMatch? _nextOfRegex(String text) {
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

/// Not made with `sync*`, which takes a tenth of the time of a search for a
/// letter with dart2js.
class _Matches(final Searcher _searcher, final String _text, final int _start)
    extends Iterable<Match> {
  @override
  Iterator<Match> get iterator {
    _searcher.reset(_start);
    return _MatchIterator(_searcher, _text);
  }
}

class _MatchIterator(final Searcher _searcher, final String _text)
    implements Iterator<Match> {
  Match? _current;
  bool _isAtEnd = false;

  @override
  Match get current => _current!;

  @override
  bool moveNext() {
    // The searcher begins again after the last match.
    if (_isAtEnd) {
      return false;
    }
    final next = _searcher.next(_text);
    _current = next;
    if (next == null) {
      _isAtEnd = true;
      return false;
    }
    return true;
  }
}
