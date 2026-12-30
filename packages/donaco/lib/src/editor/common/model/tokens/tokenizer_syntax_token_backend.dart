import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../core/position.dart';
import '../../core/ranges/line_range.dart';
import '../../encoded_token_attributes.dart';
import '../../languages.dart';
import '../../model.dart';
import '../../text_model_events.dart';
import '../../tokenization_text_model_part.dart';
import '../../tokens/contiguous_multiline_tokens.dart';
import '../../tokens/contiguous_multiline_tokens_builder.dart';
import '../../tokens/contiguous_tokens_store.dart';
import '../../tokens/line_tokens.dart';
import '../mirror_text_model.dart';
import '../text_model_tokens.dart';
import 'abstract_syntax_token_backend.dart';

/// For TextMate, and every other tokenizer that goes line by line.
class TokenizerSyntaxTokenBackend(
  super.languageIdCodec,
  super.textModel,
  final String Function() _getLanguageId,
  AttachedViews attachedViews,
) extends AbstractSyntaxTokenBackend {
  this {
    registerDisposable(_backgroundTokenizer);
    registerDisposable(_debugBackgroundTokenizer);
    registerDisposable(_attachedViewHandlers);
    registerDisposable(
      tokenizationRegistry.onDidChange.listen((event) {
        if (event.changedLanguages.contains(_getLanguageId())) {
          resetTokenization();
        }
      }),
    );

    resetTokenization();

    registerDisposable(
      attachedViews.onDidChangeVisibleRanges.listen((event) {
        final (:view, :state) = event;
        if (state == null) {
          _attachedViewHandlers.deleteAndDispose(view);
          return;
        }
        var handler = _attachedViewHandlers.get(view);
        if (handler == null) {
          handler = AttachedViewHandler(
            _refreshRanges,
            refreshTokensQuickly: _refreshRangesQuickly,
            hasTokenizer: () => _tokenizer != null,
          );
          _attachedViewHandlers.set(view, handler);
        }
        handler.handleStateChange(state);
      }),
    );
  }

  TokenizerWithStateStore? _tokenizer;

  @override
  BackgroundTokenizationState get backgroundTokenizationState =>
      _backgroundTokenizationState;
  BackgroundTokenizationState _backgroundTokenizationState = .inProgress;

  /// What the background tokenizer of now writes into.
  _BackgroundStore? _backgroundStore;

  /// The one in [_backgroundTokenizer] if it is ours, otherwise null.
  DefaultBackgroundTokenizer? _defaultBackgroundTokenizer;
  final _backgroundTokenizer = MutableDisposable<IBackgroundTokenizer>();

  late final _tokens = ContiguousTokensStore(languageIdCodec);

  /// What a background tokenizer says that is only there to be compared.
  _DebugStore? _debugStore;
  final _debugBackgroundTokenizer = MutableDisposable<IBackgroundTokenizer>();

  final _attachedViewHandlers =
      DisposableMap<IAttachedView, AttachedViewHandler>.identity();

  @override
  void dispose() {
    _backgroundStore = null;
    _debugStore = null;
    // Release the tokens, in case someone leaks a reference to the model.
    _tokens.flush();
    super.dispose();
  }

  @override
  void resetTokenization({bool fireTokenChangeEvent = true}) {
    _tokens.flush();
    _debugStore = null;
    if (fireTokenChangeEvent) {
      didChangeTokens.fire(
        ModelTokensChangedEvent(
          semanticTokensApplied: false,
          ranges: [(fromLineNumber: 1, toLineNumber: textModel.lineCount)],
        ),
      );
    }

    _backgroundStore = null;
    _defaultBackgroundTokenizer = null;
    _backgroundTokenizer.clear();
    _debugBackgroundTokenizer.clear();
    _tokenizer = _createTokenizer();
    if (_tokenizer case final tokenizer?) {
      _startBackgroundTokenizers(tokenizer);
    }

    _refreshAllVisibleLineTokens();
  }

  TokenizerWithStateStore? _createTokenizer() {
    if (textModel.isTooLargeForTokenization) {
      return null;
    }
    final support = tokenizationRegistry.get(_getLanguageId());
    if (support == null) {
      return null;
    }
    final IState initialState;
    try {
      initialState = support.getInitialState();
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
      return null;
    }
    return TokenizerWithStateStore(
      textModel,
      support,
      initialState,
      languageIdCodec,
    );
  }

  void _startBackgroundTokenizers(TokenizerWithStateStore tokenizer) {
    final support = tokenizer.tokenizationSupport;
    final store = _backgroundStore = _BackgroundStore(this);
    final onlyVerifies = support.backgroundTokenizerShouldOnlyVerifyTokens;

    final own = onlyVerifies
        ? null
        : support.createBackgroundTokenizer(textModel, store);
    if (!identical(_backgroundStore, store)) {
      // It gave tokens at once, and a listener made the tokens begin again.
      own?.dispose();
      return;
    }
    if (own != null) {
      _backgroundTokenizer.value = own;
    } else {
      _backgroundTokenizer.value = _defaultBackgroundTokenizer =
          DefaultBackgroundTokenizer(tokenizer, store)..handleChanges();
    }

    if (onlyVerifies) {
      final debugStore = _debugStore = _DebugStore(
        this,
        languageIdCodec,
        textModel,
      );
      final verifying = support.createBackgroundTokenizer(
        textModel,
        debugStore,
      );
      if (identical(_debugStore, debugStore)) {
        _debugBackgroundTokenizer.value = verifying;
      } else {
        verifying?.dispose();
      }
    }
  }

  @override
  void handleDidChangeAttached() =>
      _defaultBackgroundTokenizer?.handleChanges();

  @override
  void handleDidChangeContent(ModelContentChangedEvent event) {
    if (event.isFlush) {
      // Don't fire the event, as the view might not have got the text change
      // event yet
      resetTokenization(fireTokenChangeEvent: false);
      return;
    }
    // Without a tokenizer there is nothing that the text could move.
    final tokenizer = _tokenizer;
    if (event.isEolChange || tokenizer == null) {
      return;
    }
    tokenizer.forgetGuesses();
    for (final ModelContentChange(:range, :lines) in event.changes) {
      final (:eolCount, :firstLineLength, lastLineLength: _, eol: _) = lines;
      final line = range.startLineNumber;
      final oldCount = range.endLineNumber - line + 1;
      _tokens.acceptEdit(
        range,
        eolCount: eolCount,
        firstLineLength: firstLineLength,
      );
      tokenizer.store.acceptChange(line, oldCount, eolCount + 1);
      if (_debugStore case final debug?) {
        debug.tokens.acceptEdit(
          range,
          eolCount: eolCount,
          firstLineLength: firstLineLength,
        );
        debug.states.acceptChange(line, oldCount, eolCount + 1);
      }
    }
    _defaultBackgroundTokenizer?.handleChanges();
  }

  /// With [areHeuristic], [tokens] are only a guess, and the background
  /// tokenizer has to do the lines that changed.
  void _setTokens(
    List<ContiguousMultilineTokens> tokens, {
    bool areHeuristic = false,
  }) {
    final changes = _tokens.setMultilineTokens(tokens, textModel);
    if (changes.isEmpty) {
      return;
    }
    if (areHeuristic) {
      // We overrode tokens with heuristically computed ones.
      // Because old states might get reused (thus stopping invalidation),
      // we have to explicitly request the tokens for the changed ranges again.
      // This is before the event, whose listeners can change the lines.
      for (final (:fromLineNumber, :toLineNumber) in changes) {
        _backgroundTokenizer.value?.requestTokens(
          fromLineNumber,
          toLineNumber + 1,
        );
      }
    }
    didChangeTokens.fire(
      ModelTokensChangedEvent(semanticTokensApplied: false, ranges: changes),
    );
  }

  void _setFontInfo(FontTokensUpdate changes) =>
      didChangeFontTokens.fire(ModelFontTokensChangedEvent(changes));

  void _handleBackgroundTokenizationFinished() {
    // After a full tokenization the state does not go back to progressing.
    if (_backgroundTokenizationState == .inProgress) {
      _backgroundTokenizationState = .completed;
      didChangeBackgroundTokenizationState.fire(null);
    }
  }

  void _refreshAllVisibleLineTokens() => _refreshRanges(
    LineRange.joinMany([
      for (final MapEntry(value: handler) in _attachedViewHandlers.entries)
        handler.lineRanges,
    ]),
  );

  void _refreshRanges(List<LineRange> ranges) {
    for (final range in ranges) {
      _refreshRange(range, isLimited: false);
    }
  }

  /// Returns whether nothing is left for [_refreshRanges].
  bool _refreshRangesQuickly(List<LineRange> ranges) {
    var isDone = true;
    for (final range in ranges) {
      isDone = _refreshRange(range, isLimited: true) && isDone;
    }
    return isDone;
  }

  /// The time for the lines in view while they scroll.
  final TokenizationBudget _budget = createBudget();

  @visibleForTesting
  static TokenizationBudget Function() createBudget = TokenizationBudget.new;

  /// Returns whether nothing is left for a call without a limit.
  bool _refreshRange(LineRange range, {required bool isLimited}) {
    final tokenizer = _tokenizer;
    // Who heard of the tokens of the range before can have disposed of the text.
    if (tokenizer == null || store.isDisposed) {
      return true;
    }

    final lineCount = textModel.lineCount;
    final builder = ContiguousMultilineTokensBuilder();
    late final bool areHeuristic;
    _budget.spend(
      isLimited: isLimited,
      () => areHeuristic = tokenizer.tokenizeHeuristically(
        builder,
        range.startLineNumber.clamp(1, lineCount),
        math.min(lineCount, range.endLineNumberExclusive - 1),
        budget: _budget,
      ),
    );
    // Before the event, whose listeners can use the budget too.
    final isDone = !_budget.hasLeftOut;
    _setTokens(builder.finalize(), areHeuristic: areHeuristic);
    _defaultBackgroundTokenizer?.checkFinished();
    return isDone;
  }

  @override
  void forceTokenization(int lineNumber) {
    final tokenizer = _tokenizer;
    if (tokenizer == null) {
      return;
    }
    final builder = ContiguousMultilineTokensBuilder();
    tokenizer.updateTokensUntilLine(builder, lineNumber);
    _setTokens(builder.finalize());
    _defaultBackgroundTokenizer?.checkFinished();
  }

  @override
  bool hasAccurateTokensForLine(int lineNumber) =>
      _tokenizer?.hasAccurateTokensForLine(lineNumber) ?? true;

  @override
  bool isCheapToTokenize(int lineNumber) =>
      _tokenizer?.isCheapToTokenize(lineNumber) ?? true;

  @override
  LineTokens getLineTokens(int lineNumber) {
    final text = textModel.getLineContent(lineNumber);
    final languageId = _getLanguageId();
    final result = _tokens.getTokens(languageId, lineNumber - 1, text);
    if ((_debugStore, _tokenizer) case (final debug?, final tokenizer?)
        when debug.states.firstInvalidEndStateLineNumberOrMax > lineNumber &&
            tokenizer.store.firstInvalidEndStateLineNumberOrMax > lineNumber &&
            !result.equals(
              debug.tokens.getTokens(languageId, lineNumber - 1, text),
            )) {
      _debugBackgroundTokenizer.value?.reportMismatchingTokens(lineNumber);
    }
    return result;
  }

  @override
  StandardTokenType getTokenTypeIfInsertingCharacter(
    int lineNumber,
    int column,
    String character,
  ) {
    if (_tokenizer == null) {
      return .other;
    }
    final Position(lineNumber: line, column: validColumn) = textModel
        .validatePosition(Position(lineNumber, column));
    forceTokenization(line);
    // A listener can take the tokenizer away, dispose of the model, or change
    // the text.
    final tokenizer = _tokenizer;
    if (tokenizer == null ||
        textModel.isDisposed ||
        line > textModel.lineCount) {
      return .other;
    }
    return tokenizer.getTokenTypeIfInsertingCharacter(
      Position(line, math.min(validColumn, textModel.getLineMaxColumn(line))),
      character,
    );
  }

  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    forceTokenization(lineNumber);
    return _tokenizer?.tokenizeLinesAt(lineNumber, lines);
  }

  @override
  bool get hasTokens => _tokens.hasTokens;
}

/// Takes what the background tokenizer finds.
///
/// It takes nothing from a tokenizer whose place another one has taken, such as
/// an answer that comes after the language has changed.
class _BackgroundStore(final TokenizerSyntaxTokenBackend _backend)
    implements IBackgroundTokenizationStore {
  bool get _isCurrent => identical(_backend._backgroundStore, this);

  @override
  void setTokens(List<ContiguousMultilineTokens> tokens) {
    if (_isCurrent) {
      _backend._setTokens(tokens);
    }
  }

  @override
  void setFontInfo(FontTokensUpdate changes) {
    if (_isCurrent) {
      _backend._setFontInfo(changes);
    }
  }

  @override
  void setEndState(int lineNumber, IState state) {
    final store = _isCurrent ? _backend._tokenizer?.store : null;
    final firstInvalid = store?.firstInvalidEndStateLineNumber;
    // Don't accept states for definitely valid states, the renderer is ahead of
    // the worker!
    if (firstInvalid != null && lineNumber >= firstInvalid) {
      store!.setEndState(lineNumber, state);
    }
  }

  @override
  void backgroundTokenizationFinished() {
    if (_isCurrent) {
      _backend._handleBackgroundTokenizationFinished();
    }
  }
}

/// Keeps what a background tokenizer finds, to compare it with our tokens.
class _DebugStore(
  final TokenizerSyntaxTokenBackend _backend,
  ILanguageIdCodec languageIdCodec,
  final ITextModel _textModel,
) implements IBackgroundTokenizationStore {
  final tokens = ContiguousTokensStore(languageIdCodec);
  final states = TrackingTokenizationStateStore(_textModel.lineCount);

  bool get _isCurrent => identical(_backend._debugStore, this);

  @override
  void setTokens(List<ContiguousMultilineTokens> tokens) {
    if (_isCurrent) {
      this.tokens.setMultilineTokens(tokens, _textModel);
    }
  }

  @override
  void setFontInfo(FontTokensUpdate changes) {
    if (_isCurrent) {
      _backend._setFontInfo(changes);
    }
  }

  @override
  void setEndState(int lineNumber, IState state) =>
      states.setEndState(lineNumber, state);

  @override
  void backgroundTokenizationFinished() {}
}
