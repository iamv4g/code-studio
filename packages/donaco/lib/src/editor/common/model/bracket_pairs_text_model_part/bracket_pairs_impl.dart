import 'dart:math' as math;

import '../../../../base/common/arrays.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../core/position.dart';
import '../../core/range.dart';
import '../../languages/language_configuration_registry.dart';
import '../../languages/supports.dart';
import '../../languages/supports/rich_edit_brackets.dart';
import '../../model.dart';
import '../../text_model_bracket_pairs.dart';
import '../../text_model_events.dart';
import '../../tokens/line_tokens.dart';
import 'bracket_pairs_tree/bracket_pairs_tree.dart';

const _kMaxLengthForTree =
    /* max lines */ 50_000 * /* average column count */ 100;

/// Finds the brackets of a text model, with a tree of all pairs, or line by
/// line if the text is longer than [_maxLengthForTree].
class BracketPairsTextModelPart(
  final ITextModel _textModel,
  final ILanguageConfigurationService _languageConfigurationService, {

  /// Only tests set it.
  final int _maxLengthForTree = _kMaxLengthForTree,
}) extends Disposable implements IBracketPairsTextModelPart {
  this {
    registerDisposable(_onDidChange);
  }

  final _onDidChange = Emitter<void>();
  @override
  Event<void> get onDidChange => _onDidChange.event;

  bool _bracketsRequested = false;
  BracketPairsTree? _tree;

  @override
  bool get hasTree => _tree != null && _canBuildTree;

  @override
  void dispose() {
    super.dispose();
    _tree = null;
  }

  bool get _canBuildTree => _textModel.getValueLength() <= _maxLengthForTree;

  // region TextModel events

  void handleLanguageConfigurationServiceChange(
    LanguageConfigurationServiceChangeEvent event,
  ) {
    final languageId = event.languageId;
    if (languageId == null || (_tree?.didLanguageChange(languageId) ?? false)) {
      _renewTree();
    }
  }

  void handleDidChangeOptions(ModelOptionsChangedEvent event) => _renewTree();

  void handleDidChangeLanguage(ModelLanguageChangedEvent event) => _renewTree();

  void handleDidChangeContent(ModelContentChangedEvent change) =>
      _tree?.handleContentChanged(change);

  void handleDidChangeBackgroundTokenizationState() =>
      _tree?.handleDidChangeBackgroundTokenizationState();

  void handleDidChangeTokens(ModelTokensChangedEvent event) =>
      _tree?.handleDidChangeTokens(event);

  // endregion

  void _renewTree() {
    _tree = null;
    _updateTree();
  }

  void _updateTree() {
    if (_bracketsRequested && _canBuildTree) {
      if (_tree == null) {
        _tree = BracketPairsTree(
          _textModel,
          _languageConfigurationService.getLanguageConfiguration,
          onDidChange: () => _onDidChange.fire(null),
        );
        _onDidChange.fire(null);
      }
    } else if (_tree != null) {
      _tree = null;
      // Important: Don't call fire if there was no change!
      _onDidChange.fire(null);
    }
  }

  /// Returns null if the text is too long for a tree.
  BracketPairsTree? _requestTree() {
    _bracketsRequested = true;
    _updateTree();
    return _tree;
  }

  @override
  CallbackIterable<BracketPairInfo> getBracketPairsInRange(Range range) =>
      _requestTree()?.getBracketPairsInRange(
        range,
        includeMinIndentation: false,
      ) ??
      const .empty();

  @override
  CallbackIterable<BracketPairWithMinIndentationInfo>
  getBracketPairsInRangeWithMinIndentation(Range range) =>
      _requestTree()?.getBracketPairsInRange(
        range,
        includeMinIndentation: true,
      ) ??
      const .empty();

  @override
  CallbackIterable<BracketInfo> getBracketsInRange(
    Range range, {
    bool onlyColorizedBrackets = false,
  }) =>
      _requestTree()?.getBracketsInRange(
        range,
        onlyColorizedBrackets: onlyColorizedBrackets,
      ) ??
      const .empty();

  /// The configuration of the language at [position].
  ResolvedLanguageConfiguration _getConfigurationAt(Position position) =>
      _languageConfigurationService.getLanguageConfiguration(
        _textModel.getLanguageIdAtPosition(
          position.lineNumber,
          position.column,
        ),
      );

  @override
  bool hasUnmatchedClosingBracketAfter(
    Position position,
    String openingBracket,
  ) {
    position = _textModel.validatePosition(position);
    final openingBracketInfo = _getConfigurationAt(position).bracketsNew
        .getOpeningBracketInfo(openingBracket);
    if (openingBracketInfo == null) {
      return false;
    }
    return _requestTree()?.hasUnmatchedClosingBracketAfter(
          position,
          openingBracketInfo,
        ) ??
        false;
  }

  @override
  Range? findMatchingBracketUp(
    String bracket,
    Position position, [
    Duration? maxDuration,
  ]) {
    final validPosition = _textModel.validatePosition(position);
    final configuration = _getConfigurationAt(validPosition);

    if (_canBuildTree) {
      final closingBracketInfo = configuration.bracketsNew
          .getClosingBracketInfo(bracket);
      if (closingBracketInfo == null) {
        return null;
      }
      return getBracketPairsInRange(Range.fromPositions(position))
          .lastWhereOrNull(
            (pair) => closingBracketInfo.closes(pair.openingBracketInfo),
          )
          ?.openingBracketRange;
    }

    final data = configuration.brackets?.textIsBracket[bracket.toLowerCase()];
    if (data == null) {
      return null;
    }
    return _untilCanceled(
      maxDuration,
      (timeLimit) => _findMatchingBracketUp(data, validPosition, timeLimit),
    );
  }

  @override
  (Range, Range)? matchBracket(Position position, [Duration? maxDuration]) {
    if (!_canBuildTree) {
      return _untilCanceled(
        maxDuration,
        (timeLimit) =>
            _matchBracket(_textModel.validatePosition(position), timeLimit),
      );
    }

    return _requestTree()?.findPairsAt(position).match;
  }

  @override
  (Range, Range)? findEnclosingBrackets(
    Position position, [
    Duration? maxDuration,
  ]) {
    position = _textModel.validatePosition(position);
    if (!_canBuildTree) {
      return _untilCanceled(
        maxDuration,
        (timeLimit) => _findEnclosingBrackets(position, timeLimit),
      );
    }

    return _requestTree()?.findPairsAt(position).enclosing;
  }

  @override
  ({(Range, Range) pair, bool isAtPosition})? matchOrFindEnclosingBrackets(
    Position position, [
    Duration? maxDuration,
  ]) {
    position = _textModel.validatePosition(position);
    final (Range, Range)? match, enclosing;
    if (_canBuildTree) {
      (:match, :enclosing) =
          _requestTree()?.findPairsAt(position) ??
          (match: null, enclosing: null);
    } else {
      final timeLimit = _TimeLimit(maxDuration);
      match = _untilTime(
        timeLimit,
        (timeLimit) => _matchBracket(position, timeLimit),
      );
      enclosing = match == null
          ? _untilTime(
              timeLimit,
              (timeLimit) => _findEnclosingBrackets(position, timeLimit),
            )
          : null;
    }
    return switch (match ?? enclosing) {
      final pair? => (pair: pair, isAtPosition: match != null),
      null => null,
    };
  }

  @override
  List<(Range, Range)> getPairsAround(
    Position position, [
    Duration? maxDuration,
  ]) {
    position = _textModel.validatePosition(position);
    bool isAround((Range, Range) pair) =>
        pair.$1.endPosition.isBeforeOrEqual(position) &&
        position.isBeforeOrEqual(pair.$2.startPosition);

    if (_canBuildTree) {
      return getBracketPairsInRange(Range.fromPositions(position))
          .toList()
          .reversed
          .map(_toRanges)
          .nonNulls
          .where(isAround)
          .toList();
    }
    final result = <(Range, Range)>[];
    final timeLimit = _TimeLimit(maxDuration);
    var from = position;
    while (true) {
      final found = _untilTime(
        timeLimit,
        (timeLimit) =>
            _findEnclosingBrackets(from, timeLimit, skipsUnmatched: true),
      );
      if (found == null) return result;
      // The closing bracket is the first one.
      final (close, open) = found;
      if (isAround((open, close))) result.add((open, close));
      from = open.startPosition;
    }
  }

  static (Range, Range)? _toRanges(BracketPairInfo? pair) => switch (pair) {
    BracketPairInfo(:final openingBracketRange, :final closingBracketRange?) =>
      (openingBracketRange, closingBracketRange),
    _ => null,
  };

  @override
  FoundBracket? findPrevBracket(Position position) {
    position = _textModel.validatePosition(position);
    return _canBuildTree
        ? _requestTree()?.getFirstBracketBefore(position)
        : _findPrevBracket(position);
  }

  @override
  FoundBracket? findNextBracket(Position position) {
    position = _textModel.validatePosition(position);
    return _canBuildTree
        ? _requestTree()?.getFirstBracketAfter(position)
        : _findNextBracket(position);
  }

  // region The search without a tree

  /// Tells [visit] of the parts of the text after [position] that can have
  /// brackets, until it returns false.
  void _visitSectionsAfter(
    Position position,
    bool Function(_Section section) visit,
  ) {
    final lineCount = _textModel.lineCount;
    for (
      var lineNumber = position.lineNumber;
      lineNumber <= lineCount;
      lineNumber++
    ) {
      final lineTokens = _textModel.tokenization.getLineTokens(lineNumber);
      final lineText = lineTokens.lineContent;
      final tokenCount = lineTokens.count;
      var first = 0;
      var minStart = 0;
      if (lineNumber == position.lineNumber) {
        minStart = position.column - 1;
        first = lineTokens.findTokenIndexAtOffset(minStart);
      }
      while (first < tokenCount) {
        var end = first + 1;
        if (!lineTokens._ignoresBrackets(first)) {
          while (end < tokenCount && lineTokens._belongTogether(first, end)) {
            end++;
          }
          final startOffset = math.max(
            minStart,
            lineTokens.getStartOffset(first),
          );
          final endOffset = lineTokens.getEndOffset(end - 1);
          if (startOffset < endOffset &&
              !visit((
                languageId: lineTokens.getLanguageId(first),
                lineNumber: lineNumber,
                lineText: lineText,
                start: startOffset,
                end: endOffset,
              ))) {
            return;
          }
        }
        first = end;
      }
    }
  }

  /// As [_visitSectionsAfter], but before [position], and the last part first.
  void _visitSectionsBefore(
    Position position,
    bool Function(_Section section) visit,
  ) {
    for (var lineNumber = position.lineNumber; lineNumber >= 1; lineNumber--) {
      final lineTokens = _textModel.tokenization.getLineTokens(lineNumber);
      final lineText = lineTokens.lineContent;
      var last = lineTokens.count - 1;
      // The tokens can end before the text. What is behind them belongs to the
      // last one.
      var end = lineText.length;
      if (lineNumber == position.lineNumber) {
        end = position.column - 1;
        last = lineTokens.findTokenIndexAtOffset(end);
      }
      while (last >= 0) {
        var start = last;
        if (!lineTokens._ignoresBrackets(last)) {
          while (start > 0 && lineTokens._belongTogether(last, start - 1)) {
            start--;
          }
          final startOffset = lineTokens.getStartOffset(start);
          if (startOffset < end &&
              !visit((
                languageId: lineTokens.getLanguageId(last),
                lineNumber: lineNumber,
                lineText: lineText,
                start: startOffset,
                end: end,
              ))) {
            return;
          }
        }
        last = start - 1;
        end = lineTokens.getStartOffset(start);
      }
    }
  }

  RichEditBrackets? _getBrackets(String languageId) =>
      _languageConfigurationService
          .getLanguageConfiguration(languageId)
          .brackets;

  (Range, Range)? _matchBracket(Position position, _TimeLimit timeLimit) {
    final Position(:lineNumber, :column) = position;
    final lineTokens = _textModel.tokenization.getLineTokens(lineNumber);
    final lineText = lineTokens.lineContent;
    final tokenIndex = lineTokens.findTokenIndexAtOffset(column - 1);

    if (_getSearchArea(lineTokens, tokenIndex, column)
        case (:final brackets, :var start, :final end)?) {
      // it might be the case that [currentTokenStart -> currentTokenEnd]
      // contains multiple brackets
      // `bestResult` will contain the most right-side result
      (Range, Range)? bestResult;
      while (true) {
        final found = findNextBracketInRange(
          brackets.forwardRegex,
          lineNumber,
          lineText,
          start,
          end,
        );
        if (found == null) {
          // there are no more brackets in this text
          break;
        }
        // check that we didn't hit a bracket too far away from position
        if (found.containsPosition(position)) {
          bestResult =
              _matchFoundBracket(found, lineText, brackets, timeLimit) ??
              bestResult;
        }
        start = found.endColumn - 1;
      }
      if (bestResult != null) {
        return bestResult;
      }
    }

    // If position is in between two tokens, try also looking in the previous
    // token
    if (tokenIndex > 0 && lineTokens.getStartOffset(tokenIndex) == column - 1) {
      if (_getSearchArea(lineTokens, tokenIndex - 1, column)
          case (:final brackets, :final start, :final end)?) {
        final found = findPrevBracketInRange(
          brackets.reversedRegex,
          lineNumber,
          lineText,
          start,
          end,
        );
        // check that we didn't hit a bracket too far away from position
        if (found != null && found.containsPosition(position)) {
          return _matchFoundBracket(found, lineText, brackets, timeLimit);
        }
      }
    }
    return null;
  }

  /// The part of a line in which a bracket at [column] can be, and the brackets
  /// of the language of the token there, or null if the token can have none.
  ({RichEditBrackets brackets, int start, int end})? _getSearchArea(
    LineTokens lineTokens,
    int tokenIndex,
    int column,
  ) {
    final brackets = _getBrackets(lineTokens.getLanguageId(tokenIndex));
    if (brackets == null || lineTokens._ignoresBrackets(tokenIndex)) {
      return null;
    }

    // limit search to not go before `maxBracketLength`
    var start = math.max(0, column - 1 - brackets.maxBracketLength);
    for (var i = tokenIndex - 1; i >= 0; i--) {
      final tokenEnd = lineTokens.getEndOffset(i);
      if (tokenEnd <= start) {
        break;
      }
      if (!lineTokens._belongTogether(tokenIndex, i)) {
        start = tokenEnd;
        break;
      }
    }

    // limit search to not go after `maxBracketLength`
    var end = math.min(
      lineTokens.lineContent.length,
      column - 1 + brackets.maxBracketLength,
    );
    for (var i = tokenIndex + 1; i < lineTokens.count; i++) {
      final tokenStart = lineTokens.getStartOffset(i);
      if (tokenStart >= end) {
        break;
      }
      if (!lineTokens._belongTogether(tokenIndex, i)) {
        end = tokenStart;
        break;
      }
    }

    return (brackets: brackets, start: start, end: end);
  }

  /// Returns the bracket [found] and the one that matches it.
  (Range, Range)? _matchFoundBracket(
    Range found,
    String lineText,
    RichEditBrackets brackets,
    _TimeLimit timeLimit,
  ) {
    final text = found._lowerCaseTextIn(lineText);
    final data = brackets.textIsBracket[text];
    if (data == null) {
      return null;
    }
    final matched = brackets.textIsOpenBracket[text]!
        ? _findMatchingBracketDown(data, found.endPosition, timeLimit)
        : _findMatchingBracketUp(data, found.startPosition, timeLimit);
    return matched == null ? null : (found, matched);
  }

  Range? _findMatchingBracketUp(
    RichEditBracket bracket,
    Position position,
    _TimeLimit timeLimit,
  ) {
    Range? result;
    var count = -1;
    _visitSectionsBefore(position, (section) {
      if (section.languageId != bracket.languageId) {
        return true;
      }
      var end = section.end;
      while (true) {
        timeLimit.check();
        final found = findPrevBracketInRange(
          bracket.reversedRegex,
          section.lineNumber,
          section.lineText,
          section.start,
          end,
        );
        if (found == null) {
          return true;
        }
        count += bracket._getLevelChange(
          found._lowerCaseTextIn(section.lineText),
        );
        if (count == 0) {
          result = found;
          return false;
        }
        end = found.startColumn - 1;
      }
    });
    return result;
  }

  Range? _findMatchingBracketDown(
    RichEditBracket bracket,
    Position position,
    _TimeLimit timeLimit,
  ) {
    Range? result;
    var count = 1;
    _visitSectionsAfter(position, (section) {
      if (section.languageId != bracket.languageId) {
        return true;
      }
      var start = section.start;
      while (true) {
        timeLimit.check();
        final found = findNextBracketInRange(
          bracket.forwardRegex,
          section.lineNumber,
          section.lineText,
          start,
          section.end,
        );
        if (found == null) {
          return true;
        }
        count += bracket._getLevelChange(
          found._lowerCaseTextIn(section.lineText),
        );
        if (count == 0) {
          result = found;
          return false;
        }
        start = found.endColumn - 1;
      }
    });
    return result;
  }

  FoundBracket? _findPrevBracket(Position position) {
    FoundBracket? result;
    _visitSectionsBefore(position, (section) {
      final brackets = _getBrackets(section.languageId);
      if (brackets == null) {
        return true;
      }
      final found = findPrevBracketInRange(
        brackets.reversedRegex,
        section.lineNumber,
        section.lineText,
        section.start,
        section.end,
      );
      if (found == null) {
        return true;
      }
      result = _toFoundBracket(found, section);
      return false;
    });
    return result;
  }

  FoundBracket? _findNextBracket(Position position) {
    FoundBracket? result;
    _visitSectionsAfter(position, (section) {
      final brackets = _getBrackets(section.languageId);
      if (brackets == null) {
        return true;
      }
      final found = findNextBracketInRange(
        brackets.forwardRegex,
        section.lineNumber,
        section.lineText,
        section.start,
        section.end,
      );
      if (found == null) {
        return true;
      }
      result = _toFoundBracket(found, section);
      return false;
    });
    return result;
  }

  /// With [skipsUnmatched] a closing bracket that closes nothing counts as text.
  /// Without it, as upstream, the search goes on behind its part of the line, and
  /// no other bracket of its kind is found.
  (Range, Range)? _findEnclosingBrackets(
    Position position,
    _TimeLimit timeLimit, {
    bool skipsUnmatched = false,
  }) {
    (Range, Range)? result;
    final counts = <RichEditBracket, int>{};
    _visitSectionsAfter(position, (section) {
      final brackets = _getBrackets(section.languageId);
      if (brackets == null) {
        return true;
      }
      var start = section.start;
      while (true) {
        timeLimit.check();
        final found = findNextBracketInRange(
          brackets.forwardRegex,
          section.lineNumber,
          section.lineText,
          start,
          section.end,
        );
        if (found == null) {
          return true;
        }
        final text = found._lowerCaseTextIn(section.lineText);
        final bracket = brackets.textIsBracket[text];
        if (bracket != null) {
          final count = (counts[bracket] ?? 0) + bracket._getLevelChange(text);
          counts[bracket] = count;
          if (count == -1) {
            final matched = _findMatchingBracketUp(
              bracket,
              found.startPosition,
              timeLimit,
            );
            if (matched != null) {
              result = (found, matched);
              return false;
            }
            if (!skipsUnmatched) {
              return true;
            }
            counts[bracket] = 0;
          }
        }
        start = found.endColumn - 1;
      }
    });
    return result;
  }

  FoundBracket? _toFoundBracket(Range range, _Section section) {
    final bracketInfo = _languageConfigurationService
        .getLanguageConfiguration(section.languageId)
        .bracketsNew
        .getBracketInfo(range._lowerCaseTextIn(section.lineText));
    return bracketInfo == null
        ? null
        : FoundBracket(range: range, bracketInfo: bracketInfo);
  }

  // endregion
}

/// A part of a line in one language, without comments, strings and regular
/// expressions.
typedef _Section = ({
  String languageId,
  int lineNumber,
  String lineText,
  int start,
  int end,
});

extension on LineTokens {
  bool _ignoresBrackets(int tokenIndex) =>
      ignoreBracketsInToken(getStandardTokenType(tokenIndex));

  /// Whether [other] can have brackets of the language of [tokenIndex].
  bool _belongTogether(int tokenIndex, int other) =>
      !_ignoresBrackets(other) &&
      getLanguageId(other) == getLanguageId(tokenIndex);
}

extension on Range {
  String _lowerCaseTextIn(String lineText) =>
      lineText.substring(startColumn - 1, endColumn - 1).toLowerCase();
}

extension on RichEditBracket {
  int _getLevelChange(String text) => isOpen(text)
      ? 1
      : isClose(text)
      ? -1
      : 0;
}

/// Runs [search], and returns null if it takes longer than [maxDuration].
T? _untilCanceled<T>(
  Duration? maxDuration,
  T? Function(_TimeLimit timeLimit) search,
) => _untilTime(_TimeLimit(maxDuration), search);

/// Runs [search], and returns null if it goes on when [timeLimit] is over.
T? _untilTime<T>(
  _TimeLimit timeLimit,
  T? Function(_TimeLimit timeLimit) search,
) {
  try {
    return search(timeLimit);
  } on _SearchCanceled {
    return null;
  }
}

class _TimeLimit(final Duration? _maxDuration) {
  final _stopwatch = Stopwatch()..start();
  int _checkCount = 0;

  /// Throws a [_SearchCanceled] if the time is over. Only looks at the clock
  /// once in a while.
  void check() {
    final maxDuration = _maxDuration;
    if (maxDuration != null &&
        ++_checkCount % 100 == 0 &&
        _stopwatch.elapsed > maxDuration) {
      throw const _SearchCanceled();
    }
  }
}

class const _SearchCanceled() implements Exception;
