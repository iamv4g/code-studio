/// A column in a position is the gap between two adjacent characters. The
/// functions here work with a concept called "visible column". A visible column
/// is a very rough approximation of the horizontal screen position of a column.
/// For example, using a tab size of 4:
/// ```txt
/// |<TAB>|<TAB>|T|ext
/// |     |     | \---- column = 4, visible column = 9
/// |     |     \------ column = 3, visible column = 8
/// |     \------------ column = 2, visible column = 4
/// \------------------ column = 1, visible column = 0
/// ```
///
/// **NOTE**: Visual columns do not work well for RTL text or variable-width
/// fonts or characters.
///
/// **NOTE**: These functions work and make sense both on the model and on the
/// view model.
library;

import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;

int _nextVisibleColumn(int codePoint, int visibleColumn, int tabSize) {
  if (codePoint == CharCode.tab) {
    return nextRenderTabStop(visibleColumn, tabSize);
  }
  if (strings.isFullWidthCharacter(codePoint) ||
      strings.isEmojiImprecise(codePoint)) {
    return visibleColumn + 2;
  }
  return visibleColumn + 1;
}

/// The start of [lineContent] up to [column].
String _textBefore(String lineContent, int column) =>
    lineContent.substring(0, (column - 1).clamp(0, lineContent.length));

/// Returns a visible column from a column.
int visibleColumnFromColumn(String lineContent, int column, int tabSize) {
  // Most texts are only of ASCII, of which each character stands for itself.
  // The commands that indent ask for each line that they change.
  final end = (column - 1).clamp(0, lineContent.length);
  var result = 0;
  for (var offset = 0; ; offset++) {
    if (offset == end) {
      return result;
    }
    final unit = lineContent.codeUnitAt(offset);
    if (unit == CharCode.tab) {
      result = nextRenderTabStop(result, tabSize);
    } else if (unit >= CharCode.space && unit < 0x7f) {
      result++;
    } else {
      break;
    }
  }

  final text = _textBefore(lineContent, column);
  final iterator = strings.GraphemeIterator(text);
  result = 0;
  while (!iterator.eol) {
    final codePoint = strings.getNextCodePoint(
      text,
      text.length,
      iterator.offset,
    );
    iterator.nextGraphemeLength();

    result = _nextVisibleColumn(codePoint, result, tabSize);
  }

  return result;
}

/// Returns the value to display as "Col" in the status bar.
int toStatusbarColumn(String lineContent, int column, int tabSize) {
  final iterator = strings.CodePointIterator(_textBefore(lineContent, column));

  var result = 0;
  while (!iterator.eol) {
    final codePoint = iterator.nextCodePoint();

    if (codePoint == CharCode.tab) {
      result = nextRenderTabStop(result, tabSize);
    } else {
      result = result + 1;
    }
  }

  return result + 1;
}

/// Returns a column from a visible column.
int columnFromVisibleColumn(
  String lineContent,
  int visibleColumn,
  int tabSize,
) {
  if (visibleColumn <= 0) {
    return 1;
  }

  final lineContentLength = lineContent.length;
  final iterator = strings.GraphemeIterator(lineContent);

  var beforeVisibleColumn = 0;
  var beforeColumn = 1;
  while (!iterator.eol) {
    final codePoint = strings.getNextCodePoint(
      lineContent,
      lineContentLength,
      iterator.offset,
    );
    iterator.nextGraphemeLength();

    final afterVisibleColumn = _nextVisibleColumn(
      codePoint,
      beforeVisibleColumn,
      tabSize,
    );
    final afterColumn = iterator.offset + 1;

    if (afterVisibleColumn >= visibleColumn) {
      final beforeDelta = visibleColumn - beforeVisibleColumn;
      final afterDelta = afterVisibleColumn - visibleColumn;
      if (afterDelta < beforeDelta) {
        return afterColumn;
      } else {
        return beforeColumn;
      }
    }

    beforeVisibleColumn = afterVisibleColumn;
    beforeColumn = afterColumn;
  }

  // walked the entire string
  return lineContentLength + 1;
}

/// ATTENTION: This works with 0-based columns (as opposed to the regular
/// 1-based columns)
int nextRenderTabStop(int visibleColumn, int tabSize) =>
    visibleColumn + tabSize - visibleColumn.remainder(tabSize);

/// ATTENTION: This works with 0-based columns (as opposed to the regular
/// 1-based columns)
int nextIndentTabStop(int visibleColumn, int indentSize) =>
    nextRenderTabStop(visibleColumn, indentSize);

/// ATTENTION: This works with 0-based columns (as opposed to the regular
/// 1-based columns)
int prevRenderTabStop(int column, int tabSize) =>
    math.max(0, column - 1 - (column - 1).remainder(tabSize));

/// ATTENTION: This works with 0-based columns (as opposed to the regular
/// 1-based columns)
int prevIndentTabStop(int column, int indentSize) =>
    prevRenderTabStop(column, indentSize);
