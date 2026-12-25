import '../../../base/common/async.dart';
import '../../../base/common/errors.dart';
import '../../../base/common/js_number.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/platform.dart';
import '../core/position.dart';
import '../core/ranges/line_range.dart';
import '../core/ranges/offset_range.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../languages/null_tokenize.dart';
import '../model.dart';
import '../tokens/contiguous_multiline_tokens_builder.dart';
import '../tokens/line_tokens.dart';
import 'fixed_array.dart';

const _kCheapTokenizationLengthLimit = 2048;

/// Tokenizes the lines of a text model, and knows which of them have to be
/// tokenized again after a change.
class TokenizerWithStateStore(
  final ITextModel textModel,
  final ITokenizationSupport tokenizationSupport,
  final IState _initialState,
  final ILanguageIdCodec _languageIdCodec,
) {
  final TrackingTokenizationStateStore store = TrackingTokenizationStateStore(
    textModel.lineCount,
  );

  /// The state before the line [lineNumber], or null if it is not known.
  IState? getStartState(int lineNumber) =>
      lineNumber == 1 ? _initialState : store.getEndState(lineNumber - 1);

  /// Tokenizes the lines up to [lineNumber] that need it, and adds their tokens
  /// to [builder].
  void updateTokensUntilLine(
    ContiguousMultilineTokensBuilder builder,
    int lineNumber,
  ) {
    for (
      var line = store.firstInvalidEndStateLineNumberOrMax;
      line <= lineNumber;
      line = store.firstInvalidEndStateLineNumberOrMax
    ) {
      final result = _tokenize(
        textModel.getLineContent(line),
        // The line before is valid, so that its state is known.
        getStartState(line)!,
      );
      builder.add(line, result.tokens);
      store.setEndState(line, result.endState);
    }
  }

  /// Assumes that the state is up to date.
  StandardTokenType getTokenTypeIfInsertingCharacter(
    Position position,
    String character,
  ) {
    final startState = getStartState(position.lineNumber);
    if (startState == null) {
      return .other;
    }

    // Create the text as if [character] was inserted
    final offset = position.column - 1;
    final text = textModel
        .getLineContent(position.lineNumber)
        .replaceRange(offset, offset, character);
    final lineTokens = LineTokens(
      _tokenize(text, startState).tokens,
      text,
      _languageIdCodec,
    );
    return lineTokens.count == 0
        ? .other
        : lineTokens.getStandardTokenType(
            lineTokens.findTokenIndexAtOffset(offset),
          );
  }

  /// Assumes that the state is up to date.
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    var state = getStartState(lineNumber);
    if (state == null) {
      return null;
    }
    final result = <LineTokens>[];
    for (final line in lines) {
      final EncodedTokenizationResult(:tokens, :endState) = _tokenize(
        line,
        state!,
      );
      result.add(LineTokens(tokens, line, _languageIdCodec));
      state = endState;
    }
    return result;
  }

  bool hasAccurateTokensForLine(int lineNumber) =>
      lineNumber < store.firstInvalidEndStateLineNumberOrMax;

  bool isCheapToTokenize(int lineNumber) {
    final firstInvalid = store.firstInvalidEndStateLineNumberOrMax;
    return lineNumber < firstInvalid ||
        lineNumber == firstInvalid &&
            textModel.getLineLength(lineNumber) <
                _kCheapTokenizationLengthLimit;
  }

  /// Adds tokens for the lines from [startLineNumber] to [endLineNumber] to
  /// [builder], if they need some.
  ///
  /// Returns whether they are guessed, because the lines before are not
  /// tokenized yet. Those are not kept: the states stay as they are.
  bool tokenizeHeuristically(
    ContiguousMultilineTokensBuilder builder,
    int startLineNumber,
    int endLineNumber,
  ) {
    final firstInvalid = store.firstInvalidEndStateLineNumberOrMax;
    if (endLineNumber <= firstInvalid) {
      // nothing to do
      return false;
    }
    if (startLineNumber <= firstInvalid) {
      // tokenization has reached the viewport start...
      updateTokensUntilLine(builder, endLineNumber);
      return false;
    }

    var state = _guessStartState(startLineNumber);
    for (var line = startLineNumber; line <= endLineNumber; line++) {
      final result = _tokenize(textModel.getLineContent(line), state);
      builder.add(line, result.tokens);
      state = result.endState;
    }
    return true;
  }

  IState _guessStartState(int lineNumber) {
    final (:likelyRelevantLines, :initialState) = findLikelyRelevantLines(
      textModel,
      lineNumber,
      this,
    );
    var state = initialState ?? _initialState;
    for (final line in likelyRelevantLines) {
      state = _tokenize(line, state, hasEol: false).endState;
    }
    return state;
  }

  /// Returns the tokens of a line, each with the offset of its end, and as a
  /// single one if the tokenizer fails.
  EncodedTokenizationResult _tokenize(
    String text,
    IState state, {
    bool hasEol = true,
  }) {
    EncodedTokenizationResult result;
    try {
      result = tokenizationSupport.tokenizeEncoded(
        text,
        state.clone(),
        hasEol: hasEol,
      );
    } on Object catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
      result = nullTokenizeEncoded(
        _languageIdCodec.encodeLanguageId(textModel.languageId),
        state,
      );
    }
    LineTokens.convertToEndOffset(result.tokens, text.length);
    return result;
  }
}

/// Returns lines before [lineNumber] that say most about the state at its
/// start: those with less indentation than all after them, up to the first one
/// without any or with a state that [store] knows.
({List<String> likelyRelevantLines, IState? initialState})
findLikelyRelevantLines(
  ITextModel model,
  int lineNumber, [
  TokenizerWithStateStore? store,
]) {
  var nonWhitespaceColumn = model.getLineFirstNonWhitespaceColumn(lineNumber);
  final lines = <String>[];
  IState? initialState;
  for (
    var line = lineNumber - 1;
    nonWhitespaceColumn > 1 && line >= 1 && initialState == null;
    line--
  ) {
    final column = model.getLineFirstNonWhitespaceColumn(line);
    // Ignore lines full of whitespace, where it is 0
    if (column != 0 && column < nonWhitespaceColumn) {
      lines.add(model.getLineContent(line));
      nonWhitespaceColumn = column;
      initialState = store?.getStartState(line);
    }
  }
  return (
    likelyRelevantLines: lines.reversed.toList(),
    initialState: initialState,
  );
}

/// The states of a tokenizer at the end of the lines, and the lines whose state
/// is not right any more.
///
/// If the text is tokenized again from line 1 up to the one before
/// [firstInvalidEndStateLineNumber], then each state is equal to the one that
/// is stored.
class TrackingTokenizationStateStore(var int _lineCount) {
  this {
    _invalidLines.addRange(OffsetRange(1, _lineCount + 1));
  }

  final _endStates = FixedArray<IState?>(null);
  final _invalidLines = RangePriorityQueue();

  IState? getEndState(int lineNumber) => _endStates[lineNumber];

  /// Returns whether the state has changed. Then the next line has to be
  /// tokenized again.
  bool setEndState(int lineNumber, IState state) {
    _invalidLines.delete(lineNumber);
    if (_endStates[lineNumber]?.equals(state) ?? false) {
      return false;
    }
    _endStates[lineNumber] = state;
    if (lineNumber < _lineCount) {
      _invalidLines.addRangeAndResize(lineNumber + 1, lineNumber + 2, 1);
    }
    return true;
  }

  /// Puts [newCount] lines in the place of [oldCount] lines from
  /// [startLineNumber] on. Both are at least 1.
  void acceptChange(int startLineNumber, int oldCount, int newCount) {
    _lineCount += newCount - oldCount;
    // Keep the last state, even though it is unrelated.
    // But if the new state happens to agree with this last state, then we know
    // we can stop tokenizing.
    _endStates.replace(startLineNumber, oldCount - 1, newCount - 1);
    _invalidLines.addRangeAndResize(
      startLineNumber,
      startLineNumber + oldCount,
      newCount,
    );
  }

  void invalidateEndStateRange(LineRange range) => _invalidLines.addRange(
    OffsetRange(range.startLineNumber, range.endLineNumberExclusive),
  );

  int? get firstInvalidEndStateLineNumber => _invalidLines.min;

  int get firstInvalidEndStateLineNumberOrMax =>
      _invalidLines.min ?? kMaxSafeInteger;

  bool get allStatesValid => _invalidLines.min == null;
}

/// A set of numbers that mostly follow each other.
class RangePriorityQueue {
  /// The end and the start of each range in turn, from the last range to the
  /// first. Ranges neither overlap nor touch, so that the numbers go down.
  ///
  /// The first range is at the end of the list, because it is the one that
  /// shrinks and goes away. The changes of a text also go from its end to its
  /// start.
  final List<int> _bounds = [];

  List<OffsetRange> get ranges => [
    for (var i = _bounds.length - 1; i > 0; i -= 2)
      OffsetRange(_bounds[i], _bounds[i - 1]),
  ];

  int? get min => _bounds.isEmpty ? null : _bounds.last;

  /// The number of bounds above [value]. If it is odd, [value] is in the range
  /// whose end is the last of them.
  int _countAbove(int value) {
    var low = 0;
    var high = _bounds.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_bounds[middle] > value) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  void delete(int value) {
    final startIndex = _countAbove(value);
    if (startIndex.isEven) {
      return;
    }
    final isAtStart = _bounds[startIndex] == value;
    final isAtEnd = _bounds[startIndex - 1] == value + 1;
    switch ((isAtStart, isAtEnd)) {
      case (true, true):
        _bounds.removeRange(startIndex - 1, startIndex + 1);
      case (true, false):
        _bounds[startIndex] = value + 1;
      case (false, true):
        _bounds[startIndex - 1] = value;
      case (false, false):
        _bounds.insertAll(startIndex, [value + 1, value]);
    }
  }

  void addRange(OffsetRange range) =>
      addRangeAndResize(range.start, range.endExclusive, range.length);

  /// Adds the numbers from [start] to [endExclusive], after which there are
  /// [newLength] of them: all numbers behind them move.
  void addRangeAndResize(int start, int endExclusive, int newLength) {
    final delta = newLength - (endExclusive - start);

    // The ranges that the new one overlaps or touches become a part of it.
    var from = _countAbove(endExclusive);
    if (from.isOdd) {
      from--;
      endExclusive = _bounds[from];
    }
    var to = _countAbove(start - 1);
    if (to.isOdd) {
      start = _bounds[to];
      to++;
    }

    if (delta != 0) {
      for (var i = 0; i < from; i++) {
        _bounds[i] += delta;
      }
    }
    endExclusive += delta;
    if (start == endExclusive) {
      _bounds.removeRange(from, to);
    } else if (to - from == 2) {
      _bounds[from] = endExclusive;
      _bounds[from + 1] = start;
    } else if (from == _bounds.length) {
      // As with each key in a text that is tokenized.
      _bounds
        ..add(endExclusive)
        ..add(start);
    } else {
      _bounds.replaceRange(from, to, [endExclusive, start]);
    }
  }

  @override
  String toString() => ranges.join(' + ');
}

/// Tokenizes the lines that need it, a few at a time, whenever there is nothing
/// more important to do.
class DefaultBackgroundTokenizer(
  final TokenizerWithStateStore _tokenizer,
  final IBackgroundTokenizationStore _backgroundTokenStore, {

  /// Makes the watch for the time that a step may take.
  final Stopwatch Function() _createWatch = Stopwatch.new,
}) implements IBackgroundTokenizer {
  bool _isDisposed = false;

  /// The next piece of work, if there is one.
  IDisposable? _scheduled;

  @override
  void dispose() {
    _isDisposed = true;
    _scheduled?.dispose();
    _scheduled = null;
  }

  void handleChanges() {
    if (_scheduled == null && _hasWork) {
      _scheduled = runWhenGlobalIdle(
        (timeRemaining) => _tokenizeFor(timeRemaining, _createWatch()..start()),
      );
    }
  }

  bool get _hasWork =>
      !_isDisposed &&
      _tokenizer.textModel.isAttachedToEditor &&
      !_tokenizer.store.allStatesValid;

  /// Tokenizes until [watch] reaches [time], but tries to yield every
  /// millisecond.
  void _tokenizeFor(Duration time, Stopwatch watch) {
    _scheduled = null;
    if (!_hasWork) {
      // disposed in the meantime or detached or finished
      return;
    }
    _tokenizeForAtLeast1ms();

    // Whoever heard of the new tokens may have changed the text or disposed of
    // the model.
    if (watch.elapsed < time && _scheduled == null && _hasWork) {
      // There is still time before reaching the deadline, so yield to the event
      // loop and then continue
      _scheduled = setTimeout0(() => _tokenizeFor(time, watch));
    } else {
      // The deadline has been reached, so wait for the next idle time if
      // necessary
      handleChanges();
    }
  }

  void _tokenizeForAtLeast1ms() {
    final builder = ContiguousMultilineTokensBuilder();
    final watch = _createWatch()..start();
    while (watch.elapsedMicroseconds <= 1000 &&
        !_tokenizer.store.allStatesValid) {
      _tokenizer.updateTokensUntilLine(
        builder,
        _tokenizer.store.firstInvalidEndStateLineNumberOrMax,
      );
    }
    _backgroundTokenStore.setTokens(builder.finalize());
    checkFinished();
  }

  void checkFinished() {
    if (!_isDisposed && _tokenizer.store.allStatesValid) {
      _backgroundTokenStore.backgroundTokenizationFinished();
    }
  }

  @override
  void requestTokens(int startLineNumber, int endLineNumberExclusive) =>
      _tokenizer.store.invalidateEndStateRange(
        LineRange(startLineNumber, endLineNumberExclusive),
      );

  @override
  void reportMismatchingTokens(int lineNumber) {}
}
