import 'dart:typed_data';

import 'line_tokens.dart';

// The functions of this file edit the tokens of one line, a list with the end
// offset and the metadata of each token in turn. An empty list stands for an
// empty line, and null for a line whose tokens are not known.
//
// They change the list they are given, also when they return a shorter one:
// only the result is of use afterwards.

/// The tokens of an empty line.
final kEmptyLineTokens = Uint32List(0);

/// Deletes the characters before [toChIndex].
Uint32List? deleteLineTokensBeginning(Uint32List? lineTokens, int toChIndex) =>
    deleteLineTokens(lineTokens, 0, toChIndex);

/// Deletes the characters from [fromChIndex] on.
Uint32List? deleteLineTokensEnding(Uint32List? lineTokens, int fromChIndex) {
  if (lineTokens == null || lineTokens.isEmpty) {
    return lineTokens;
  }

  final lineTextLength = lineTokens[lineTokens.length - 2];
  return deleteLineTokens(lineTokens, fromChIndex, lineTextLength);
}

/// Deletes the characters from [fromChIndex] to [toChIndex].
Uint32List? deleteLineTokens(
  Uint32List? tokens,
  int fromChIndex,
  int toChIndex,
) {
  if (tokens == null || tokens.isEmpty || fromChIndex == toChIndex) {
    return tokens;
  }

  final tokensCount = tokens.length >>> 1;

  // special case: deleting everything
  if (fromChIndex == 0 && tokens[tokens.length - 2] == toChIndex) {
    return kEmptyLineTokens;
  }

  final fromTokenIndex = LineTokens.findIndexInTokensArray(tokens, fromChIndex);
  final fromTokenStartOffset = fromTokenIndex > 0
      ? tokens[(fromTokenIndex - 1) << 1]
      : 0;
  final fromTokenEndOffset = tokens[fromTokenIndex << 1];
  final delta = toChIndex - fromChIndex;

  if (toChIndex < fromTokenEndOffset) {
    // the delete range is inside a single token
    for (var i = fromTokenIndex; i < tokensCount; i++) {
      tokens[i << 1] -= delta;
    }
    return tokens;
  }

  int dest;
  int lastEnd;
  if (fromTokenStartOffset != fromChIndex) {
    tokens[fromTokenIndex << 1] = fromChIndex;
    dest = (fromTokenIndex + 1) << 1;
    lastEnd = fromChIndex;
  } else {
    dest = fromTokenIndex << 1;
    lastEnd = fromTokenStartOffset;
  }

  for (
    var tokenIndex = fromTokenIndex + 1;
    tokenIndex < tokensCount;
    tokenIndex++
  ) {
    final tokenEndOffset = tokens[tokenIndex << 1] - delta;
    if (tokenEndOffset > lastEnd) {
      tokens[dest++] = tokenEndOffset;
      tokens[dest++] = tokens[(tokenIndex << 1) + 1];
      lastEnd = tokenEndOffset;
    }
  }

  if (dest == tokens.length) {
    // nothing to trim
    return tokens;
  }

  return tokens.sublist(0, dest);
}

/// Returns the tokens of the line that [lineTokens] and [otherTokens] make
/// together.
Uint32List? joinLineTokens(Uint32List? lineTokens, Uint32List? otherTokens) {
  if (otherTokens != null && otherTokens.isEmpty) {
    return lineTokens;
  }
  if (lineTokens != null && lineTokens.isEmpty) {
    return otherTokens;
  }
  if (lineTokens == null || otherTokens == null) {
    // cannot determine combined line length...
    return null;
  }

  final result = Uint32List(lineTokens.length + otherTokens.length)
    ..setAll(0, lineTokens)
    ..setAll(lineTokens.length, otherTokens);
  final delta = lineTokens[lineTokens.length - 2];
  for (var i = lineTokens.length; i < result.length; i += 2) {
    result[i] += delta;
  }
  return result;
}

/// Inserts [textLength] characters at [chIndex].
Uint32List? insertIntoLineTokens(
  Uint32List? tokens,
  int chIndex,
  int textLength,
) {
  if (tokens == null || tokens.isEmpty) {
    // nothing to do
    return tokens;
  }

  final tokensCount = tokens.length >>> 1;

  var fromTokenIndex = LineTokens.findIndexInTokensArray(tokens, chIndex);
  if (fromTokenIndex > 0) {
    final fromTokenStartOffset = tokens[(fromTokenIndex - 1) << 1];
    if (fromTokenStartOffset == chIndex) {
      fromTokenIndex--;
    }
  }
  for (
    var tokenIndex = fromTokenIndex;
    tokenIndex < tokensCount;
    tokenIndex++
  ) {
    tokens[tokenIndex << 1] += textLength;
  }
  return tokens;
}
