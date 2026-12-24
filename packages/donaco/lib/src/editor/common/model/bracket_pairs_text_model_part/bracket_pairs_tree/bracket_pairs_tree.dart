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
      ).collect(_ast, .zero, 0, 0),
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
      _getFirstBracketBefore(_flushQueue(), .zero, .fromPosition(position));
}

/// The collectors do not go deeper, so that the stack is large enough for them.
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

FoundBracket? _getFirstBracketBefore(
  AstNode node,
  Length offset,
  Length position,
) {
  if (node is BracketAstNode) {
    return _toFoundBracket(node, offset);
  }
  final children = node.children;
  final offsets = <Length>[];
  for (final child in children) {
    offsets.add(offset);
    offset = offset.add(child.length);
  }
  for (var i = children.length - 1; i >= 0; i--) {
    if (offsets[i].isLessThan(position)) {
      final result = _getFirstBracketBefore(children[i], offsets[i], position);
      if (result != null) {
        return result;
      }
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
  for (final child in node.children) {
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
      range: offset.toRange(offset.add(node.length)),
    );

/// Collects the brackets that touch the text from [_start] to [_end].
class _BracketCollector(
  final Length _start,
  final Length _end,
  final bool Function(BracketInfo item) _push, {

  /// Whether a pair that gets no color is left out, and does not count for the
  /// level of the brackets in it.
  required final bool onlyColorizedBrackets,
}) {
  /// How many pairs with the same opening bracket are around the current place.
  final _levelPerBracketType = <String, int>{};

  /// Returns whether to go on after [node].
  ///
  /// The [level] is the number of pairs around it, and
  /// [levelOfEqualBracketType] only counts those with the same opening bracket.
  bool collect(
    AstNode node,
    Length offset,
    int level,
    int levelOfEqualBracketType, {
    bool parentPairIsIncomplete = false,
  }) {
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
            if (offset.isLessThanOrEqualTo(_end) &&
                end.isGreaterThanOrEqualTo(_start)) {
              if (end.isGreaterThanOrEqualTo(_end)) {
                // No child after this child in the requested window, don't
                // recurse
                node = child;
                continue whileLoop;
              }
              if (!collect(child, offset, level, 0)) {
                return false;
              }
            }
            offset = end;
          }
          return true;

        case PairAstNode(
          openingBracket: BracketAstNode(:final text, :final bracketInfo),
          :final closingBracket,
        ):
          final colorize =
              !onlyColorizedBrackets ||
              closingBracket == null ||
              (closingBracket.bracketInfo as ClosingBracketKind)
                  .closesColorized(bracketInfo as OpeningBracketKind);

          final levelPerBracket = _levelPerBracketType[text] ?? 0;
          if (colorize) {
            _levelPerBracketType[text] = levelPerBracket + 1;
            level++;
          }
          levelOfEqualBracketType = colorize
              ? levelPerBracket + 1
              : levelPerBracket;

          for (var i = 0; i < 3; i++) {
            final child = node.getChild(i);
            if (child == null) {
              continue;
            }
            final end = offset.add(child.length);
            if (offset.isLessThanOrEqualTo(_end) &&
                end.isGreaterThanOrEqualTo(_start)) {
              final isBracket = child is BracketAstNode;
              if (end.isGreaterThanOrEqualTo(_end) && !isBracket) {
                // No child after this child in the requested window, don't
                // recurse
                // Don't do this for brackets because of unclosed/unopened
                // brackets
                node = child;
                continue whileLoop;
              }
              if ((colorize || !isBracket) &&
                  !collect(
                    child,
                    offset,
                    level,
                    levelOfEqualBracketType,
                    parentPairIsIncomplete: closingBracket == null,
                  )) {
                return false;
              }
            }
            offset = end;
          }

          _levelPerBracketType[text] = levelPerBracket;
          return true;

        case InvalidBracketAstNode():
          return _push(
            BracketInfo(
              range: offset.toRange(offset.add(node.length)),
              nestingLevel: level - 1,
              nestingLevelOfEqualBracketType: 0,
              isInvalid: true,
            ),
          );

        case BracketAstNode():
          return _push(
            BracketInfo(
              range: offset.toRange(offset.add(node.length)),
              nestingLevel: level - 1,
              nestingLevelOfEqualBracketType: levelOfEqualBracketType - 1,
              isInvalid: parentPairIsIncomplete,
            ),
          );

        case TextAstNode():
          return true;
      }
    }
  }
}

/// Collects the pairs that touch the text from [_start] to [_end].
class _BracketPairCollector(
  final Length _start,
  final Length _end,
  final bool Function(BracketPairWithMinIndentationInfo item) _push,

  /// The text to take the indentation from, or null if it is not asked for.
  final ITextModel? _textModelForIndentation,
) {
  /// How many pairs with the same opening bracket are around the current place.
  final _levelPerBracketType = <String, int>{};

  /// Returns whether to go on after [node], which has [level] pairs around it.
  bool collect(AstNode node, Length offset, int level) {
    if (level > _kMaxLevel) {
      return true;
    }
    if (node is! PairAstNode) {
      for (var i = 0; i < node.childrenLength; i++) {
        final child = node.getChild(i)!;
        final end = offset.add(child.length);
        if (_touches(offset, end) && !collect(child, offset, level)) {
          return false;
        }
        offset = end;
      }
      return true;
    }

    final PairAstNode(:openingBracket, :child, :closingBracket) = node;
    final levelPerBracket = _levelPerBracketType[openingBracket.text] ?? 0;

    final childOffset = offset.add(openingBracket.length);
    final childEnd = childOffset.add(child?.length ?? .zero);
    final end = offset.add(node.length);
    final shouldContinue = _push(
      BracketPairWithMinIndentationInfo(
        range: offset.toRange(end),
        openingBracketRange: offset.toRange(childOffset),
        closingBracketRange: closingBracket == null
            ? null
            : childEnd.toRange(end),
        nestingLevel: level,
        nestingLevelOfEqualBracketType: levelPerBracket,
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

    if (child != null && _touches(childOffset, childEnd)) {
      _levelPerBracketType[openingBracket.text] = levelPerBracket + 1;
      if (!collect(child, childOffset, level + 1)) {
        return false;
      }
      _levelPerBracketType[openingBracket.text] = levelPerBracket;
    }
    return true;
  }

  bool _touches(Length start, Length end) =>
      start.isLessThanOrEqualTo(_end) && end.isGreaterThanOrEqualTo(_start);
}
