import '../../base/common/arrays.dart';
import '../../base/common/event.dart';
import 'core/position.dart';
import 'core/range.dart';
import 'languages/supports/language_brackets_configuration.dart';
import 'model/bracket_pairs_text_model_part/bracket_pairs_tree/ast.dart';

/// The part of a text model that knows its brackets.
abstract interface class IBracketPairsTextModelPart {
  /// Whether a tree of the brackets is there, so that an answer needs no search
  /// through the text. The first question makes it, unless the text is too long.
  bool get hasTree;

  /// Is fired when bracket pairs change, either due to a text or a settings
  /// change.
  Event<void> get onDidChange;

  /// Gets all bracket pairs that intersect the given range.
  /// The result is sorted by the start position.
  CallbackIterable<BracketPairInfo> getBracketPairsInRange(Range range);

  /// Gets all bracket pairs that intersect the given range.
  /// The result is sorted by the start position.
  CallbackIterable<BracketPairWithMinIndentationInfo>
  getBracketPairsInRangeWithMinIndentation(Range range);

  /// Gets all brackets that intersect [range], or with [onlyColorizedBrackets],
  /// which is false without a value, those that get a color. The others then do
  /// not count for the level of a bracket either.
  CallbackIterable<BracketInfo> getBracketsInRange(
    Range range, {
    bool onlyColorizedBrackets,
  });

  /// Returns whether an unmatched closing bracket for [openingBracket] starts
  /// at or after [position].
  /// Returns false when token-aware bracket data is unavailable.
  bool hasUnmatchedClosingBracketAfter(
    Position position,
    String openingBracket,
  );

  /// Find the matching bracket of [bracket] up from [position], counting
  /// brackets.
  ///
  /// Returns the range of the matching bracket, or null if the bracket match
  /// was not found.
  Range? findMatchingBracketUp(
    String bracket,
    Position position, [
    Duration? maxDuration,
  ]);

  /// Find the first bracket in the model before [position].
  ///
  /// Returns null if there are no more brackets before [position].
  FoundBracket? findPrevBracket(Position position);

  /// Find the first bracket in the model after [position].
  ///
  /// Returns null if there are no more brackets after [position].
  FoundBracket? findNextBracket(Position position);

  /// Find the enclosing brackets that contain [position].
  ///
  /// As upstream, the opening bracket is the first one only when the model has
  /// a tree of brackets. Otherwise the closing one is.
  (Range, Range)? findEnclosingBrackets(
    Position position, [
    Duration? maxDuration,
  ]);

  /// All pairs of brackets with [position] between them, the innermost first.
  /// The first one of each is the opening bracket.
  ///
  /// [maxDuration] ends the search in a text that is too long for a tree, which
  /// has then found only the inner ones.
  List<(Range, Range)> getPairsAround(
    Position position, [
    Duration? maxDuration,
  ]);

  /// If [position] is on top or near a bracket, find the matching bracket of
  /// that bracket and return the ranges of both brackets.
  ///
  /// As upstream, the opening bracket is the first one only when the model has
  /// a tree of brackets. Otherwise it is the one at [position].
  (Range, Range)? matchBracket(Position position, [Duration? maxDuration]);

  /// The brackets of [matchBracket], or if there are none those of
  /// [findEnclosingBrackets], found together. [maxDuration] is for both.
  ({(Range, Range) pair, bool isAtPosition})? matchOrFindEnclosingBrackets(
    Position position, [
    Duration? maxDuration,
  ]);
}

class const FoundBracket({
  required final Range range,
  required final BracketKind bracketInfo,
});

class const BracketInfo({
  required final Range range,

  /// 0-based level
  required final int nestingLevel,
  required final int nestingLevelOfEqualBracketType,
  required final bool isInvalid,
});

class const BracketPairInfo({
  required final Range range,
  required final Range openingBracketRange,

  /// Null if the pair is not closed.
  required final Range? closingBracketRange,

  /// 0-based
  required final int nestingLevel,
  required final int nestingLevelOfEqualBracketType,
  required final PairAstNode _bracketPairNode,
}) {
  OpeningBracketKind get openingBracketInfo =>
      _bracketPairNode.openingBracket.bracketInfo as OpeningBracketKind;

  ClosingBracketKind? get closingBracketInfo =>
      _bracketPairNode.closingBracket?.bracketInfo as ClosingBracketKind?;
}

class const BracketPairWithMinIndentationInfo({
  required super.range,
  required super.openingBracketRange,
  required super.closingBracketRange,
  required super.nestingLevel,
  required super.nestingLevelOfEqualBracketType,
  required super.bracketPairNode,

  /// -1 if not requested, otherwise the size of the minimum indentation in the
  /// bracket pair in terms of visible columns.
  required final int minVisibleColumnIndentation,
}) extends BracketPairInfo;
