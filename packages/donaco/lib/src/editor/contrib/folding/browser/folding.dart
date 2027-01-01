import 'dart:async';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../../base/common/async.dart';
import '../../../../base/common/cancellation.dart';
import '../../../../base/common/errors.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../browser/controller/mouse_target.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/stable_editor_scroll.dart';
import '../../../browser/view/view_user_input_events.dart';
import '../../../browser/widget/code_editor/code_editor.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/languages.dart';
import '../../../common/model.dart';
import '../../../common/text_model_events.dart';
import 'folding_decorations.dart';
import 'folding_model.dart';
import 'folding_ranges.dart';
import 'hidden_range_model.dart';
import 'indent_range_provider.dart';
import 'region_provider.dart';
import 'syntax_range_provider.dart';

/// What is folded in an editor, for its [EditorViewState].
@immutable
class const FoldingViewState(
  final List<FoldMemento> regions, {

  /// They are not folded again when the user has unfolded them.
  required final bool hasFoldedImports,
});

/// Folds the lines of the text in one editor.
class FoldingController(final CodeEditor _editor)
    extends Disposable
    implements IEditorContributionWithState<FoldingViewState> {
  static const contribution = EditorContribution(FoldingController.new);

  this {
    registerDisposable(_editor.onDidChangeOptions.listen(_followOptions));
    _start();
  }

  late final _textListener = registerDisposable(
    MutableDisposable<IDisposable>(),
  );
  late final _folding = registerDisposable(MutableDisposable<_TextFolding>());

  /// How many regions there may be and were found, for an application that says so.
  late final FoldingLimit limit = registerDisposable(
    FoldingLimit(() => _editor.getOption(.foldingMaximumRegions)),
  );

  void _start() {
    _folding.clearAndLeak()?.dispose();
    // Who has heard of the end of the old one can have started it again.
    if (_folding.value != null) return;
    if (!_editor.getOption(.folding)) {
      _textListener.value = null;
      return;
    }
    _textListener.value ??= _editor.onDidChangeText.listen((_) => _start());
    if (_editor.hasOpenText && !_editor.text.isTooLargeForTokenization) {
      _folding.value = _TextFolding(_editor, limit);
    }
  }

  void _followOptions(ConfigurationChangedEvent event) {
    if (event.hasChanged(.folding)) {
      _start();
    } else {
      _folding.value?.followOptions(event);
    }
  }

  /// The regions of the text as it is now.
  ///
  /// It is a future if somebody has to be waited for, such as a provider of the language.
  /// Null if the text cannot be folded, or if it has changed while it was waited for.
  FutureOr<FoldingModel?> getModel() => _folding.value?.getModel();

  /// Gives the regions to [change] and shows where the first selection starts then. It is
  /// a future if [getModel] is one.
  FutureOr<void> change(void Function(FoldingModel model) change) {
    void run(FoldingModel? model) {
      if (model == null) return;
      change(model);
      if (_editor.hasOpenText) reveal(_editor.selection.startPosition);
    }

    final model = getModel();
    if (model is Future<FoldingModel?>) return model.then(run);
    run(model);
  }

  /// Looks at the text again, after regions of the user that were in the way of others have
  /// gone.
  void refresh() => _folding.value?.refresh();

  /// Shows [position] if it is not in view.
  void reveal(Position position) => _editor.reveal(
    Range.fromPositions(position),
    place: .centerIfOutsideViewport,
  );

  @override
  FoldingViewState? saveViewState() => _folding.value?.save();

  @override
  void restoreViewState(FoldingViewState state) =>
      _folding.value?.restore(state);
}

/// While the user types, the text is looked at after a pause.
@visibleForTesting
const kMinFoldingDelay = Duration(milliseconds: 200);

/// The pause after a look that took as long as [next]. The one before it counts twice.
@visibleForTesting
Duration averageDelay(Duration last, Duration next) => Duration(
  microseconds: ((last * 2 + next).inMicroseconds ~/ 3).clamp(
    kMinFoldingDelay.inMicroseconds,
    const Duration(seconds: 40).inMicroseconds,
  ),
);

/// The regions of one text, as long as the editor shows it and folds.
class _TextFolding(final CodeEditor _editor, final FoldingLimit _limit)
    extends Disposable {
  this {
    for (final listener in [
      _text.onDidChangeContent.listen(_followEdit),
      _editor.onDidChangeTextOptions.listen((event) {
        if (event.tabSize) updateWhenIdle();
      }),
      _editor.onDidChangeLanguage.listen((_) => _changeProvider()),
      _editor.onDidChangeLanguageConfiguration.listen((_) => _changeProvider()),
      _editor.languageFeatures.foldingRange.onDidChange.listen((_) {
        if (_languageProviders case final asked?
            when !_findLanguageProviders().equals(asked)) {
          _changeProvider();
        }
      }),
      _editor.onDidChangeCursor.listen((_) => _followCursor()),
      _hidden.onDidChange.listen(_hide),
      _editor.mouseEvents.onDown.listen(_onMouseDown),
      _editor.mouseEvents.onUp.listen(_onMouseUp),
    ]) {
      registerDisposable(listener);
    }
    updateWhenIdle();
  }

  final ITextModel _text = _editor.text;

  late final _decorations = FoldingDecorations(_editor, _text);
  late final _model = registerDisposable(FoldingModel(_text, _decorations));
  late final _hidden = registerDisposable(HiddenRangeModel(_model));

  /// Whether the imports were folded because of the option `foldingImportsByDefault`.
  bool _hasFoldedImports = false;
  bool _isRestoring = false;

  bool _isOver = false;

  /// False when something has come too late.
  bool get _isShown =>
      !_isOver && _editor.hasOpenText && identical(_editor.text, _text);

  @override
  void dispose() {
    _cancel();
    super.dispose();
    if (_isShown) _setHiddenAreas(const []);
    _isOver = true;
    _answerCommands();
  }

  // region Finding the regions

  /// As long as it took to find the regions lately, so that a slow provider is not asked
  /// more often than it can answer.
  Duration _delay = kMinFoldingDelay;

  /// The next look at the text. Null if none is needed.
  final _next = MutableDisposable<IDisposable>();

  /// The question that is asked now, or whose answer is waited for.
  CancellationTokenSource? _pending;

  /// Ends when the regions are those of the text, or when nobody can have them any more.
  Completer<void>? _commands;

  /// Those that were asked last, or null if none was asked yet.
  List<IFoldingRangeProvider>? _languageProviders;
  late final _provider = registerDisposable(
    MutableDisposable<IRegionProvider>(),
  );

  void _cancel() {
    _next.value = null;
    final pending = _pending;
    _pending = null;
    pending?.cancel();
  }

  void _answerCommands() {
    final commands = _commands;
    _commands = null;
    commands?.complete();
  }

  void _updateSoon() {
    _cancel();
    final timer = Timer(_delay, _update);
    _next.value = toDisposable(timer.cancel);
  }

  void updateWhenIdle() {
    _cancel();
    _next.value = runWhenGlobalIdle((_) => _update());
  }

  void _changeProvider() {
    _provider.value = null;
    updateWhenIdle();
  }

  List<IFoldingRangeProvider> _findLanguageProviders() =>
      _editor.getOption(.foldingStrategy) == .auto
      ? _editor.languageFeatures.foldingRange.ordered(_text)
      : const [];

  IRegionProvider _createProvider() {
    final indentation = IndentRangeProvider(
      _text,
      _editor.services.languageConfigurations,
      _limit,
    );
    final providers = _languageProviders = _findLanguageProviders();
    return providers.isEmpty
        ? indentation
        : SyntaxRangeProvider(
            _text,
            providers,
            _limit,
            fallback: indentation,
            onDidChange: _updateSoon,
          );
  }

  void refresh() {
    _cancel();
    _update();
  }

  /// Looks at the text now, unless an answer about it is waited for already.
  ///
  /// Who is asked can do anything meanwhile, also cancel the question.
  void _update() {
    if (_pending != null) return;
    _next.value = null;
    final stopwatch = Stopwatch()..start();
    final source = _pending = CancellationTokenSource();

    void end([FoldingRegions? regions]) {
      if (!identical(_pending, source)) return;
      _pending = null;
      if (regions != null && _isShown) {
        _delay = averageDelay(_delay, stopwatch.elapsed);
        _show(regions);
      }
      if (_isCurrent) _answerCommands();
    }

    void fail(Object error, StackTrace stackTrace) {
      onUnexpectedError(error, stackTrace);
      end();
    }

    try {
      final answer = (_provider.value ??= _createProvider()).compute(
        source.token,
      );
      answer is Future<FoldingRegions?>
          ? answer.then(end, onError: fail)
          : end(answer);
    } catch (error, stackTrace) {
      fail(error, stackTrace);
    }
  }

  /// Whether the regions are those of the text, and nobody is asked for others.
  bool get _isCurrent => _next.value == null && _pending == null;

  void _show(FoldingRegions regions) {
    StableEditorScroll? scroll;
    if (!_hasFoldedImports &&
        _editor.getOption(.foldingImportsByDefault) &&
        regions.setCollapsedAllOfKind(.imports, isCollapsed: true)) {
      _hasFoldedImports = true;
      scroll = StableEditorScroll(_editor);
    }
    _model.update(regions, SelectedLines(_editor.selections));
    scroll?.restore();
  }

  FutureOr<FoldingModel?> getModel() {
    if (!_isCurrent) _update();
    if (_isCurrent) return _model;
    // Where the question is cancelled for another one, that is waited for.
    final version = _text.versionId;
    return (_commands ??= Completer()).future.then(
      (_) => _isShown && _text.versionId == version ? _model : null,
    );
  }

  // endregion

  // region What the user does

  void followOptions(ConfigurationChangedEvent event) {
    if (event.hasChanged(.foldingStrategy)) _changeProvider();
    if (event.hasChanged(.showFoldingControls) ||
        event.hasChanged(.foldingHighlight)) {
      _decorations.readOptions();
      updateWhenIdle();
    }
    if (event.hasChanged(.foldingMaximumRegions)) updateWhenIdle();
  }

  void _followEdit(ModelContentChangedEvent event) {
    _hidden.follow(event);
    _updateSoon();
    // Who waits wanted the regions of the text before.
    _answerCommands();
  }

  /// Runs while a cursor is where it may not be seen, and never at rest. Who goes from
  /// place to place, as with "Find Next", does not unfold all of them.
  late final _revealSoon = registerDisposable(
    RunOnceScheduler(_revealCursors, const Duration(milliseconds: 200)),
  );

  void _followCursor() {
    final HiddenRangeModel(:hiddenRanges, :isOutdated, :isHidden) = _hidden;
    if (hiddenRanges.isNotEmpty &&
        (isOutdated ||
            _editor.selections.any(
              (selection) => isHidden(selection.selectionStartLineNumber),
            ))) {
      _revealSoon.schedule();
    } else if (_revealSoon.isScheduled) {
      _revealSoon.cancel();
    }
  }

  void _revealCursors() {
    void reveal(FoldingModel? model) {
      if (model == null || !_isShown) return;
      final selections = _editor.selections;
      final hiding = [
        for (final selection in selections)
          if (selection.selectionStartLineNumber case final line
              when _hidden.isHidden(line))
            ...model.getAllRegionsAtLine(
              line,
              (region, _) =>
                  region.isCollapsed && region.startLineNumber < line,
            ),
      ];
      if (hiding.isEmpty) return;
      model.toggleCollapseState(hiding);
      if (!_isShown) return;
      _editor.reveal(
        Range.fromPositions(selections.first.position),
        place: .centerIfOutsideViewport,
      );
    }

    final model = getModel();
    model is Future<FoldingModel?> ? model.then(reveal) : reveal(model);
  }

  /// Hides the lines in [ranges], and takes the cursors out of them.
  void _hide(List<Range> ranges) {
    if (!_isShown) return;
    if (!_isRestoring) {
      final selections = _hidden.adjustSelections(_editor.selections);
      if (selections != null) _editor.selections = selections;
      // Who has heard of it can have folded something else.
      if (!_isShown || !identical(ranges, _hidden.hiddenRanges)) return;
    }
    _setHiddenAreas(ranges);
  }

  void _setHiddenAreas(List<Range> ranges) => _editor.viewModel.setHiddenAreas(
    ranges,
    source: FoldingController.contribution,
  );

  // endregion

  // region The mouse

  /// What lies nearer to the numbers of the lines belongs to the signs of changed lines.
  static const _spaceBeforeArrow = 4;

  /// Where a button was pressed that folds or unfolds when it is let go there.
  ({int lineNumber, bool isOnArrow})? _pressed;

  void _onMouseDown(EditorMouseEvent event) {
    _pressed = null;
    if (event.input.button == .right) return;
    final target = event.target;
    final isOnArrow = target is MarginTarget;
    if (switch (target) {
      MarginTarget(
        part: .lineDecorations,
        isAfterLines: false,
        :final offset,
      ) =>
        offset - _editor.getOption(.layoutInfo).decorationsLeft >=
            _spaceBeforeArrow,
      EmptyTarget(isOutsideLines: false) =>
        _hidden.hiddenRanges.isNotEmpty &&
            _editor.getOption(.unfoldOnClickAfterEndOfLine),
      TextTarget() => _hidden.hiddenRanges.isNotEmpty && _isAtLineEnd(target),
      _ => false,
    }) {
      _pressed = (
        lineNumber: target.range!.startLineNumber,
        isOnArrow: isOnArrow,
      );
    }
  }

  bool _isAtLineEnd(MouseTarget target) => switch (target.range) {
    Range(:final startLineNumber, :final startColumn) =>
      startColumn == _text.getLineMaxColumn(startLineNumber),
    null => false,
  };

  void _onMouseUp(EditorMouseEvent event) {
    final EditorMouseEvent(:input, :target) = event;
    final pressed = _pressed;
    _pressed = null;
    if (pressed == null) return;
    final (:lineNumber, :isOnArrow) = pressed;
    if (target.range?.startLineNumber != lineNumber ||
        !switch (target) {
          MarginTarget(part: .lineDecorations, isAfterLines: false)
              when isOnArrow =>
            true,
          _ => !isOnArrow && _isAtLineEnd(target),
        }) {
      return;
    }
    final region = _model.getRegionAtLine(lineNumber);
    if (region == null ||
        region.startLineNumber != lineNumber ||
        !isOnArrow && !region.isCollapsed) {
      return;
    }
    _model.toggleCollapseState(
      input.altKey
          ? _findAround(region)
          : input.shiftKey || input.button == .middle
          ? _findWithin(region)
          : [region],
    );
    if (!_isShown) return;
    _editor.reveal(
      Range.fromPositions(Position(lineNumber, 1)),
      place: .centerIfOutsideViewport,
    );
  }

  /// All others that [region] is not in and that are not in it: those that are folded, or
  /// all if none is.
  List<FoldingRegion> _findAround(FoldingRegion region) {
    final others = _model.getRegionsInside(
      null,
      (other, _) => !other.isInside(region) && !region.isInside(other),
    );
    final folded = [
      for (final other in others)
        if (other.isCollapsed) other,
    ];
    return folded.isEmpty ? others : folded;
  }

  /// Those in [region] that are as it is, and the region itself to unfold it, or when all in
  /// it are folded already.
  List<FoldingRegion> _findWithin(FoldingRegion region) {
    final inside = _model.getRegionsInside(
      region,
      (other, _) => other.isCollapsed == region.isCollapsed,
    );
    return [...inside, if (region.isCollapsed || inside.isEmpty) region];
  }

  // endregion

  FoldingViewState save() => FoldingViewState(
    _model.getMemento(),
    hasFoldedImports: _hasFoldedImports,
  );

  void restore(FoldingViewState state) {
    _hasFoldedImports = state.hasFoldedImports;
    if (state.regions.isEmpty) return;
    _isRestoring = true;
    try {
      _model.applyMemento(state.regions);
    } finally {
      _isRestoring = false;
    }
    _followCursor();
  }
}
