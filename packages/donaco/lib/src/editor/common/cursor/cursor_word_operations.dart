import 'dart:math' as math;

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;
import '../config/editor_options.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../core/word_character_classifier.dart';
import '../core/word_helper.dart';
import '../cursor_common.dart';
import '../languages/language_configuration.dart';
import 'cursor_delete_operations.dart';

enum _WordType { regular, separator }

/// A word that was found on a line.
class const _Word(
  /// The index where the word starts.
  final int start,

  /// The index where the word ends.
  final int end,
  final _WordType type,

  /// The reason the word ended.
  final WordCharacterClass nextCharClass,
) {
  new intl(WordSegment segment, WordCharacterClass nextCharClass)
    : this(
        segment.index,
        segment.index + segment.segment.length,
        .regular,
        nextCharClass,
      );

  int get length => end - start;

  /// Whether this is one single separator and followed by a regular character.
  bool get isLoneSeparator =>
      type == .separator && length == 1 && nextCharClass == .regular;

  /// Whether the word contains [offset] or ends or starts there.
  bool touches(int offset) => start <= offset && offset <= end;

  /// As [touches], but a separator does not touch what is behind it.
  bool isHitAt(int offset) =>
      touches(offset) && (type == .regular || offset < end);
}

/// Where a move by words stops.
enum WordNavigationType {
  wordStart,
  wordStartFast,
  wordEnd,

  /// Respect chrome definition of a word
  wordAccessibility,
}

/// What decides how a word is deleted.
class const DeleteWordContext({
  /// Whether white space of more than one character is deleted alone.
  required final bool whitespaceHeuristics,
  required final EditorAutoClosingEditStrategy autoClosingDelete,
  required final EditorAutoClosingStrategy autoClosingBrackets,
  required final EditorAutoClosingStrategy autoClosingQuotes,
  required final AutoClosingPairs autoClosingPairs,

  /// The closing characters that the editor has typed.
  required final List<Range> autoClosedCharacters,
});

/// Finds, moves over and deletes words in [model], which is the text or the
/// view.
class const WordOperations(
  final WordCharacterClassifier wordSeparators,
  final ICursorSimpleModel model,
) {
  _Word? _findPreviousWordOnLine(int lineNumber, int column) {
    final lineContent = model.getLineContent(lineNumber);
    _WordType? wordType;

    final previousIntlWord = wordSeparators.findPrevIntlWordBeforeOrAtOffset(
      lineContent,
      column - 2,
    );

    _Word createWord(_WordType type, WordCharacterClass nextClass, int start) =>
        _Word(start, _findEndOfWord(lineContent, type, start), type, nextClass);

    for (var i = column - 2; i >= 0; i--) {
      final charClass = wordSeparators.get(lineContent.codeUnitAt(i));

      if (previousIntlWord != null && i == previousIntlWord.index) {
        return .intl(previousIntlWord, charClass);
      }

      final type = _typeOf(charClass);
      if (wordType != null && type != wordType) {
        return createWord(wordType, charClass, i + 1);
      }
      wordType = type;
    }

    return wordType == null ? null : createWord(wordType, .whitespace, 0);
  }

  /// The kind of word that a character belongs to. None for white space.
  static _WordType? _typeOf(WordCharacterClass charClass) =>
      switch (charClass) {
        .regular => .regular,
        .wordSeparator => .separator,
        .whitespace => null,
      };

  int _findEndOfWord(String lineContent, _WordType wordType, int startIndex) {
    final nextIntlWord = wordSeparators.findNextIntlWordAtOrAfterOffset(
      lineContent,
      startIndex,
    );
    final intlEnd = nextIntlWord == null
        ? -1
        : nextIntlWord.index + nextIntlWord.segment.length;

    for (var i = startIndex; i < lineContent.length; i++) {
      if (i == intlEnd ||
          _typeOf(wordSeparators.get(lineContent.codeUnitAt(i))) != wordType) {
        return i;
      }
    }
    return lineContent.length;
  }

  _Word? _findNextWordOnLine(int lineNumber, int column) {
    final lineContent = model.getLineContent(lineNumber);
    _WordType? wordType;

    final nextIntlWord = wordSeparators.findNextIntlWordAtOrAfterOffset(
      lineContent,
      column - 1,
    );

    _Word createWord(_WordType type, WordCharacterClass nextClass, int end) =>
        _Word(
          _findStartOfWord(lineContent, type, end - 1),
          end,
          type,
          nextClass,
        );

    for (var i = column - 1; i < lineContent.length; i++) {
      final charClass = wordSeparators.get(lineContent.codeUnitAt(i));

      if (nextIntlWord != null && i == nextIntlWord.index) {
        return .intl(nextIntlWord, charClass);
      }

      final type = _typeOf(charClass);
      if (wordType != null && type != wordType) {
        return createWord(wordType, charClass, i);
      }
      wordType = type;
    }

    return wordType == null
        ? null
        : createWord(wordType, .whitespace, lineContent.length);
  }

  int _findStartOfWord(String lineContent, _WordType wordType, int startIndex) {
    final previousIntlWord = wordSeparators.findPrevIntlWordBeforeOrAtOffset(
      lineContent,
      startIndex,
    );

    for (var i = startIndex; i >= 0; i--) {
      if (previousIntlWord != null && i == previousIntlWord.index) {
        return i;
      }
      if (_typeOf(wordSeparators.get(lineContent.codeUnitAt(i))) != wordType) {
        return i + 1;
      }
    }
    return 0;
  }

  Position moveWordLeft(
    Position position,
    WordNavigationType wordNavigationType, {
    required bool hasMulticursor,
  }) {
    var Position(:lineNumber, :column) = position;

    if (column == 1 && lineNumber > 1) {
      lineNumber--;
      column = model.getLineMaxColumn(lineNumber);
    }

    var word = _findPreviousWordOnLine(lineNumber, column);

    switch (wordNavigationType) {
      case .wordStart:
        break;

      case .wordStartFast:
        // avoid having multiple cursors stop at different locations when doing
        // word start
        if (!hasMulticursor && word != null && word.isLoneSeparator) {
          // Skip over a word made up of one single separator and followed by a
          // regular character
          word = _findPreviousWordOnLine(lineNumber, word.start + 1);
        }

      case .wordAccessibility:
        while (word != null && word.type == .separator) {
          // Skip over words made up of only separators
          word = _findPreviousWordOnLine(lineNumber, word.start + 1);
        }

      case .wordEnd:
        // We are stopping at the ending of words
        if (word != null && column <= word.end + 1) {
          word = _findPreviousWordOnLine(lineNumber, word.start + 1);
        }
        return Position(lineNumber, word == null ? 1 : word.end + 1);
    }
    return Position(lineNumber, word == null ? 1 : word.start + 1);
  }

  Position moveWordRight(
    Position position,
    WordNavigationType wordNavigationType,
  ) {
    var Position(:lineNumber, :column) = position;

    var movedDown = false;
    if (column == model.getLineMaxColumn(lineNumber) &&
        lineNumber < model.lineCount) {
      movedDown = true;
      lineNumber++;
      column = 1;
    }

    var word = _findNextWordOnLine(lineNumber, column);

    switch (wordNavigationType) {
      case .wordEnd:
        if (word != null && word.isLoneSeparator) {
          // Skip over a word made up of one single separator and followed by a
          // regular character
          word = _findNextWordOnLine(lineNumber, word.end + 1);
        }
        return Position(
          lineNumber,
          word == null ? model.getLineMaxColumn(lineNumber) : word.end + 1,
        );

      case .wordAccessibility:
        if (movedDown) {
          // If we move to the next line, pretend that the cursor is right
          // before the first character. This is needed when the first word
          // starts right at the first character - and in order not to miss it,
          // we need to start before.
          column = 0;
        }

        while (word != null &&
            (word.type == .separator || word.start + 1 <= column)) {
          // Skip over a word made up of one single separator
          // Also skip over word if it begins before current cursor position to
          // ascertain we're moving forward at least 1 character.
          word = _findNextWordOnLine(lineNumber, word.end + 1);
        }

      case .wordStart || .wordStartFast:
        if (word != null && !movedDown && column >= word.start + 1) {
          word = _findNextWordOnLine(lineNumber, word.end + 1);
        }
    }
    return Position(
      lineNumber,
      word == null ? model.getLineMaxColumn(lineNumber) : word.start + 1,
    );
  }

  Range? _deleteWordLeftWhitespace(Position position) {
    final Position(:lineNumber, :column) = position;
    final startIndex = column - 2;
    final lastNonWhitespace = strings.lastNonWhitespaceIndex(
      model.getLineContent(lineNumber),
      startIndex,
    );
    return lastNonWhitespace + 1 < startIndex
        ? Range(lineNumber, lastNonWhitespace + 2, lineNumber, column)
        : null;
  }

  /// What to delete, or null at the beginning of the file.
  Range? deleteWordLeft(
    Selection selection,
    DeleteWordContext context,
    WordNavigationType wordNavigationType,
  ) {
    if (!selection.isEmpty) return selection;

    final position = selection.position;
    var Position(:lineNumber, :column) = position;

    if (isAutoClosingPairDelete(
      model,
      [selection],
      autoClosingDelete: context.autoClosingDelete,
      autoClosingBrackets: context.autoClosingBrackets,
      autoClosingQuotes: context.autoClosingQuotes,
      autoClosingPairs: context.autoClosingPairs,
      autoClosedCharacters: context.autoClosedCharacters,
    )) {
      return Range(lineNumber, column - 1, lineNumber, column + 1);
    }

    if (lineNumber == 1 && column == 1) {
      // Ignore deleting at beginning of file
      return null;
    }

    if (context.whitespaceHeuristics) {
      final whitespace = _deleteWordLeftWhitespace(position);
      if (whitespace != null) return whitespace;
    }

    var word = _findPreviousWordOnLine(lineNumber, column);
    final stopsAtStart = wordNavigationType == .wordStart;
    if (!stopsAtStart && word != null && column <= word.end + 1) {
      word = _findPreviousWordOnLine(lineNumber, word.start + 1);
    }

    if (word != null) {
      column = (stopsAtStart ? word.start : word.end) + 1;
    } else if (column > 1) {
      column = 1;
    } else {
      lineNumber--;
      column = model.getLineMaxColumn(lineNumber);
    }

    return Range.fromPositions(Position(lineNumber, column), position);
  }

  /// What to delete: the word that [selection] touches with the white space
  /// next to it, or without it if [onlyWord].
  Range deleteInsideWord(Selection selection, {bool onlyWord = false}) {
    if (!selection.isEmpty) return selection;

    final position = selection.position;
    return _deleteInsideWordWhitespace(position) ??
        _deleteInsideWordDetermineDeleteRange(position, onlyWord: onlyWord);
  }

  static bool _isWhitespaceAt(String str, int index) =>
      _isWhitespace(str.codeUnitAt(index));

  static bool _isWhitespace(int charCode) =>
      charCode == CharCode.space || charCode == CharCode.tab;

  Range? _deleteInsideWordWhitespace(Position position) {
    final Position(:lineNumber, :column) = position;
    final lineContent = model.getLineContent(lineNumber);
    final length = lineContent.length;

    if (length == 0) {
      // empty line
      return null;
    }

    var leftIndex = math.max(column - 2, 0);
    var rightIndex = math.min(column - 1, length - 1);
    if (!_isWhitespaceAt(lineContent, leftIndex) ||
        !_isWhitespaceAt(lineContent, rightIndex)) {
      // touches a non-whitespace character
      return null;
    }

    // walk over whitespace to the left
    while (leftIndex > 0 && _isWhitespaceAt(lineContent, leftIndex - 1)) {
      leftIndex--;
    }

    // walk over whitespace to the right
    while (rightIndex + 1 < length &&
        _isWhitespaceAt(lineContent, rightIndex + 1)) {
      rightIndex++;
    }

    return Range(lineNumber, leftIndex + 1, lineNumber, rightIndex + 2);
  }

  Range _deleteInsideWordDetermineDeleteRange(
    Position position, {
    required bool onlyWord,
  }) {
    final Position(:lineNumber, :column) = position;
    final lineContent = model.getLineContent(lineNumber);
    final lineLength = lineContent.length;
    if (lineLength == 0) {
      // empty line
      if (lineNumber > 1) {
        return Range(
          lineNumber - 1,
          model.getLineMaxColumn(lineNumber - 1),
          lineNumber,
          1,
        );
      }
      return lineNumber < model.lineCount
          ? Range(lineNumber, 1, lineNumber + 1, 1)
          // empty model
          : Range(lineNumber, 1, lineNumber, 1);
    }

    Range createRangeWithPosition(int startColumn, int endColumn) => Range(
      lineNumber,
      math.min(startColumn, column),
      lineNumber,
      math.max(endColumn, column),
    );

    Range deleteWordAndAdjacentWhitespace(_Word word) {
      var _Word(:start, :end) = word;
      if (!onlyWord) {
        while (end < lineLength && _isWhitespaceAt(lineContent, end)) {
          end++;
        }
        if (end == word.end) {
          while (start > 0 && _isWhitespaceAt(lineContent, start - 1)) {
            start--;
          }
        }
      }
      return createRangeWithPosition(start + 1, end + 1);
    }

    final previousWord = _findPreviousWordOnLine(lineNumber, column);
    if (previousWord != null && previousWord.touches(column - 1)) {
      return deleteWordAndAdjacentWhitespace(previousWord);
    }
    final nextWord = _findNextWordOnLine(lineNumber, column);
    if (nextWord != null && nextWord.touches(column - 1)) {
      return deleteWordAndAdjacentWhitespace(nextWord);
    }
    return switch ((previousWord, nextWord)) {
      (final previous?, final next?) => createRangeWithPosition(
        previous.end + 1,
        next.start + 1,
      ),
      (final word?, null) || (null, final word?) => createRangeWithPosition(
        word.start + 1,
        word.end + 1,
      ),
      (null, null) => createRangeWithPosition(1, lineLength + 1),
    };
  }

  Range? _deleteWordRightWhitespace(Position position) {
    final Position(:lineNumber, :column) = position;
    final lineContent = model.getLineContent(lineNumber);
    var end = column - 1;
    while (end < lineContent.length && _isWhitespaceAt(lineContent, end)) {
      end++;
    }
    return column - 1 < end
        ? Range(lineNumber, column, lineNumber, end + 1)
        : null;
  }

  /// What to delete, or null at the end of the file.
  Range? deleteWordRight(
    Selection selection,
    DeleteWordContext context,
    WordNavigationType wordNavigationType,
  ) {
    if (!selection.isEmpty) return selection;

    final position = selection.position;
    var Position(:lineNumber, :column) = position;

    final lineCount = model.lineCount;
    final maxColumn = model.getLineMaxColumn(lineNumber);
    if (lineNumber == lineCount && column == maxColumn) {
      // Ignore deleting at end of file
      return null;
    }

    if (context.whitespaceHeuristics) {
      final whitespace = _deleteWordRightWhitespace(position);
      if (whitespace != null) return whitespace;
    }

    var word = _findNextWordOnLine(lineNumber, column);
    final stopsAtEnd = wordNavigationType == .wordEnd;
    if (!stopsAtEnd && word != null && column >= word.start + 1) {
      word = _findNextWordOnLine(lineNumber, word.end + 1);
    }

    if (word != null) {
      column = (stopsAtEnd ? word.end : word.start) + 1;
    } else if (column < maxColumn || lineNumber == lineCount) {
      column = maxColumn;
    } else {
      lineNumber++;
      word = _findNextWordOnLine(lineNumber, 1);
      column = word == null
          ? model.getLineMaxColumn(lineNumber)
          : word.start + 1;
    }

    return Range.fromPositions(position, Position(lineNumber, column));
  }

  /// The word at [position]. Separators are none.
  WordAtPosition? getWordAtPosition(Position position) {
    final Position(:lineNumber, :column) = position;
    bool isHit(_Word word) => word.type == .regular && word.touches(column - 1);

    var word = _findPreviousWordOnLine(lineNumber, column);
    if (word == null || !isHit(word)) {
      word = _findNextWordOnLine(lineNumber, column);
      if (word == null || !isHit(word)) return null;
    }
    return WordAtPosition(
      word: model.getLineContent(lineNumber).substring(word.start, word.end),
      startColumn: word.start + 1,
      endColumn: word.end + 1,
    );
  }

  /// Selects the word at [position], or in selection mode everything from the
  /// word where the selection of [cursor] started to the one at [position].
  SingleCursorState word(
    SingleCursorState cursor,
    Position position, {
    required bool inSelectionMode,
  }) {
    final Position(:lineNumber, :column) = position;
    final offset = column - 1;
    final previousWord = _findPreviousWordOnLine(lineNumber, column);
    final nextWord = _findNextWordOnLine(lineNumber, column);

    if (!inSelectionMode) {
      // Entering word selection for the first time
      final int startColumn;
      final int endColumn;
      if (previousWord != null && previousWord.isHitAt(offset)) {
        startColumn = previousWord.start + 1;
        endColumn = previousWord.end + 1;
      } else if (nextWord != null && nextWord.isHitAt(offset)) {
        startColumn = nextWord.start + 1;
        endColumn = nextWord.end + 1;
      } else {
        startColumn = previousWord == null ? 1 : previousWord.end + 1;
        endColumn = nextWord == null
            ? model.getLineMaxColumn(lineNumber)
            : nextWord.start + 1;
      }

      return SingleCursorState(
        Range(lineNumber, startColumn, lineNumber, endColumn),
        .word,
        0,
        Position(lineNumber, endColumn),
        0,
      );
    }

    bool isInside(_Word? word) =>
        word != null &&
        word.type == .regular &&
        word.start < offset &&
        offset < word.end;
    final inside = isInside(previousWord)
        ? previousWord
        : isInside(nextWord)
        ? nextWord
        : null;

    // The end of the word that is farther from the start of the selection, or
    // the other side of that if the word belongs to it.
    final selectionStart = cursor.selectionStart;
    final int newColumn;
    if (selectionStart.containsPosition(position)) {
      newColumn = selectionStart.endColumn;
    } else if (position.isBeforeOrEqual(selectionStart.startPosition)) {
      final start = inside == null ? column : inside.start + 1;
      newColumn = selectionStart.containsPosition(Position(lineNumber, start))
          ? selectionStart.endColumn
          : start;
    } else {
      final end = inside == null ? column : inside.end + 1;
      newColumn = selectionStart.containsPosition(Position(lineNumber, end))
          ? selectionStart.startColumn
          : end;
    }

    return cursor.move(lineNumber, newColumn, 0, inSelectionMode: true);
  }
}

/// Moves over the parts of words, as in `camelCase` and `snake_case`, and
/// deletes them.
class const WordPartOperations(super.wordSeparators, super.model)
    extends WordOperations {
  Position _movePartLeft(Position position) {
    final Position(:lineNumber, :column) = position;
    if (column == 1) {
      return lineNumber > 1
          ? Position(lineNumber - 1, model.getLineMaxColumn(lineNumber - 1))
          : position;
    }

    final lineContent = model.getLineContent(lineNumber);
    for (var i = column - 1; i > 1; i--) {
      final left = lineContent.codeUnitAt(i - 2);
      final right = lineContent.codeUnitAt(i - 1);
      if (_endsAt(CharCode.underline, left, right) ||
          _endsAt(CharCode.dash, left, right) ||
          _startsCamelCasePart(lineContent, i, left, right)) {
        return Position(lineNumber, i);
      }
    }

    return Position(lineNumber, 1);
  }

  Position _movePartRight(Position position) {
    final Position(:lineNumber, :column) = position;
    final maxColumn = model.getLineMaxColumn(lineNumber);
    if (column == maxColumn) {
      return lineNumber < model.lineCount
          ? Position(lineNumber + 1, 1)
          : position;
    }

    final lineContent = model.getLineContent(lineNumber);
    for (var i = column + 1; i < maxColumn; i++) {
      final left = lineContent.codeUnitAt(i - 2);
      final right = lineContent.codeUnitAt(i - 1);
      if (_endsAt(CharCode.underline, right, left) ||
          _endsAt(CharCode.dash, right, left) ||
          _startsCamelCasePart(lineContent, i, left, right)) {
        return Position(lineNumber, i);
      }
    }

    return Position(lineNumber, maxColumn);
  }

  /// Whether a row of [separator], as in snake_case or kebab-case, is on the
  /// side of [inside] and not on that of [outside].
  static bool _endsAt(int separator, int inside, int outside) =>
      inside == separator && outside != separator;

  /// Whether a part of a word in camelCase starts at [column].
  static bool _startsCamelCasePart(
    String lineContent,
    int column,
    int left,
    int right,
  ) {
    bool isLowerOrDigit(int charCode) =>
        strings.isLowerAsciiLetter(charCode) || strings.isAsciiDigit(charCode);

    if (!strings.isUpperAsciiLetter(right)) return false;
    return isLowerOrDigit(left) ||
        // thisIsACamelCaseWithOneLetterWords
        strings.isUpperAsciiLetter(left) &&
            column < lineContent.length &&
            isLowerOrDigit(lineContent.codeUnitAt(column));
  }

  Range _deletePart(
    Selection selection,
    Position Function(Position position) move,
  ) {
    if (!selection.isEmpty) return selection;
    final position = selection.position;
    return Range.fromPositions(position, move(position));
  }

  Range deleteWordPartLeft(Selection selection, DeleteWordContext context) => [
    ?deleteWordLeft(selection, context, .wordStart),
    ?deleteWordLeft(selection, context, .wordEnd),
    _deletePart(selection, _movePartLeft),
  ].reduce((a, b) => Range.compareRangesUsingEnds(a, b) > 0 ? a : b);

  Range deleteWordPartRight(Selection selection, DeleteWordContext context) => [
    ?deleteWordRight(selection, context, .wordStart),
    ?deleteWordRight(selection, context, .wordEnd),
    _deletePart(selection, _movePartRight),
  ].reduce((a, b) => Range.compareRangesUsingStarts(a, b) <= 0 ? a : b);

  Position moveWordPartLeft(
    Position position, {
    required bool hasMulticursor,
  }) => [
    moveWordLeft(position, .wordStart, hasMulticursor: hasMulticursor),
    moveWordLeft(position, .wordEnd, hasMulticursor: hasMulticursor),
    _movePartLeft(position),
  ].reduce((a, b) => a.compareTo(b) > 0 ? a : b);

  Position moveWordPartRight(Position position) => [
    moveWordRight(position, .wordStart),
    moveWordRight(position, .wordEnd),
    _movePartRight(position),
  ].reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
}

/// The word at [position], with the separators that the user has chosen.
WordAtPosition? getConfiguredWordAtPosition(
  CursorConfiguration config,
  ICursorSimpleModel model,
  Position position,
) => WordOperations(
  .forSeparators(config.wordSeparators, config.wordSegmenterLocales),
  model,
).getWordAtPosition(position);
