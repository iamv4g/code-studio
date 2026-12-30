import 'dart:async';

import 'package:meta/meta.dart';

import '../../../../base/common/async.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../core/ranges/line_range.dart';
import '../../encoded_token_attributes.dart';
import '../../languages.dart';
import '../../model.dart';
import '../../text_model_events.dart';
import '../../tokenization_text_model_part.dart';
import '../../tokens/line_tokens.dart';
import '../text_model.dart';

/// The editors that show a text model.
class AttachedViews() implements IDisposable {
  final _onDidChangeVisibleRanges =
      Emitter<({IAttachedView view, AttachedViewState? state})>();

  /// Says what a view shows now. The state is null when the view is gone.
  Event<({IAttachedView view, AttachedViewState? state})>
  get onDidChangeVisibleRanges => _onDidChangeVisibleRanges.event;

  IAttachedView attachView() => _AttachedView(this);

  void detachView(IAttachedView view) =>
      _onDidChangeVisibleRanges.fire((view: view, state: null));

  @override
  void dispose() => _onDidChangeVisibleRanges.dispose();
}

/// What a view shows.
class const AttachedViewState(
  final List<LineRange> visibleLineRanges, {

  /// Whether the view has stopped to scroll.
  required final bool stabilized,
});

class _AttachedView(final AttachedViews _views) implements IAttachedView {
  @override
  void setVisibleLines(
    List<({int startLineNumber, int endLineNumber})> visibleLines, {
    required bool stabilized,
  }) => _views._onDidChangeVisibleRanges.fire((
    view: this,
    state: AttachedViewState([
      for (final (:startLineNumber, :endLineNumber) in visibleLines)
        LineRange(startLineNumber, endLineNumber + 1),
    ], stabilized: stabilized),
  ));
}

/// Asks for the tokens of what one view shows, at once when the view stands
/// still. While it scrolls it asks before the next picture for what is done quickly, and
/// for the rest after a while.
class AttachedViewHandler(
  final void Function(List<LineRange>) _refreshTokens, {

  /// Makes tokens as long as it takes no time that anyone notices. Returns whether these
  /// are all.
  required final bool Function(List<LineRange>) _refreshTokensQuickly,

  /// Without a tokenizer there is nothing to ask for. A new one gives all views their
  /// tokens by itself.
  required final bool Function() _hasTokenizer,
}) extends Disposable {
  this {
    registerDisposable(_runner);
  }

  late final _runner = RunOnceScheduler(
    _update,
    const Duration(milliseconds: 50),
  );

  List<LineRange> _computedLineRanges = const [];

  List<LineRange> get lineRanges => _lineRanges;
  List<LineRange> _lineRanges = const [];

  void _update() {
    if (_equalRanges(_computedLineRanges, _lineRanges)) {
      return;
    }
    _computedLineRanges = _lineRanges;
    _refreshTokens(_lineRanges);
  }

  static bool _equalRanges(List<LineRange> a, List<LineRange> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  void handleStateChange(AttachedViewState state) {
    _lineRanges = state.visibleLineRanges;
    if (!_hasTokenizer()) {
      _computedLineRanges = _lineRanges;
      return;
    }
    if (state.stabilized) {
      _runner.cancel();
      _update();
    } else if (_equalRanges(_computedLineRanges, _lineRanges)) {
      // As after most changes of the text.
      _runner.cancel();
    } else {
      _runner.schedule();
      if (!_isAsked) {
        _isAsked = true;
        // Not now, in the middle of a scroll or of a change of the text of which not all
        // have heard. This is still before the next picture.
        scheduleMicrotask(_updateQuickly);
      }
    }
  }

  /// Whether [_updateQuickly] is still to come.
  bool _isAsked = false;

  void _updateQuickly() {
    _isAsked = false;
    // Not after this was disposed of either
    if (!_runner.isScheduled) {
      return;
    }
    final ranges = _lineRanges;
    if (_refreshTokensQuickly(ranges)) {
      _computedLineRanges = ranges;
      // Who heard of the tokens can have scrolled.
      if (identical(ranges, _lineRanges)) {
        _runner.cancel();
      }
    } else {
      // Some lines can have others now, so that also those of before are not done.
      _computedLineRanges = const [];
    }
  }
}

/// Where the tokens of the syntax come from.
///
/// Upstream has two: `TokenizerSyntaxTokenBackend` and one for tree-sitter,
/// which is not ported.
abstract class AbstractSyntaxTokenBackend(
  @protected final ILanguageIdCodec languageIdCodec,
  @protected final TextModel textModel,
) extends Disposable {
  this {
    registerDisposable(didChangeBackgroundTokenizationState);
    registerDisposable(didChangeTokens);
    registerDisposable(didChangeFontTokens);
  }

  BackgroundTokenizationState get backgroundTokenizationState;

  @protected
  final didChangeBackgroundTokenizationState = Emitter<void>();
  Event<void> get onDidChangeBackgroundTokenizationState =>
      didChangeBackgroundTokenizationState.event;

  @protected
  final didChangeTokens = Emitter<ModelTokensChangedEvent>();
  Event<ModelTokensChangedEvent> get onDidChangeTokens => didChangeTokens.event;

  @protected
  final didChangeFontTokens = Emitter<ModelFontTokensChangedEvent>();
  Event<ModelFontTokensChangedEvent> get onDidChangeFontTokens =>
      didChangeFontTokens.event;

  void resetTokenization({bool fireTokenChangeEvent = true});

  void handleDidChangeAttached();

  void handleDidChangeContent(ModelContentChangedEvent event);

  void forceTokenization(int lineNumber);

  bool hasAccurateTokensForLine(int lineNumber);

  bool isCheapToTokenize(int lineNumber);

  void tokenizeIfCheap(int lineNumber) {
    if (isCheapToTokenize(lineNumber)) {
      forceTokenization(lineNumber);
    }
  }

  LineTokens getLineTokens(int lineNumber);

  StandardTokenType getTokenTypeIfInsertingCharacter(
    int lineNumber,
    int column,
    String character,
  );

  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines);

  bool get hasTokens;
}
