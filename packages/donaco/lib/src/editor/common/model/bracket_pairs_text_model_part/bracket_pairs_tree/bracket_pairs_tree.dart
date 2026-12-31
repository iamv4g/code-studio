import '../../../../../base/common/arrays.dart';
import '../../../core/position.dart';
import '../../../core/range.dart';
import '../../../languages/language_configuration_registry.dart';
import '../../../languages/supports/language_brackets_configuration.dart';
import '../../../model.dart';
import '../../../text_model_bracket_pairs.dart';
import '../../../text_model_events.dart';
import 'ast.dart';
import 'before_edit_position_mapper.dart';
import 'brackets.dart';
import 'combine_text_edit_infos.dart';
import 'length.dart';
import 'parser.dart';
import 'small_immutable_set.dart';
import 'tokenizer.dart';

/// Keeps the tree of the brackets of a text model up to date.
///
/// There are two trees:
/// * The initial tree that has no token information and is used for performant
///   initial bracket colorization.
/// * The tree that used token information to detect bracket pairs.
///
/// To prevent flickering, we only switch from the initial tree to the tree with
/// token information when tokenization completes. Since the text can be edited
/// while background tokenization is in progress, we need to update both trees.
class BracketPairsTree(
  final ITextModel _textModel,
  ResolvedLanguageConfiguration Function(String languageId)
  getLanguageConfiguration, {

  /// Is called when the tokens or their completion change the brackets, but not
  /// for an edit.
  required final void Function() _onDidChange,
}) {
  this {
    final tokenization = _textModel.tokenization;
    if (!tokenization.hasTokens) {
      final initial = parseDocument(
        FastTokenizer(
          _textModel.getValue(),
          _brackets.getSingleLanguageBracketTokens(_textModel.languageId),
        ),
        const [],
        createImmutableLists: true,
      );
      _initialAstWithoutTokens = initial;
      _astWithTokens = initial;
    } else if (tokenization.backgroundTokenizationState == .completed) {
      // Skip the initial ast, as there is no flickering.
      // Directly create the tree with token information.
      _astWithTokens = _parse(const []);
    } else {
      // We missed some token changes already, so we cannot use the fast
      // tokenizer + delta increments
      final initial = _parse(const [], createImmutableLists: true);
      _initialAstWithoutTokens = initial;
      _astWithTokens = initial;
    }
  }

  final _brackets = LanguageAgnosticBracketTokens(
    DenseKeyProvider(),
    getLanguageConfiguration,
  );

  AstNode? _initialAstWithoutTokens;
  late AstNode _astWithTokens;

  List<TextEditInfo> _queuedEditsForInitialAstWithoutTokens = const [];
  List<TextEditInfo> _queuedEdits = const [];

  /// Whether the brackets of this language were asked for, so that the tree is
  /// out of date when its configuration changes.
  bool didLanguageChange(String languageId) =>
      _brackets.didLanguageChange(languageId);

  // region TextModel events

  void handleDidChangeBackgroundTokenizationState() {
    if (_initialAstWithoutTokens != null &&
        _textModel.tokenization.backgroundTokenizationState == .completed) {
      // Clear the initial tree as we can use the tree with token information
      // now.
      _initialAstWithoutTokens = null;
      _onDidChange();
    }
  }

  void handleDidChangeTokens(ModelTokensChangedEvent event) {
    _queuedEdits = combineTextEditInfos(_queuedEdits, [
      for (final (:fromLineNumber, :toLineNumber) in event.ranges)
        TextEditInfo(
          Length(fromLineNumber - 1, 0),
          Length(toLineNumber, 0),
          Length(toLineNumber - fromLineNumber + 1, 0),
        ),
    ]);
    if (_initialAstWithoutTokens == null) {
      _onDidChange();
    }
  }

  void handleContentChanged(ModelContentChangedEvent change) {
    // Lazily queue the edits and only apply them when the tree is accessed.
    final edits = TextEditInfo.fromModelContentChanges(change.changes);
    _queuedEdits = combineTextEditInfos(_queuedEdits, edits);
    if (_initialAstWithoutTokens != null) {
      _queuedEditsForInitialAstWithoutTokens = combineTextEditInfos(
        _queuedEditsForInitialAstWithoutTokens,
        edits,
      );
    }
  }

  // endregion

  /// Brings the trees up to date and returns the one that is to be seen.
  AstNode _flushQueue() {
    if (_queuedEdits.isNotEmpty) {
      _astWithTokens = _parse(_queuedEdits, oldNode: _astWithTokens);
      _queuedEdits = const [];
    }
    if (_queuedEditsForInitialAstWithoutTokens.isNotEmpty) {
      if (_initialAstWithoutTokens case final initial?) {
        _initialAstWithoutTokens = _parse(
          _queuedEditsForInitialAstWithoutTokens,
          oldNode: initial,
        );
      }
      _queuedEditsForInitialAstWithoutTokens = const [];
    }
    return _ast;
  }

  AstNode get _ast => _initialAstWithoutTokens ?? _astWithTokens;

  /// Reads the text with its tokens. This may change [oldNode].
  AstNode _parse(
    List<TextEditInfo> edits, {
    AstNode? oldNode,
    bool createImmutableLists = false,
  }) => parseDocument(
    TextBufferTokenizer(_textModel, _brackets),
    edits,
    oldNode: oldNode,
    createImmutableLists: createImmutableLists,
  );

  CallbackIterable<BracketInfo> getBracketsInRange(
    Range range, {
    required bool onlyColorizedBrackets,
  }) {
    _flushQueue();
    return CallbackIterable(
      (callback) => _BracketCollector(
        .fromPosition(range.startPosition),
        .fromPosition(range.endPosition),
        callback,
        onlyColorizedBrackets: onlyColorizedBrackets,
      ).collect(_ast, .zero, 0),
    );
  }

  CallbackIterable<BracketPairWithMinIndentationInfo> getBracketPairsInRange(
    Range range, {
    required bool includeMinIndentation,
  }) {
    _flushQueue();
    return CallbackIterable(
      (callback) => _BracketPairCollector(
        .fromPosition(range.startPosition),
        .fromPosition(range.endPosition),
        callback,
        includeMinIndentation ? _textModel : null,
      ).collect(_ast, .zero, 0),
    );
  }

  /// The pair of which a bracket is at [position], the one with the later bracket if
  /// there are two, and the innermost pair around it. Pairs that are not closed do not
  /// count.
  ({(Range, Range)? match, (Range, Range)? enclosing}) findPairsAt(
    Position position,
  ) {
    final ast = _flushQueue();
    final finder = _PairFinder(.fromPosition(position));
    if (finder._position.isLessThanOrEqualTo(ast.length)) {
      finder.visit(ast, .zero, 0);
    }
    return finder.result;
  }

  bool hasUnmatchedClosingBracketAfter(
    Position position,
    OpeningBracketKind openingBracket,
  ) {
    // Defer semantic bracket checks until tokenization is accurate for the
    // entire model.
    if (!_textModel.tokenization.hasAccurateTokensForLine(
      _textModel.lineCount,
    )) {
      return false;
    }
    _flushQueue();
    final token = _brackets.getToken(
      openingBracket.bracketText,
      openingBracket.languageId,
    );
    return token is OpeningBracketToken &&
        _hasUnmatchedClosingBracketAfter(
          _astWithTokens,
          .fromPosition(position),
          token.bracketIds,
        );
  }

  FoundBracket? getFirstBracketAfter(Position position) =>
      _getFirstBracketAfter(_flushQueue(), .zero, .fromPosition(position));

  FoundBracket? getFirstBracketBefore(Position position) =>
      _getFirstBracketBefore(_flushQueue(), .fromPosition(position));
}

/// The collectors do not go deeper, so that the stack is large enough for them.
/// As in upstream, a pair that gets no color does not count if only the colors
/// are asked for: the stack is too small for about 4500 of those in each other.
///
/// The parser only nests 150 brackets, but it puts whole parts of the tree of
/// before an edit into the new one, so that edits can nest more.
const _kMaxLevel = 200;

// In the functions below, `offset` is the start of the node in the text.

bool _hasUnmatchedClosingBracketAfter(
  AstNode root,
  Length position,
  SmallImmutableSet openingBracketIds,
) {
  bool canContain(AstNode node) =>
      node.missingOpeningBracketIds.intersects(openingBracketIds);

  final stack = [if (canContain(root)) (node: root, offset: Length.zero)];
  while (stack.isNotEmpty) {
    var (:node, :offset) = stack.removeLast();
    if (node is InvalidBracketAstNode) {
      // Ignore unmatched closers before the cursor because the new opener
      // cannot pair with them.
      if (offset.isGreaterThanOrEqualTo(position)) {
        return true;
      }
      continue;
    }
    for (var i = 0; i < node.childrenLength; i++) {
      final child = node.getChild(i);
      if (child == null) {
        continue;
      }
      final end = offset.add(child.length);
      if (end.isGreaterThanOrEqualTo(position) && canContain(child)) {
        stack.add((node: child, offset: offset));
      }
      offset = end;
    }
  }
  return false;
}

FoundBracket? _getFirstBracketBefore(AstNode root, Length position) {
  final stack = [(node: root, offset: Length.zero)];
  while (stack.isNotEmpty) {
    var (:node, :offset) = stack.removeLast();
    if (node is BracketAstNode) {
      return _toFoundBracket(node, offset);
    }
    for (
      var i = 0;
      i < node.childrenLength && offset.isLessThan(position);
      i++
    ) {
      final child = node.getChild(i);
      if (child == null) {
        continue;
      }
      if (child is! TextAstNode) {
        stack.add((node: child, offset: offset));
      }
      offset = offset.add(child.length);
    }
  }
  return null;
}

FoundBracket? _getFirstBracketAfter(
  AstNode node,
  Length offset,
  Length position,
) {
  if (node is BracketAstNode) {
    return _toFoundBracket(node, offset);
  }
  for (var i = 0; i < node.childrenLength; i++) {
    final child = node.getChild(i);
    if (child == null) {
      continue;
    }
    final end = offset.add(child.length);
    if (position.isLessThan(end)) {
      final result = _getFirstBracketAfter(child, offset, position);
      if (result != null) {
        return result;
      }
    }
    offset = end;
  }
  return null;
}

FoundBracket _toFoundBracket(BracketAstNode node, Length offset) =>
    FoundBracket(
      bracketInfo: node.bracketInfo,
      range: _rangeOfBracket(node, offset),
    );

/// The part of the text that a collector looks at, and what it knows of the
/// pairs around the current place.
abstract class _Collector(final Length _start, final Length _end) {
  /// The texts of the opening brackets that were seen.
  ///
  /// A language has few of them, so that a list is faster than a hash table,
  /// most of all for a question about a few lines.
  final _bracketTypes = <String>[];

  /// How many pairs with the bracket in [_bracketTypes] are around the current
  /// place.
  final _levels = <int>[];

  /// The place of [openingBracket] in [_levels].
  int _typeOf(BracketAstNode openingBracket) {
    final text = openingBracket.text;
    for (var i = 0; i < _bracketTypes.length; i++) {
      if (_bracketTypes[i] == text) {
        return i;
      }
    }
    _bracketTypes.add(text);
    _levels.add(0);
    return _bracketTypes.length - 1;
  }

  bool _touches(Length start, Length end) =>
      start.isLessThanOrEqualTo(_end) && end.isGreaterThanOrEqualTo(_start);
}

/// Finds the pairs at [_position] in a node that touches it. It goes down to there
/// once and makes the ranges of what it found at the end, not those of each pair
/// around.
class _PairFinder(final Length _position) {
  ({PairAstNode node, Length offset, Length bracket})? _match;
  ({PairAstNode node, Length offset})? _enclosing;

  void visit(AstNode node, Length offset, int level) {
    if (level > _kMaxLevel) {
      return;
    }
    if (node is! PairAstNode) {
      for (var i = 0; i < node.childrenLength; i++) {
        if (offset.isGreaterThan(_position)) {
          return;
        }
        final child = node.getChild(i)!;
        final end = offset.add(child.length);
        if (child is! TextAstNode && end.isGreaterThanOrEqualTo(_position)) {
          visit(child, offset, level);
        }
        offset = end;
      }
      return;
    }

    final PairAstNode(:openingBracket, :child, :closingBracket) = node;
    final childOffset = offset.add(openingBracket.length);
    final childEnd = childOffset.add(child?.length ?? .zero);
    if (closingBracket != null) {
      final end = childEnd.add(closingBracket.length);
      if (offset.isLessThan(_position) && _position.isLessThan(end)) {
        _enclosing = (node: node, offset: offset);
      }
      final bracket = _position.isLessThanOrEqualTo(childOffset)
          ? offset
          : _position.isGreaterThanOrEqualTo(childEnd)
          ? childEnd
          : null;
      if (bracket != null &&
          (_match?.bracket.isLessThanOrEqualTo(bracket) ?? true)) {
        _match = (node: node, offset: offset, bracket: bracket);
      }
    }
    if (child != null &&
        child is! TextAstNode &&
        childOffset.isLessThanOrEqualTo(_position) &&
        childEnd.isGreaterThanOrEqualTo(_position)) {
      visit(child, childOffset, level + 1);
    }
  }

  ({(Range, Range)? match, (Range, Range)? enclosing}) get result => (
    match: switch (_match) {
      (:final node, :final offset, bracket: _) => _rangesOf(node, offset),
      null => null,
    },
    enclosing: switch (_enclosing) {
      (:final node, :final offset) => _rangesOf(node, offset),
      null => null,
    },
  );

  static (Range, Range) _rangesOf(PairAstNode node, Length offset) {
    final PairAstNode(:openingBracket, :child, :closingBracket) = node;
    final childEnd = offset
        .add(openingBracket.length)
        .add(child?.length ?? .zero);
    return (
      _rangeOfBracket(openingBracket, offset),
      _rangeOfBracket(closingBracket!, childEnd),
    );
  }
}

/// The range of a bracket at [offset]. It does not leave its line.
Range _rangeOfBracket(AstNode bracket, Length offset) {
  final line = offset.lineCount + 1;
  final column = offset.columnCount + 1;
  return Range(line, column, line, column + bracket.length.columnCount);
}

/// Collects the brackets that touch the text from [_start] to [_end].
class _BracketCollector(
  super._start,
  super._end,
  final bool Function(BracketInfo item) _push, {

  /// Whether a pair that gets no color is left out, and does not count for the
  /// level of the brackets in it.
  required final bool onlyColorizedBrackets,
}) extends _Collector {
  /// Returns whether to go on after [node], which has [level] pairs around it.
  bool collect(AstNode node, Length offset, int level) {
    if (level > _kMaxLevel) {
      return true;
    }
    whileLoop:
    while (true) {
      switch (node) {
        case ListAstNode(:final childrenLength):
          for (var i = 0; i < childrenLength; i++) {
            final child = node.getChild(i)!;
            final end = offset.add(child.length);
            if (_touches(offset, end)) {
              if (end.isGreaterThanOrEqualTo(_end)) {
                // No child after this child in the requested window, don't
                // recurse
                node = child;
                continue whileLoop;
              }
              if (child is! TextAstNode && !collect(child, offset, level)) {
                return false;
              }
            }
            offset = end;
          }
          return true;

        case PairAstNode(
          :final openingBracket,
          :final child,
          :final closingBracket,
        ):
          final closing = closingBracket?.bracketInfo;
          final colorize =
              !onlyColorizedBrackets ||
              closing == null ||
              closing is ClosingBracketKind &&
                  closing.closesColorized(openingBracket.bracketInfo);
          final type = _typeOf(openingBracket);
          final levelOfType = _levels[type];

          final showsBrackets = colorize && level < _kMaxLevel;

          if (showsBrackets &&
              !_pushBracket(
                openingBracket,
                offset,
                level,
                levelOfType,
                isInvalid: closingBracket == null,
              )) {
            return false;
          }
          offset = offset.add(openingBracket.length);

          if (child != null) {
            final end = offset.add(child.length);
            if (_touches(offset, end)) {
              if (colorize) {
                _levels[type] = levelOfType + 1;
              }
              final levelInside = colorize ? level + 1 : level;
              if (end.isGreaterThanOrEqualTo(_end)) {
                // Not the closing bracket either, as upstream
                node = child;
                level = levelInside;
                continue whileLoop;
              }
              if (child is! TextAstNode &&
                  !collect(child, offset, levelInside)) {
                return false;
              }
              _levels[type] = levelOfType;
            }
            offset = end;
          }
          return closingBracket == null ||
              !showsBrackets ||
              _pushBracket(
                closingBracket,
                offset,
                level,
                levelOfType,
                isInvalid: false,
              );

        case InvalidBracketAstNode():
          return _push(
            BracketInfo(
              range: _rangeOfBracket(node, offset),
              nestingLevel: level - 1,
              nestingLevelOfEqualBracketType: 0,
              isInvalid: true,
            ),
          );

        // Only a pair has brackets, see above.
        case BracketAstNode() || TextAstNode():
          return true;
      }
    }
  }

  /// Returns whether to go on after [bracket], which counts only if it touches
  /// the text.
  bool _pushBracket(
    BracketAstNode bracket,
    Length offset,
    int level,
    int levelOfType, {
    required bool isInvalid,
  }) =>
      !_touches(offset, offset.add(bracket.length)) ||
      _push(
        BracketInfo(
          range: _rangeOfBracket(bracket, offset),
          nestingLevel: level,
          nestingLevelOfEqualBracketType: levelOfType,
          isInvalid: isInvalid,
        ),
      );
}

/// Collects the pairs that touch the text from [_start] to [_end].
class _BracketPairCollector(
  super._start,
  super._end,
  final bool Function(BracketPairWithMinIndentationInfo item) _push,

  /// The text to take the indentation from, or null if it is not asked for.
  final ITextModel? _textModelForIndentation,
) extends _Collector {
  /// Returns whether to go on after [node], which has [level] pairs around it.
  bool collect(AstNode node, Length offset, int level) {
    if (level > _kMaxLevel) {
      return true;
    }
    if (node is! PairAstNode) {
      for (var i = 0; i < node.childrenLength; i++) {
        final child = node.getChild(i)!;
        final end = offset.add(child.length);
        if (child is! TextAstNode &&
            _touches(offset, end) &&
            !collect(child, offset, level)) {
          return false;
        }
        offset = end;
      }
      return true;
    }

    final PairAstNode(:openingBracket, :child, :closingBracket) = node;
    final type = _typeOf(openingBracket);
    final levelOfType = _levels[type];

    final childOffset = offset.add(openingBracket.length);
    final childEnd = childOffset.add(child?.length ?? .zero);
    final openingBracketRange = _rangeOfBracket(openingBracket, offset);
    final closingBracketRange = closingBracket == null
        ? null
        : _rangeOfBracket(closingBracket, childEnd);
    final shouldContinue = _push(
      BracketPairWithMinIndentationInfo(
        range: Range.fromPositions(
          openingBracketRange.startPosition,
          closingBracketRange?.endPosition ?? childEnd.toPosition(),
        ),
        openingBracketRange: openingBracketRange,
        closingBracketRange: closingBracketRange,
        nestingLevel: level,
        nestingLevelOfEqualBracketType: levelOfType,
        bracketPairNode: node,
        minVisibleColumnIndentation: switch (_textModelForIndentation) {
          final textModel? => node.computeMinIndentation(offset, textModel),
          null => -1,
        },
      ),
    );
    if (!shouldContinue) {
      return false;
    }

    if (child != null &&
        child is! TextAstNode &&
        _touches(childOffset, childEnd)) {
      _levels[type] = levelOfType + 1;
      if (!collect(child, childOffset, level + 1)) {
        return false;
      }
      _levels[type] = levelOfType;
    }
    return true;
  }
}
