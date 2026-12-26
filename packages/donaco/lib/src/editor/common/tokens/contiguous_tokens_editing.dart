import 'dart:typed_data';

import 'line_tokens.dart';

// The functions of this file edit the tokens of one line, a list with the end
// offset and the metadata of each token in turn. An empty list stands for an
// empty line, and null for a line whose tokens are not known.
//
// They change the list they are given, also when they return a shorter one:
// only the result is of use afterwards.
//
// `deleteTokens` and `insertIntoTokens` do the same for tokens that are a part
// of a longer list.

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

  final count = deleteTokens(
    tokens,
    0,
    tokens.length >>> 1,
    fromChIndex,
    toChIndex,
  );
  return switch (count << 1) {
    0 => kEmptyLineTokens,
    final length when length == tokens.length => tokens,
    final length => tokens.sublist(0, length),
  };
}

/// Deletes the characters from [fromChIndex] to [toChIndex] from the [count]
/// tokens that start at [start] in [tokens], and returns how many are left.
///
/// There is at least one token.
int deleteTokens(
  Uint32List tokens,
  int start,
  int count,
  int fromChIndex,
  int toChIndex,
) {
  final end = start + (count << 1);

  // special case: deleting everything
  if (fromChIndex == 0 && tokens[end - 2] == toChIndex) {
    return 0;
  }

  final fromTokenIndex = LineTokens.findIndexInTokensArray(
    tokens,
    start,
    count,
    fromChIndex,
  );
  final from = start + (fromTokenIndex << 1);
  final fromTokenStartOffset = fromTokenIndex > 0 ? tokens[from - 2] : 0;
  final fromTokenEndOffset = tokens[from];
  final delta = toChIndex - fromChIndex;

  if (toChIndex < fromTokenEndOffset) {
    // the delete range is inside a single token
    for (var i = from; i < end; i += 2) {
      tokens[i] -= delta;
    }
    return count;
  }

  int dest;
  int lastEnd;
  if (fromTokenStartOffset != fromChIndex) {
    tokens[from] = fromChIndex;
    dest = from + 2;
    lastEnd = fromChIndex;
  } else {
    dest = from;
    lastEnd = fromTokenStartOffset;
  }

  for (var i = from + 2; i < end; i += 2) {
    final tokenEndOffset = tokens[i] - delta;
    if (tokenEndOffset > lastEnd) {
      tokens[dest++] = tokenEndOffset;
      tokens[dest++] = tokens[i + 1];
      lastEnd = tokenEndOffset;
    }
  }
  return (dest - start) >>> 1;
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

  insertIntoTokens(tokens, 0, tokens.length >>> 1, chIndex, textLength);
  return tokens;
}

/// Inserts [textLength] characters at [chIndex] into the [count] tokens that
/// start at [start] in [tokens].
void insertIntoTokens(
  Uint32List tokens,
  int start,
  int count,
  int chIndex,
  int textLength,
) {
  final index = LineTokens.findIndexInTokensArray(
    tokens,
    start,
    count,
    chIndex,
  );
  var from = start + (index << 1);
  if (index > 0 && tokens[from - 2] == chIndex) {
    from -= 2;
  }
  final end = start + (count << 1);
  for (var i = from; i < end; i += 2) {
    tokens[i] += textLength;
  }
}
