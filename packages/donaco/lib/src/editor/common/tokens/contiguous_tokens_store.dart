import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../core/position.dart';
import '../core/range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../model.dart';
import '../model/fixed_array.dart';
import 'contiguous_multiline_tokens.dart';
import 'contiguous_tokens_editing.dart';
import 'line_tokens.dart';
import 'token_blocks.dart';

/// Represents contiguous tokens in a text model.
class ContiguousTokensStore(final ILanguageIdCodec _languageIdCodec) {
  /// Where the tokens of each line are: their place in [_blocks], or one of
  ///
  /// - [_unknown] when they are not known
  /// - [_emptyLine] for an empty line
  /// - `-1 - length` for one default token of the [_languageId], which ends at
  ///   that length. It is less than that of [_sharedTokens].
  FixedInt32Array _places = FixedInt32Array();
  TokenBlocks _blocks = TokenBlocks();
  LanguageId _languageId = .nullLanguage;

  static const _unknown = 0;
  static const _emptyLine = 1;

  /// The next line that [_tidy] looks at, or null when it has nothing to do.
  int? _nextLineToTidy;

  void flush() {
    _places = FixedInt32Array();
    _blocks = TokenBlocks();
    _nextLineToTidy = null;
  }

  @visibleForTesting
  TokenBlocks get debugBlocks => _blocks;

  /// The place in [debugBlocks] of the tokens of a line, if it has any there.
  @visibleForTesting
  int debugPlaceOf(int lineIndex) => _places[lineIndex];

  bool get hasTokens => _places.length > 0;

  /// Returns the tokens of a line with the text [lineText].
  LineTokens getTokens(
    String topLevelLanguageId,
    int lineIndex,
    String lineText,
  ) {
    final place = _places[lineIndex];
    if (place > _emptyLine) {
      _blocks.giveOut(place);
      return LineTokens.inBlock(
        _blocks.blockOf(place),
        _blocks.startOf(place),
        _blocks.countOf(place),
        lineText,
        _languageIdCodec,
      );
    }
    return LineTokens(
      place < 0
          ? _sharedDefaultTokens(_languageId, -1 - place)
          : _sharedDefaultTokens(
              _languageIdCodec.encodeLanguageId(topLevelLanguageId),
              lineText.length,
            ),
      lineText,
      _languageIdCodec,
    );
  }

  /// The tokens of [_sharedDefaultTokens] by the length of the line, or null
  /// where nobody asked for them, and their language.
  ///
  /// All stores share them, because they take more than the tokens of a small
  /// file.
  static final _sharedTokens = List<Uint32List?>.filled(256, null);
  static LanguageId _sharedTokensLanguageId = .nullLanguage;

  /// As [_defaultTokens], but the lines of one length share a list, which must
  /// not change.
  ///
  /// A file that opens has no tokens yet, and the first tree of brackets asks
  /// for those of all its lines. A new list for each takes long on the web.
  Uint32List _sharedDefaultTokens(LanguageId languageId, int lineTextLength) {
    if (lineTextLength >= _sharedTokens.length) {
      return _defaultTokens(languageId, lineTextLength);
    }
    if (languageId != _sharedTokensLanguageId) {
      _sharedTokens.fillRange(0, _sharedTokens.length, null);
      _sharedTokensLanguageId = languageId;
    }
    return _sharedTokens[lineTextLength] ??= _defaultTokens(
      languageId,
      lineTextLength,
    );
  }

  Uint32List _massageTokens(
    LanguageId topLevelLanguageId,
    int lineTextLength,
    Uint32List? tokens,
  ) {
    final hasTokens = tokens != null && tokens.isNotEmpty;

    if (lineTextLength == 0) {
      final hasDifferentLanguageId =
          hasTokens &&
          TokenMetadata(tokens[1]).languageId != topLevelLanguageId;
      if (!hasDifferentLanguageId) {
        return kEmptyLineTokens;
      }
    }

    if (!hasTokens) {
      return _sharedDefaultTokens(topLevelLanguageId, lineTextLength);
    }

    // Ensure the last token covers the end of the text
    tokens[tokens.length - 2] = lineTextLength;
    return tokens;
  }

  /// Stores [tokens] for a line, and changes them so that they end with its
  /// text. Returns whether the line had others before.
  bool setTokens(
    String topLevelLanguageId,
    int lineIndex,
    int lineTextLength,
    Uint32List? tokens,
  ) {
    final languageId = _languageIdCodec.encodeLanguageId(topLevelLanguageId);
    if (!hasTokens) {
      _languageId = languageId;
    }
    tokens = _massageTokens(languageId, lineTextLength, tokens);
    final place = _places[lineIndex];
    if (_isEqual(place, tokens)) {
      return false;
    }
    final count = tokens.length >>> 1;
    if (place > _emptyLine &&
        count == _blocks.countOf(place) &&
        _blocks.canChange(place)) {
      _blocks.copy(place, 0, tokens, 0, count);
    } else {
      _free(place);
      _places[lineIndex] = _store(tokens, 0, count);
    }
    _tidy();
    return true;
  }

  /// Whether the tokens at [place] are known and equal to [tokens].
  bool _isEqual(int place, Uint32List tokens) {
    if (place <= _emptyLine) {
      return switch (place) {
        _unknown => false,
        _emptyLine => tokens.isEmpty,
        _ =>
          tokens.length == 2 &&
              tokens[0] == -1 - place &&
              tokens[1] == _defaultMetadata(_languageId),
      };
    }
    if (_blocks.countOf(place) << 1 != tokens.length) {
      return false;
    }
    final block = _blocks.blockOf(place);
    final start = _blocks.startOf(place);
    for (var i = 0; i < tokens.length; i++) {
      if (block[start + i] != tokens[i]) {
        return false;
      }
    }
    return true;
  }

  /// The tokens at [place], of which there is at least one: a list, where in it
  /// they start, and their number.
  (Uint32List, int, int) _tokensAt(int place) => switch (place) {
    < 0 => (_sharedDefaultTokens(_languageId, -1 - place), 0, 1),
    _ => (
      _blocks.blockOf(place),
      _blocks.startOf(place),
      _blocks.countOf(place),
    ),
  };

  /// Returns a place with a copy of the [count] tokens that start at [start] in
  /// [tokens].
  int _store(Uint32List tokens, int start, int count) {
    if (count == 0) {
      return _emptyLine;
    }
    if (count == 1 &&
        tokens[start] < _sharedTokens.length &&
        tokens[start + 1] == _defaultMetadata(_languageId)) {
      return -1 - tokens[start];
    }
    return _blocks.add(tokens, start, count);
  }

  void _free(int place) {
    if (place > _emptyLine) {
      _blocks.free(place);
    }
  }

  /// Takes some lines out of blocks with much waste, when there is too much of
  /// it.
  ///
  /// Each change of the tokens does a few, so that none takes long. An edit can
  /// move a line past [_nextLineToTidy]. It only keeps its block until all are
  /// looked at again.
  void _tidy() {
    var line = _nextLineToTidy;
    if (line == null) {
      if (!_blocks.isWasteful) {
        return;
      }
      line = 0;
    }
    final end = math.min(line + _linesToTidy, _places.length);
    for (; line! < end; line++) {
      final place = _places[line];
      if (place > _emptyLine && _blocks.isSparse(place)) {
        _places[line] = _blocks.move(place);
      }
    }
    _nextLineToTidy = end == _places.length ? null : end;
  }

  static const _linesToTidy = 16;

  /// Moves the tokens as the replacement of [range] by a text does.
  void acceptEdit(
    Range range, {
    required int eolCount,
    required int firstLineLength,
  }) {
    _acceptDeleteRange(range);
    _acceptInsertText(range.startPosition, eolCount, firstLineLength);
    _tidy();
  }

  void _acceptDeleteRange(Range range) {
    final firstLineIndex = range.startLineNumber - 1;
    if (firstLineIndex >= _places.length) {
      return;
    }

    if (range.startLineNumber == range.endLineNumber) {
      _places[firstLineIndex] = _delete(
        _places[firstLineIndex],
        range.startColumn - 1,
        range.endColumn - 1,
      );
      return;
    }

    // Take remaining text on last line and append it to remaining text on first
    // line
    final lastLineIndex = range.endLineNumber - 1;
    final lastPlace = _places[lastLineIndex];
    _places[firstLineIndex] = _join(
      _deleteEnding(_places[firstLineIndex], range.startColumn - 1),
      _delete(lastPlace, 0, range.endColumn - 1),
    );

    // Delete middle lines, and the last one, whose tokens the first one has now
    final end = math.min(lastLineIndex, _places.length);
    for (var i = range.startLineNumber; i < end; i++) {
      _free(_places[i]);
    }
    _places.replace(
      range.startLineNumber,
      range.endLineNumber - range.startLineNumber,
      0,
    );
  }

  /// Deletes the characters from [fromChIndex] to [toChIndex] from the tokens at
  /// [place], and returns the place of the rest.
  int _delete(int place, int fromChIndex, int toChIndex) {
    if (place == _unknown || place == _emptyLine || fromChIndex == toChIndex) {
      return place;
    }
    if (place < 0) {
      final length = -1 - place;
      return toChIndex < length
          ? place + (toChIndex - fromChIndex)
          : fromChIndex == 0
          ? _emptyLine
          : _placeOfDefaultToken(fromChIndex);
    }
    place = _changeable(place);
    final count = _blocks.countOf(place);
    final newCount = deleteTokens(
      _blocks.blockOf(place),
      _blocks.startOf(place),
      count,
      fromChIndex,
      toChIndex,
    );
    if (newCount == 0) {
      _blocks.free(place);
      return _emptyLine;
    }
    if (newCount < count) {
      _blocks.shorten(place, newCount);
    }
    return place;
  }

  /// Returns the place of the tokens at [place], or of a copy when somebody has
  /// got them.
  int _changeable(int place) =>
      _blocks.canChange(place) ? place : _blocks.move(place);

  int _deleteEnding(int place, int fromChIndex) {
    if (place == _unknown || place == _emptyLine) {
      return place;
    }
    final (list, start, count) = _tokensAt(place);
    return _delete(place, fromChIndex, list[start + (count << 1) - 2]);
  }

  /// Returns the place of the tokens of the line that those at [place] and
  /// [otherPlace] make together.
  int _join(int place, int otherPlace) {
    if (otherPlace == _emptyLine) {
      return place;
    }
    if (place == _emptyLine) {
      return otherPlace;
    }
    if (place == _unknown || otherPlace == _unknown) {
      // cannot determine combined line length...
      _free(place);
      _free(otherPlace);
      return _unknown;
    }

    final (tokens, start, count) = _tokensAt(place);
    final (otherTokens, otherStart, otherCount) = _tokensAt(otherPlace);
    final result = _blocks.allocate(count + otherCount);
    _blocks
      ..copy(result, 0, tokens, start, count)
      ..copy(result, count, otherTokens, otherStart, otherCount);
    final list = _blocks.blockOf(result);
    final middle = _blocks.startOf(result) + (count << 1);
    final end = middle + (otherCount << 1);
    final delta = list[middle - 2];
    for (var i = middle; i < end; i += 2) {
      list[i] += delta;
    }
    _free(place);
    _free(otherPlace);
    return result;
  }

  void _acceptInsertText(Position position, int eolCount, int firstLineLength) {
    if (eolCount == 0 && firstLineLength == 0) {
      // Nothing to insert
      return;
    }

    final lineIndex = position.lineNumber - 1;
    if (lineIndex >= _places.length) {
      return;
    }

    var place = _places[lineIndex];
    if (eolCount > 0) {
      place = _deleteEnding(place, position.column - 1);
      _places.replace(position.lineNumber, 0, eolCount);
    }
    if (place < 0) {
      place = _placeOfDefaultToken(-1 - place + firstLineLength);
    } else if (place > _emptyLine) {
      place = _changeable(place);
      insertIntoTokens(
        _blocks.blockOf(place),
        _blocks.startOf(place),
        _blocks.countOf(place),
        position.column - 1,
        firstLineLength,
      );
    }
    _places[lineIndex] = place;
  }

  int _placeOfDefaultToken(int length) =>
      _store(_sharedDefaultTokens(_languageId, length), 0, 1);

  /// Stores the tokens of all lines of [tokens], and returns the line numbers
  /// from the first to the last change of each element that changed something.
  List<({int fromLineNumber, int toLineNumber})> setMultilineTokens(
    List<ContiguousMultilineTokens> tokens,
    ITextModel textModel,
  ) {
    final ranges = <({int fromLineNumber, int toLineNumber})>[];
    for (final element in tokens) {
      int? minChangedLineNumber;
      for (
        var lineNumber = element.startLineNumber;
        lineNumber <= element.endLineNumber;
        lineNumber++
      ) {
        final lineHasChange = setTokens(
          textModel.languageId,
          lineNumber - 1,
          textModel.getLineLength(lineNumber),
          element.getLineTokens(lineNumber),
        );
        if (lineHasChange) {
          minChangedLineNumber ??= lineNumber;
        }
      }
      if (minChangedLineNumber != null) {
        ranges.add((
          fromLineNumber: minChangedLineNumber,
          toLineNumber: element.endLineNumber,
        ));
      }
    }
    return ranges;
  }

  static Uint32List _defaultTokens(
    LanguageId topLevelLanguageId,
    int lineTextLength,
  ) => Uint32List(2)
    ..[0] = lineTextLength
    ..[1] = _defaultMetadata(topLevelLanguageId);

  static int _defaultMetadata(LanguageId languageId) =>
      LineTokens.defaultTokenMetadata |
      // The language is in the lowest bits, at kLanguageIdOffset 0.
      languageId.value |
      // If there is no grammar, we just take a guess and try to match brackets.
      kBalancedBracketsMask;
}
