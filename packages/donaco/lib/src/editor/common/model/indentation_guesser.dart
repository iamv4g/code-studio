import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../model.dart';

/// The difference in spaces between the indentations of two lines.
typedef _SpacesDiff = ({int spacesDiff, bool looksLikeAlignment});

/// Computes how many spaces the indentations of two lines differ in, which are
/// the first [aLength] characters of [a] and [bLength] of [b].
_SpacesDiff _spacesDiff(String a, int aLength, String b, int bLength) {
  // This can go both ways (e.g.):
  //  - a: "\t"
  //  - b: "\t    "
  //  => This should count 1 tab and 4 spaces

  var i = 0;
  while (i < aLength && i < bLength && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i++;
  }

  final (spaces: aSpaces, tabs: aTabs) = _countSpacesAndTabs(a, i, aLength);
  final (spaces: bSpaces, tabs: bTabs) = _countSpacesAndTabs(b, i, bLength);
  if (aSpaces > 0 && aTabs > 0 || bSpaces > 0 && bTabs > 0) {
    return (spacesDiff: 0, looksLikeAlignment: false);
  }

  final tabsDiff = (aTabs - bTabs).abs();
  final spacesDiff = (aSpaces - bSpaces).abs();

  if (tabsDiff == 0) {
    return (
      spacesDiff: spacesDiff,
      // check if the indentation difference might be caused by alignment reasons
      // sometime folks like to align their code, but this should not be used as
      // a hint: e.g.
      // const a = b + c,
      //       d = b - c;
      looksLikeAlignment:
          spacesDiff > 0 &&
          0 < bSpaces &&
          bSpaces - 1 < a.length &&
          bSpaces < b.length &&
          b.codeUnitAt(bSpaces) != CharCode.space &&
          a.codeUnitAt(bSpaces - 1) == CharCode.space &&
          a.codeUnitAt(a.length - 1) == CharCode.comma,
    );
  }
  return (
    spacesDiff: spacesDiff % tabsDiff == 0 ? spacesDiff ~/ tabsDiff : 0,
    looksLikeAlignment: false,
  );
}

({int spaces, int tabs}) _countSpacesAndTabs(String text, int start, int end) {
  var spaces = 0;
  for (var i = start; i < end; i++) {
    if (text.codeUnitAt(i) == CharCode.space) {
      spaces++;
    }
  }
  return (spaces: spaces, tabs: end - start - spaces);
}

/// Result for a [guessIndentation]
typedef GuessedIndentation = ({
  /// If indentation is based on spaces (`insertSpaces` = true), then what is the
  /// number of spaces that make an indent?
  int tabSize,

  /// Is indentation based on spaces?
  bool insertSpaces,
});

/// The tab sizes that a guess can give: from 2 to 8, but it prefers even ones.
const _kAllowedTabSizeGuesses = [2, 4, 6, 8, 3, 5, 7];

const _kMaxAllowedTabSizeGuess = 8;

GuessedIndentation guessIndentation(
  ITextBuffer source, {
  required int defaultTabSize,
  required bool defaultInsertSpaces,
}) {
  // Look at most at the first 10k lines
  final linesCount = math.min(source.lineCount, 10000);

  // number of lines that contain at least one tab in indentation
  var linesIndentedWithTabsCount = 0;
  // number of lines that contain only spaces in indentation
  var linesIndentedWithSpacesCount = 0;

  // content of latest line that contained non-whitespace chars
  var previousLineText = '';
  // index at which latest line contained the first non-whitespace char
  var previousLineIndentation = 0;

  // `tabSize` scores
  final spacesDiffCount = List.filled(_kMaxAllowedTabSizeGuess + 1, 0);

  for (var lineNumber = 1; lineNumber <= linesCount; lineNumber++) {
    final currentLineText = source.getLineContent(lineNumber);

    // index at which `currentLineText` contains the first non-whitespace char
    var currentLineIndentation = 0;
    // count of tabs found in `currentLineText` indentation
    var currentLineTabsCount = 0;
    while (currentLineIndentation < currentLineText.length) {
      final charCode = currentLineText.codeUnitAt(currentLineIndentation);
      if (charCode == CharCode.tab) {
        currentLineTabsCount++;
      } else if (charCode != CharCode.space) {
        // Hit non whitespace character on this line
        break;
      }
      currentLineIndentation++;
    }

    // Ignore empty or only whitespace lines
    if (currentLineIndentation == currentLineText.length) {
      continue;
    }

    if (currentLineTabsCount > 0) {
      linesIndentedWithTabsCount++;
    } else if (currentLineIndentation > 1) {
      linesIndentedWithSpacesCount++;
    }

    final (:spacesDiff, :looksLikeAlignment) = _spacesDiff(
      previousLineText,
      previousLineIndentation,
      currentLineText,
      currentLineIndentation,
    );

    // if defaultInsertSpaces === true && the spaces count == tabSize, we may
    // want to count it as valid indentation
    //
    // - item1
    //   - item2
    //
    // otherwise skip this line entirely
    //
    // const a = 1,
    //       b = 2;
    if (looksLikeAlignment &&
        !(defaultInsertSpaces && defaultTabSize == spacesDiff)) {
      continue;
    }

    if (spacesDiff <= _kMaxAllowedTabSizeGuess) {
      spacesDiffCount[spacesDiff]++;
    }

    previousLineText = currentLineText;
    previousLineIndentation = currentLineIndentation;
  }

  final insertSpaces =
      linesIndentedWithTabsCount == linesIndentedWithSpacesCount
      ? defaultInsertSpaces
      : linesIndentedWithTabsCount < linesIndentedWithSpacesCount;

  // Guess tabSize only if inserting spaces...
  if (!insertSpaces) {
    return (insertSpaces: false, tabSize: defaultTabSize);
  }

  var tabSize = defaultTabSize;
  var tabSizeScore = 0;
  for (final possibleTabSize in _kAllowedTabSizeGuesses) {
    final possibleTabSizeScore = spacesDiffCount[possibleTabSize];
    if (possibleTabSizeScore > tabSizeScore) {
      tabSizeScore = possibleTabSizeScore;
      tabSize = possibleTabSize;
    }
  }

  // Let a tabSize of 2 win over 4 only if it has at least 2/3 of the
  // occurrences of 4
  // This helps detect 2-space indentation in cases like YAML files where there
  // might be some 4-space diffs from deeper nesting, while still preferring 4
  // when it's clearly predominant
  if (tabSize == 4 &&
      spacesDiffCount[4] > 0 &&
      spacesDiffCount[2] > 0 &&
      spacesDiffCount[2] * 3 >= spacesDiffCount[4] * 2) {
    tabSize = 2;
  }

  return (insertSpaces: true, tabSize: tabSize);
}
