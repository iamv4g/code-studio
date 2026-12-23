import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../../base/common/strings.dart';
import '../../core/range.dart';
import '../language_configuration.dart';

typedef _InternalBracket = ({List<String> open, List<String> close});

/// Represents a grouping of colliding bracket pairs.
///
/// Most of the times this contains a single bracket pair,
/// but sometimes this contains multiple bracket pairs in cases
/// where the same string appears as a closing bracket for multiple
/// bracket pairs, or the same string appears an opening bracket for
/// multiple bracket pairs.
///
/// e.g. of a group containing a single pair:
///   open: ['{'], close: ['}']
///
/// e.g. of a group containing multiple pairs:
///   open: ['if', 'for'], close: ['end', 'end']
class RichEditBracket({
  required final String languageId,

  /// A 0-based consecutive unique identifier for this bracket pair.
  /// If a language has 5 bracket pairs, out of which 2 are grouped together,
  /// it is expected that the `index` goes from 0 to 4.
  required final int index,

  /// The open sequence for each bracket pair contained in this group.
  ///
  /// The open sequence at a specific index corresponds to the
  /// closing sequence at the same index.
  ///
  /// [ open[i], closed[i] ] represent a bracket pair.
  required final List<String> open,

  /// The close sequence for each bracket pair contained in this group.
  ///
  /// The close sequence at a specific index corresponds to the
  /// opening sequence at the same index.
  ///
  /// [ open[i], closed[i] ] represent a bracket pair.
  required final List<String> close,

  /// A regular expression that is useful to search for this bracket pair group
  /// in a string.
  ///
  /// This regular expression is built in a way that it is aware of the other
  /// bracket pairs defined for the language, so it might match brackets from
  /// other groups.
  required final RegExp forwardRegex,

  /// A regular expression that is useful to search for this bracket pair group
  /// in a string backwards.
  ///
  /// This regular expression is built in a way that it is aware of the other
  /// bracket pairs defined for the language, so it might match brackets from
  /// other groups.
  required final RegExp reversedRegex,
}) {
  final Set<String> _openSet = open.toSet();
  final Set<String> _closeSet = close.toSet();

  /// Check if the provided [text] is an open bracket in this group.
  bool isOpen(String text) => _openSet.contains(text);

  /// Check if the provided [text] is a close bracket in this group.
  bool isClose(String text) => _closeSet.contains(text);
}

/// Groups together brackets that have equal open or close sequences.
///
/// For example, if the following brackets are defined:
///   ['IF','END']
///   ['for','end']
///   ['{','}']
///
/// Then the grouped brackets would be:
///   { open: ['if', 'for'], close: ['end', 'end'] }
///   { open: ['{'], close: ['}'] }
List<_InternalBracket> _groupFuzzyBrackets(List<CharacterPair> pairs) {
  final brackets = [
    for (final (:open, :close) in pairs)
      (open: open.toLowerCase(), close: close.toLowerCase()),
  ];

  final group = [for (final (i, _) in brackets.indexed) i];

  bool areOverlapping(CharacterPair a, CharacterPair b) =>
      a.open == b.open ||
      a.open == b.close ||
      a.close == b.open ||
      a.close == b.close;

  void mergeGroups(int g1, int g2) {
    final newG = math.min(g1, g2);
    final oldG = math.max(g1, g2);
    for (final (i, g) in group.indexed) {
      if (g == oldG) {
        group[i] = newG;
      }
    }
  }

  // group together brackets that have the same open or the same close sequence
  for (final (i, a) in brackets.indexed) {
    for (final (j, b) in brackets.indexed.skip(i + 1)) {
      if (areOverlapping(a, b)) {
        mergeGroups(group[i], group[j]);
      }
    }
  }

  // A group has the number of its first bracket, so that this keeps the order.
  final result = <int, _InternalBracket>{};
  for (final (i, (:open, :close)) in brackets.indexed) {
    final (open: currentOpen, close: currentClose) = result[group[i]] ??= (
      open: [],
      close: [],
    );
    currentOpen.add(open);
    currentClose.add(close);
  }
  return result.values.toList();
}

class RichEditBrackets._({
  /// All groups of brackets defined for this language.
  required final List<RichEditBracket> brackets,

  /// All brackets of [brackets], each once.
  required List<String> pieces,
}) {
  factory(String languageId, List<CharacterPair> pairs) {
    final brackets = _groupFuzzyBrackets(pairs);
    return ._(
      brackets: [
        for (final (index, (:open, :close)) in brackets.indexed)
          () {
            final pieces = _withSuperstrings(brackets, index);
            return RichEditBracket(
              languageId: languageId,
              index: index,
              open: open,
              close: close,
              forwardRegex: createBracketOrRegExp(pieces),
              reversedRegex: _createReversedBracketOrRegExp(pieces),
            );
          }(),
      ],
      pieces: {
        for (final (:open, :close) in brackets) ...[...open, ...close],
      }.toList(),
    );
  }

  this {
    for (final bracket in brackets) {
      for (final open in bracket.open) {
        textIsBracket[open] = bracket;
        textIsOpenBracket[open] = true;
      }
      for (final close in bracket.close) {
        textIsBracket[close] = bracket;
        textIsOpenBracket[close] = false;
      }
    }
  }

  /// A regular expression that is useful to search for all bracket pairs in a
  /// string.
  ///
  /// e.g. for the bracket pairs:
  ///  ['{','}']
  ///  ['begin,'end']
  ///  ['for','end']
  /// the regex would look like:
  ///  /(\{)|(\})|(\bbegin\b)|(\bend\b)|(\bfor\b)/
  final RegExp forwardRegex = createBracketOrRegExp(pieces);

  /// A regular expression that is useful to search for all bracket pairs in a
  /// string backwards. See [findPrevBracketInRange].
  ///
  /// For the same example, the regex would look like:
  ///  /(\{)|(\})|(\bnigeb\b)|(\bdne\b)|(\brof\b)/
  final RegExp reversedRegex = _createReversedBracketOrRegExp(pieces);

  /// The length (i.e. str.length) for the longest bracket pair.
  final int maxBracketLength = pieces.fold(
    0,
    (length, piece) => math.max(length, piece.length),
  );

  /// A map useful for decoding a regex match and finding which bracket group was
  /// matched.
  final Map<String, RichEditBracket> textIsBracket = {};

  /// A set useful for decoding if a regex match is the open bracket of a bracket
  /// pair.
  final Map<String, bool> textIsOpenBracket = {};
}

/// Returns the brackets of a group and those of the other groups that contain
/// one of them, the longest first.
///
/// For example, if a language contains the following bracket pairs:
///   ['begin', 'end']
///   ['if', 'end if']
/// The two bracket pairs do not collide because no open or close brackets are
/// equal, so that they are two groups.
///
/// But there could be a situation where an occurrence of 'end if' is mistaken
/// for an occurrence of 'end'.
///
/// Therefore, for the bracket pair ['begin', 'end'], the regex will also target
/// 'end if'. The regex will be something like:
///   /(\bend if\b)|(\bend\b)|(\bif\b)/
List<String> _withSuperstrings(
  List<_InternalBracket> brackets,
  int currentIndex,
) {
  final (:open, :close) = brackets[currentIndex];
  final own = [...open, ...close];
  // search in all brackets for other brackets that are a superstring of these
  // brackets
  final pieces = {
    ...own,
    for (final str in own)
      for (final (i, (:open, :close)) in brackets.indexed)
        if (i != currentIndex)
          for (final other in [...open, ...close])
            if (other.contains(str)) other,
  }.toList();
  mergeSort(pieces, compare: (a, b) => a.length.compareTo(b.length));
  return pieces.reversed.toList();
}

/// Creates a regular expression that finds any of [pieces], those of letters
/// only as whole words.
RegExp createBracketOrRegExp(Iterable<String> pieces) => createRegExp(
  '(${pieces.map(_prepareBracketForRegExp).join(')|(')})',
  isRegex: true,
);

/// Creates the regular expression for [findPrevBracketInRange].
RegExp _createReversedBracketOrRegExp(Iterable<String> pieces) =>
    createBracketOrRegExp(pieces.map(_reverse));

String _prepareBracketForRegExp(String str) {
  // This bracket pair uses letters like e.g. "begin" - "end"
  final insertWordBoundaries = RegExp(r'^[\w ]+$').hasMatch(str);
  str = RegExp.escape(str);
  return insertWordBoundaries ? '\\b$str\\b' : str;
}

/// Returns the code units in reverse order.
String _reverse(String str) =>
    String.fromCharCodes(str.codeUnits.reversed.toList());

/// Finds the last bracket between two offsets of a line, with a regular
/// expression for the reversed text, as [RichEditBrackets.reversedRegex].
Range? findPrevBracketInRange(
  RegExp reversedBracketRegex,
  int lineNumber,
  String lineText,
  int startOffset,
  int endOffset,
) {
  final (start, end) = _clamp(lineText, startOffset, endOffset);
  // Because a RegExp does not support backwards search, we search forwards in a
  // reversed string with a reversed regex ;)
  final match = findFirstBracket(
    reversedBracketRegex,
    end - start,
    (length) => _reverse(lineText.substring(end - length, end)),
  );
  if (match == null) {
    return null;
  }
  final matchEnd = startOffset + end - start;
  return Range(
    lineNumber,
    matchEnd - match.end + 1,
    lineNumber,
    matchEnd - match.start + 1,
  );
}

/// Finds the first bracket in [text], which starts at [offset] of its line.
Range? findNextBracketInText(
  RegExp bracketRegex,
  int lineNumber,
  String text,
  int offset,
) => _toRange(bracketRegex.firstMatch(text), lineNumber, offset);

/// Finds the first bracket between two offsets of a line, with a regular
/// expression of [createBracketOrRegExp].
Range? findNextBracketInRange(
  RegExp bracketRegex,
  int lineNumber,
  String lineText,
  int startOffset,
  int endOffset,
) {
  final (start, end) = _clamp(lineText, startOffset, endOffset);
  final match = findFirstBracket(
    bracketRegex,
    end - start,
    (length) => lineText.substring(start, start + length),
  );
  return _toRange(match, lineNumber, startOffset);
}

Range? _toRange(RegExpMatch? match, int lineNumber, int offset) =>
    match == null || match.start == match.end
    ? null
    : Range(
        lineNumber,
        offset + match.start + 1,
        lineNumber,
        offset + match.end + 1,
      );

/// The offsets that JavaScript's `substring` uses for [start] and [end].
(int, int) _clamp(String text, int start, int end) {
  start = start.clamp(0, text.length);
  end = end.clamp(0, text.length);
  return (math.min(start, end), math.max(start, end));
}

/// Returns the first match of [bracketRegex] in a text of [length] code units,
/// of which [getStart] gives the first ones.
///
/// The expression only has the texts of brackets, escaped and perhaps between
/// `\b`, as one of [createBracketOrRegExp] or of `BracketTokens`. Another one
/// could match more than the part of the text that this looks at.
///
/// It takes more of the text only when it needs it, because the callers go
/// through a long line from bracket to bracket, each time up to its end.
RegExpMatch? findFirstBracket(
  RegExp bracketRegex,
  int length,
  String Function(int length) getStart,
) {
  // The pattern has each bracket, so that it is not shorter than any of them.
  // The character after one of letters also counts, because it can go on with
  // the word, but there the pattern has a `\b` more.
  final reach = bracketRegex.pattern.length;
  for (var part = 2 * reach; part < length; part *= 2) {
    final match = bracketRegex.firstMatch(getStart(part));
    if (match != null && match.start + reach <= part) {
      return match;
    }
  }
  return bracketRegex.firstMatch(getStart(length));
}
