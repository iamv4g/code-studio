import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../../../base/common/char_code.dart';
import '../core/misc/eol_counter.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../encoded_token_attributes.dart';
import '../model.dart';
import 'common.dart';

/// Represents sparse tokens over a contiguous range of lines.
class SparseMultilineTokens._(
  var int _startLineNumber,
  final _SparseMultilineTokensStorage _tokens,
) {
  /// Creates the tokens of a list with four numbers for each: its line, from
  /// [startLineNumber], the characters where it starts and ends, and its
  /// metadata.
  ///
  /// Edits change the list.
  new(int startLineNumber, Uint32List tokens)
    : this._(startLineNumber, _SparseMultilineTokensStorage(tokens));

  int _endLineNumber = _startLineNumber + _tokens.maxDeltaLine;

  /// (Inclusive) start line number for these tokens.
  int get startLineNumber => _startLineNumber;

  /// (Inclusive) end line number for these tokens.
  int get endLineNumber => _endLineNumber;

  @override
  String toString() => _tokens.toStringFrom(_startLineNumber);

  void _updateEndLineNumber() =>
      _endLineNumber = _startLineNumber + _tokens.maxDeltaLine;

  bool get isEmpty => _tokens.isEmpty;

  SparseLineTokens? getLineTokens(int lineNumber) =>
      _startLineNumber <= lineNumber && lineNumber <= _endLineNumber
      ? _tokens.getLineTokens(lineNumber - _startLineNumber)
      : null;

  /// The range of the tokens, or null without tokens.
  ///
  /// It starts in [startLineNumber] at the character of the first token, also
  /// when an edit has left that line without tokens.
  Range? get range {
    if (_tokens.isEmpty) {
      return null;
    }
    return Range(
      _startLineNumber,
      _tokens.startCharacter + 1,
      _startLineNumber + _tokens.maxDeltaLine,
      _tokens.endCharacter + 1,
    );
  }

  /// Removes the tokens that intersect or touch [range].
  void removeTokens(Range range) {
    final startLineIndex = range.startLineNumber - _startLineNumber;
    final endLineIndex = range.endLineNumber - _startLineNumber;

    _startLineNumber += _tokens.removeTokens(
      startLineIndex,
      range.startColumn - 1,
      endLineIndex,
      range.endColumn - 1,
    );
    _updateEndLineNumber();
  }

  /// Returns the tokens before and after [range], without those that intersect
  /// or touch it.
  ({SparseMultilineTokens before, SparseMultilineTokens after}) split(
    Range range,
  ) {
    final startLineIndex = range.startLineNumber - _startLineNumber;
    final endLineIndex = range.endLineNumber - _startLineNumber;

    final (:before, :after, :afterDeltaLine) = _tokens.split(
      startLineIndex,
      range.startColumn - 1,
      endLineIndex,
      range.endColumn - 1,
    );
    return (
      before: ._(_startLineNumber, before),
      after: ._(_startLineNumber + afterDeltaLine, after),
    );
  }

  void applyEdit(Range range, String text) {
    final (:eolCount, :firstLineLength, :lastLineLength, eol: _) = countEol(
      text,
    );
    acceptEdit(
      range,
      eolCount: eolCount,
      firstLineLength: firstLineLength,
      lastLineLength: lastLineLength,
      firstCharCode: text.isNotEmpty ? text.codeUnitAt(0) : CharCode.nul,
    );
  }

  /// Moves the tokens as the replacement of [range] by a text does.
  void acceptEdit(
    Range range, {
    required int eolCount,
    required int firstLineLength,
    required int lastLineLength,
    required int firstCharCode,
  }) {
    _acceptDeleteRange(range);
    _acceptInsertText(
      range.startPosition,
      eolCount: eolCount,
      firstLineLength: firstLineLength,
      lastLineLength: lastLineLength,
      firstCharCode: firstCharCode,
    );
    _updateEndLineNumber();
  }

  void _acceptDeleteRange(Range range) {
    if (range.isEmpty) {
      // Nothing to delete
      return;
    }

    final firstLineIndex = range.startLineNumber - _startLineNumber;
    final lastLineIndex = range.endLineNumber - _startLineNumber;

    if (lastLineIndex < 0) {
      // this deletion occurs entirely before this block, so we only need to
      // adjust line numbers
      final deletedLinesCount = lastLineIndex - firstLineIndex;
      _startLineNumber -= deletedLinesCount;
      return;
    }

    final tokenMaxDeltaLine = _tokens.maxDeltaLine;

    if (firstLineIndex > tokenMaxDeltaLine) {
      // this deletion occurs entirely after this block, so there is nothing to
      // do
      return;
    }

    if (firstLineIndex < 0 && lastLineIndex > tokenMaxDeltaLine) {
      // this deletion completely encompasses this block
      _startLineNumber = 0;
      _tokens.clear();
      return;
    }

    if (firstLineIndex < 0) {
      final deletedBefore = -firstLineIndex;
      _startLineNumber -= deletedBefore;

      _tokens.acceptDeleteRange(
        horizontalShiftForFirstLineTokens: range.startColumn - 1,
        startDeltaLine: 0,
        startCharacter: 0,
        endDeltaLine: lastLineIndex,
        endCharacter: range.endColumn - 1,
      );
    } else {
      _tokens.acceptDeleteRange(
        horizontalShiftForFirstLineTokens: 0,
        startDeltaLine: firstLineIndex,
        startCharacter: range.startColumn - 1,
        endDeltaLine: lastLineIndex,
        endCharacter: range.endColumn - 1,
      );
    }
  }

  void _acceptInsertText(
    Position position, {
    required int eolCount,
    required int firstLineLength,
    required int lastLineLength,
    required int firstCharCode,
  }) {
    if (eolCount == 0 && firstLineLength == 0) {
      // Nothing to insert
      return;
    }

    final lineIndex = position.lineNumber - _startLineNumber;

    if (lineIndex < 0) {
      // this insertion occurs before this block, so we only need to adjust line
      // numbers
      _startLineNumber += eolCount;
      return;
    }

    if (lineIndex > _tokens.maxDeltaLine) {
      // this insertion occurs after this block, so there is nothing to do
      return;
    }

    _tokens.acceptInsertText(
      lineIndex,
      position.column - 1,
      eolCount: eolCount,
      firstLineLength: firstLineLength,
      lastLineLength: lastLineLength,
      firstCharCode: firstCharCode,
    );
  }

  /// Limits the messages of [reportIfInvalid] to 10 times per minute.
  @visibleForTesting
  static RateLimiter rateLimiter = RateLimiter(10 / 60);

  /// Prints a message for tokens that are outside of the text of [model].
  void reportIfInvalid(ITextModel model) =>
      _tokens.reportIfInvalid(model, _startLineNumber);
}

/// The encoding of tokens is:
///  4*i    deltaLine (from `startLineNumber`)
///  4*i+1  startCharacter (from the line start)
///  4*i+2  endCharacter (from the line start)
///  4*i+3  metadata
class _SparseMultilineTokensStorage(final Uint32List _tokens) {
  int _tokenCount = _tokens.length ~/ 4;

  String toStringFrom(int startLineNumber) {
    final pieces = [
      for (var i = 0; i < _tokenCount; i++)
        '(${_getDeltaLine(i) + startLineNumber},'
            '${_getStartCharacter(i)}-${_getEndCharacter(i)})',
    ];
    return '[${pieces.join(',')}]';
  }

  /// The line of the last token, or -1 without tokens.
  int get maxDeltaLine => isEmpty ? -1 : _getDeltaLine(_tokenCount - 1);

  /// Where the first token starts.
  int get startCharacter => _getStartCharacter(0);

  /// Where the last token ends.
  int get endCharacter => _getEndCharacter(_tokenCount - 1);

  int _getDeltaLine(int tokenIndex) => _tokens[4 * tokenIndex];

  int _getStartCharacter(int tokenIndex) => _tokens[4 * tokenIndex + 1];

  int _getEndCharacter(int tokenIndex) => _tokens[4 * tokenIndex + 2];

  bool get isEmpty => _tokenCount == 0;

  SparseLineTokens? getLineTokens(int deltaLine) {
    var low = 0;
    var high = _tokenCount - 1;

    while (low < high) {
      final mid = low + (high - low) ~/ 2;
      final midDeltaLine = _getDeltaLine(mid);

      if (midDeltaLine < deltaLine) {
        low = mid + 1;
      } else if (midDeltaLine > deltaLine) {
        high = mid - 1;
      } else {
        var min = mid;
        while (min > low && _getDeltaLine(min - 1) == deltaLine) {
          min--;
        }
        var max = mid;
        while (max < high && _getDeltaLine(max + 1) == deltaLine) {
          max++;
        }
        return SparseLineTokens(.sublistView(_tokens, 4 * min, 4 * max + 4));
      }
    }

    if (_getDeltaLine(low) == deltaLine) {
      return SparseLineTokens(.sublistView(_tokens, 4 * low, 4 * low + 4));
    }

    return null;
  }

  void clear() => _tokenCount = 0;

  /// Removes the tokens that intersect or touch the range, and returns the line
  /// of the first token that is left, from which the others count now.
  int removeTokens(
    int startDeltaLine,
    int startChar,
    int endDeltaLine,
    int endChar,
  ) {
    final tokens = _tokens;
    var newTokenCount = 0;
    var hasDeletedTokens = false;
    var firstDeltaLine = 0;
    for (var i = 0; i < _tokenCount; i++) {
      final srcOffset = 4 * i;
      final tokenDeltaLine = tokens[srcOffset];
      final tokenStartCharacter = tokens[srcOffset + 1];
      final tokenEndCharacter = tokens[srcOffset + 2];
      final tokenMetadata = tokens[srcOffset + 3];

      if ((tokenDeltaLine > startDeltaLine ||
              (tokenDeltaLine == startDeltaLine &&
                  tokenEndCharacter >= startChar)) &&
          (tokenDeltaLine < endDeltaLine ||
              (tokenDeltaLine == endDeltaLine &&
                  tokenStartCharacter <= endChar))) {
        hasDeletedTokens = true;
      } else {
        if (newTokenCount == 0) {
          firstDeltaLine = tokenDeltaLine;
        }
        if (hasDeletedTokens) {
          // must move the token to the left
          final destOffset = 4 * newTokenCount;
          tokens[destOffset] = tokenDeltaLine - firstDeltaLine;
          tokens[destOffset + 1] = tokenStartCharacter;
          tokens[destOffset + 2] = tokenEndCharacter;
          tokens[destOffset + 3] = tokenMetadata;
        } else if (firstDeltaLine != 0) {
          // must adjust the delta line in place
          tokens[srcOffset] = tokenDeltaLine - firstDeltaLine;
        }
        newTokenCount++;
      }
    }

    _tokenCount = newTokenCount;

    return firstDeltaLine;
  }

  ({
    _SparseMultilineTokensStorage before,
    _SparseMultilineTokensStorage after,
    int afterDeltaLine,
  })
  split(int startDeltaLine, int startChar, int endDeltaLine, int endChar) {
    final tokens = _tokens;
    final aTokens = <int>[];
    final bTokens = <int>[];
    var destTokens = aTokens;
    var destFirstDeltaLine = 0;
    for (var i = 0; i < _tokenCount; i++) {
      final srcOffset = 4 * i;
      final tokenDeltaLine = tokens[srcOffset];
      final tokenStartCharacter = tokens[srcOffset + 1];
      final tokenEndCharacter = tokens[srcOffset + 2];
      final tokenMetadata = tokens[srcOffset + 3];

      if (tokenDeltaLine > startDeltaLine ||
          (tokenDeltaLine == startDeltaLine &&
              tokenEndCharacter >= startChar)) {
        if (tokenDeltaLine < endDeltaLine ||
            (tokenDeltaLine == endDeltaLine &&
                tokenStartCharacter <= endChar)) {
          // this token is touching the range
          continue;
        } else if (!identical(destTokens, bTokens)) {
          // this token is the first token after the range
          destTokens = bTokens;
          destFirstDeltaLine = tokenDeltaLine;
        }
      }

      destTokens
        ..add(tokenDeltaLine - destFirstDeltaLine)
        ..add(tokenStartCharacter)
        ..add(tokenEndCharacter)
        ..add(tokenMetadata);
    }

    return (
      before: _SparseMultilineTokensStorage(.fromList(aTokens)),
      after: _SparseMultilineTokensStorage(.fromList(bTokens)),
      afterDeltaLine: destFirstDeltaLine,
    );
  }

  void acceptDeleteRange({
    required int horizontalShiftForFirstLineTokens,
    required int startDeltaLine,
    required int startCharacter,
    required int endDeltaLine,
    required int endCharacter,
  }) {
    // This is a bit complex, here are the cases I used to think about this:
    //
    // 1. The token starts before the deletion range
    // 1a. The token is completely before the deletion range
    //               -----------
    //                          xxxxxxxxxxx
    // 1b. The token starts before, the deletion range ends after the token
    //               -----------
    //                      xxxxxxxxxxx
    // 1c. The token starts before, the deletion range ends precisely with the token
    //               ---------------
    //                      xxxxxxxx
    // 1d. The token starts before, the deletion range is inside the token
    //               ---------------
    //                    xxxxx
    //
    // 2. The token starts at the same position with the deletion range
    // 2a. The token starts at the same position, and ends inside the deletion range
    //               -------
    //               xxxxxxxxxxx
    // 2b. The token starts at the same position, and ends at the same position as the deletion range
    //               ----------
    //               xxxxxxxxxx
    // 2c. The token starts at the same position, and ends after the deletion range
    //               -------------
    //               xxxxxxx
    //
    // 3. The token starts inside the deletion range
    // 3a. The token is inside the deletion range
    //                -------
    //             xxxxxxxxxxxxx
    // 3b. The token starts inside the deletion range, and ends at the same position as the deletion range
    //                ----------
    //             xxxxxxxxxxxxx
    // 3c. The token starts inside the deletion range, and ends after the deletion range
    //                ------------
    //             xxxxxxxxxxx
    //
    // 4. The token starts after the deletion range
    //                  -----------
    //          xxxxxxxx
    //
    final tokens = _tokens;
    final deletedLineCount = endDeltaLine - startDeltaLine;
    var newTokenCount = 0;
    var hasDeletedTokens = false;
    for (var i = 0; i < _tokenCount; i++) {
      final srcOffset = 4 * i;
      var tokenDeltaLine = tokens[srcOffset];
      var tokenStartCharacter = tokens[srcOffset + 1];
      var tokenEndCharacter = tokens[srcOffset + 2];
      final tokenMetadata = tokens[srcOffset + 3];

      if (tokenDeltaLine < startDeltaLine ||
          (tokenDeltaLine == startDeltaLine &&
              tokenEndCharacter <= startCharacter)) {
        // 1a. The token is completely before the deletion range
        // => nothing to do
        newTokenCount++;
        continue;
      } else if (tokenDeltaLine == startDeltaLine &&
          tokenStartCharacter < startCharacter) {
        // 1b, 1c, 1d
        // => the token survives, but it needs to shrink
        if (tokenDeltaLine == endDeltaLine &&
            tokenEndCharacter > endCharacter) {
          // 1d. The token starts before, the deletion range is inside the token
          // => the token shrinks by the deletion character count
          tokenEndCharacter -= endCharacter - startCharacter;
        } else {
          // 1b. The token starts before, the deletion range ends after the
          //     token
          // 1c. The token starts before, the deletion range ends precisely with
          //     the token
          // => the token shrinks its ending to the deletion start
          tokenEndCharacter = startCharacter;
        }
      } else if (tokenDeltaLine == startDeltaLine &&
          tokenStartCharacter == startCharacter) {
        // 2a, 2b, 2c
        if (tokenDeltaLine == endDeltaLine &&
            tokenEndCharacter > endCharacter) {
          // 2c. The token starts at the same position, and ends after the
          //     deletion range
          // => the token shrinks by the deletion character count
          tokenEndCharacter -= endCharacter - startCharacter;
        } else {
          // 2a. The token starts at the same position, and ends inside the
          //     deletion range
          // 2b. The token starts at the same position, and ends at the same
          //     position as the deletion range
          // => the token is deleted
          hasDeletedTokens = true;
          continue;
        }
      } else if (tokenDeltaLine < endDeltaLine ||
          (tokenDeltaLine == endDeltaLine &&
              tokenStartCharacter < endCharacter)) {
        // 3a, 3b, 3c
        if (tokenDeltaLine == endDeltaLine &&
            tokenEndCharacter > endCharacter) {
          // 3c. The token starts inside the deletion range, and ends after the
          //     deletion range
          // => the token moves to continue right after the deletion
          tokenDeltaLine = startDeltaLine;
          tokenStartCharacter = startCharacter;
          tokenEndCharacter =
              tokenStartCharacter + (tokenEndCharacter - endCharacter);
        } else {
          // 3a. The token is inside the deletion range
          // 3b. The token starts inside the deletion range, and ends at the
          //     same position as the deletion range
          // => the token is deleted
          hasDeletedTokens = true;
          continue;
        }
      } else if (tokenDeltaLine > endDeltaLine) {
        // 4. (partial) The token starts after the deletion range, on a line
        //    below...
        if (deletedLineCount == 0 && !hasDeletedTokens) {
          // early stop, there is no need to walk all the tokens and do
          // nothing...
          newTokenCount = _tokenCount;
          break;
        }
        tokenDeltaLine -= deletedLineCount;
      } else {
        // 4. (continued) The token starts after the deletion range, on the last
        //    line where a deletion occurs
        if (tokenDeltaLine == 0) {
          tokenStartCharacter += horizontalShiftForFirstLineTokens;
          tokenEndCharacter += horizontalShiftForFirstLineTokens;
        }
        tokenDeltaLine -= deletedLineCount;
        tokenStartCharacter -= endCharacter - startCharacter;
        tokenEndCharacter -= endCharacter - startCharacter;
      }

      final destOffset = 4 * newTokenCount;
      tokens[destOffset] = tokenDeltaLine;
      tokens[destOffset + 1] = tokenStartCharacter;
      tokens[destOffset + 2] = tokenEndCharacter;
      tokens[destOffset + 3] = tokenMetadata;
      newTokenCount++;
    }

    _tokenCount = newTokenCount;
  }

  void acceptInsertText(
    int deltaLine,
    int character, {
    required int eolCount,
    required int firstLineLength,
    required int lastLineLength,
    required int firstCharCode,
  }) {
    // Here are the cases I used to think about this:
    //
    // 1. The token is completely before the insertion point
    //            -----------   |
    // 2. The token ends precisely at the insertion point
    //            -----------|
    // 3. The token contains the insertion point
    //            -----|------
    // 4. The token starts precisely at the insertion point
    //            |-----------
    // 5. The token is completely after the insertion point
    //            |   -----------
    //
    final isInsertingPreciselyOneWordCharacter =
        eolCount == 0 &&
        firstLineLength == 1 &&
        switch (firstCharCode) {
          >= CharCode.digit0 && <= CharCode.digit9 ||
          >= CharCode.upperA && <= CharCode.upperZ ||
          >= CharCode.lowerA && <= CharCode.lowerZ => true,
          _ => false,
        };
    final tokens = _tokens;
    for (var i = 0; i < _tokenCount; i++) {
      final offset = 4 * i;
      var tokenDeltaLine = tokens[offset];
      var tokenStartCharacter = tokens[offset + 1];
      var tokenEndCharacter = tokens[offset + 2];

      if (tokenDeltaLine < deltaLine ||
          (tokenDeltaLine == deltaLine && tokenEndCharacter < character)) {
        // 1. The token is completely before the insertion point
        // => nothing to do
        continue;
      } else if (tokenDeltaLine == deltaLine &&
          tokenEndCharacter == character) {
        // 2. The token ends precisely at the insertion point
        // => expand the end character only if inserting precisely one character
        //    that is a word character
        if (isInsertingPreciselyOneWordCharacter) {
          tokenEndCharacter += 1;
        } else {
          continue;
        }
      } else if (tokenDeltaLine == deltaLine &&
          tokenStartCharacter < character) {
        // 3. The token contains the insertion point
        if (eolCount == 0) {
          // => just expand the end character
          tokenEndCharacter += firstLineLength;
        } else {
          // => cut off the token
          tokenEndCharacter = character;
        }
      } else {
        // 4. or 5.
        if (tokenDeltaLine == deltaLine && tokenStartCharacter == character) {
          // 4. The token starts precisely at the insertion point
          // => grow the token (by keeping its start constant) only if inserting
          //    precisely one character that is a word character
          // => otherwise behave as in case 5.
          if (isInsertingPreciselyOneWordCharacter) {
            continue;
          }
        }
        // => the token must move and keep its size constant
        if (tokenDeltaLine == deltaLine) {
          tokenDeltaLine += eolCount;
          // this token is on the line where the insertion is taking place
          if (eolCount == 0) {
            tokenStartCharacter += firstLineLength;
            tokenEndCharacter += firstLineLength;
          } else {
            final tokenLength = tokenEndCharacter - tokenStartCharacter;
            tokenStartCharacter =
                lastLineLength + (tokenStartCharacter - character);
            tokenEndCharacter = tokenStartCharacter + tokenLength;
          }
        } else {
          tokenDeltaLine += eolCount;
        }
      }

      tokens[offset] = tokenDeltaLine;
      tokens[offset + 1] = tokenStartCharacter;
      tokens[offset + 2] = tokenEndCharacter;
    }
  }

  void reportIfInvalid(ITextModel model, int startLineNumber) {
    for (var i = 0; i < _tokenCount; i++) {
      final lineNumber = _getDeltaLine(i) + startLineNumber;
      final problem = lineNumber < 1
          ? 'lineNumber < 1'
          : lineNumber > model.lineCount
          ? 'lineNumber > model.lineCount'
          : _getEndCharacter(i) > model.getLineLength(lineNumber)
          ? 'end character > model.getLineLength(lineNumber)'
          : null;
      if (problem != null) {
        SparseMultilineTokens.rateLimiter.runIfNotLimited(
          // Upstream logs it to the console, also in a release.
          // ignore: avoid_print
          () => print('Invalid Semantic Tokens Data From Extension: $problem'),
        );
      }
    }
  }
}

/// The sparse tokens of one line.
class SparseLineTokens(final Uint32List _tokens) {
  int get count => _tokens.length ~/ 4;

  int getStartCharacter(int tokenIndex) => _tokens[4 * tokenIndex + 1];

  int getEndCharacter(int tokenIndex) => _tokens[4 * tokenIndex + 2];

  TokenMetadata getMetadata(int tokenIndex) =>
      TokenMetadata(_tokens[4 * tokenIndex + 3]);
}
