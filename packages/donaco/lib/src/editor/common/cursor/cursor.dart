import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../../../base/common/errors.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/strings.dart' as strings;
import '../coordinates_converter.dart';
import '../core/edit_operation.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor_common.dart';
import '../cursor_events.dart';
import '../editor_common.dart';
import '../model.dart';
import '../model/text_model.dart';
import '../text_model_edit_source.dart';
import '../text_model_events.dart';
import '../view_events.dart';
import '../view_model_event_dispatcher.dart';
import 'command_executor.dart' as command_executor;
import 'cursor_collection.dart';
import 'cursor_context.dart';
import 'cursor_delete_operations.dart';
import 'cursor_type_edit_operations.dart';
import 'cursor_type_operations.dart';

/// The cursors of an editor and all that they type and delete.
///
/// Each method that can change something gets a collector for the events. The
/// caller sends them.
class CursorsController._(
  final ITextModel _model,
  final ICursorSimpleModel _viewModel,
  final ICoordinatesConverter _coordinatesConverter,
  var CursorContext _context,
) extends Disposable {
  new(
    ITextModel model,
    ICursorSimpleModel viewModel,
    ICoordinatesConverter coordinatesConverter,
    CursorConfiguration cursorConfig,
  ) : this._(
        model,
        viewModel,
        coordinatesConverter,
        CursorContext(model, viewModel, coordinatesConverter, cursorConfig),
      );

  CursorCollection _cursors = CursorCollection(_context);

  /// The version of the text that the cursors know of.
  int _knownModelVersionId = _model.versionId;

  /// Whether the text changes because of something that this object does.
  bool _isHandling = false;
  _CompositionState? _compositionState;
  ColumnSelectData? _columnSelectData;
  List<_AutoClosedAction> _autoClosedActions = [];

  /// Whether the editor has the focus. Only then undo and redo move the cursors
  /// to where they were.
  bool hasFocus = false;

  /// What the last edit was, which decides where a step to undo ends.
  EditOperationType prevEditOperationType = .other;

  CursorConfiguration get _config => _context.cursorConfig;

  /// Whether the editor has let go of the text. Who hears of an edit can do that
  /// in the middle of it. The edit goes on, as long as the text itself is there.
  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    _forgetDecorations();
    // The lines of the view follow the text no more. An edit that goes on needs only
    // the text.
    _context = CursorContext(
      _model,
      _model,
      IdentityCoordinatesConverter(_model),
      _config,
    );
    _cursors.updateContext(_context);
    super.dispose();
  }

  /// Takes what the cursors have there out of the text.
  void _forgetDecorations() {
    if (!_model.isDisposed) {
      _cursors.stopTrackingSelections();
      for (final action in _autoClosedActions) {
        action.dispose();
      }
    }
    _autoClosedActions = [];
  }

  void updateConfiguration(CursorConfiguration cursorConfig) {
    _context = CursorContext(
      _model,
      _viewModel,
      _coordinatesConverter,
      cursorConfig,
    );
    _cursors.updateContext(_context);
  }

  /// Has to be called when the view shows other lines for the same text.
  void onLineMappingChanged(ViewModelEventsCollector events) {
    if (_knownModelVersionId != _model.versionId) {
      // There are model change events that I didn't yet receive.
      //
      // This can happen when editing the model, and the view model receives the
      // change events first, and the view model emits line mapping changed
      // events, all before the cursor gets a chance to recover from markers.
      //
      // [onModelContentChanged] will be called soon and we'll ensure a valid
      // cursor state there.
      return;
    }
    // Ensure valid state
    setStates(events, 'viewModel', .notSet, cursorStates);
  }

  /// Forgets the closing characters whose pair a cursor has left.
  void _validateAutoClosedActions() {
    if (_autoClosedActions.isEmpty) return;
    final selections = _cursors.getSelections()
      ..sort(Range.compareRangesUsingStarts);
    final valid = <_AutoClosedAction>[];
    final invalid = <_AutoClosedAction>[];
    for (final action in _autoClosedActions) {
      (action.isValid(selections) ? valid : invalid).add(action);
    }
    // Disposal fires decoration events whose listeners may re-enter the cursor.
    _autoClosedActions = valid;
    for (final action in invalid) {
      action.dispose();
    }
  }

  // region The cursors

  CursorState get primaryCursorState => _cursors.primaryCursor;

  int get lastAddedCursorIndex => _cursors.lastAddedCursorIndex;

  List<CursorState> get cursorStates => _cursors.getAll();

  /// The selections in the text, that of the primary cursor first.
  List<Selection> get selections => _cursors.getSelections();

  Position get topMostViewPosition => _cursors.topMostViewPosition;

  Position get bottomMostViewPosition => _cursors.bottomMostViewPosition;

  /// Gives the cursors their [states], of which there has to be one. Returns
  /// whether something changed.
  bool setStates(
    ViewModelEventsCollector events,
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) {
    final reachedMaxCursorCount = states.length > _config.multiCursorLimit;
    if (reachedMaxCursorCount) {
      states = states.sublist(0, _config.multiCursorLimit);
    }

    final before = _snapshot();
    _cursors
      ..setStates(states)
      ..normalize();
    if (_isDisposed) {
      _forgetDecorations(); // Those of cursors that are new.
    }
    _columnSelectData = null;
    _validateAutoClosedActions();
    return _emitStateChangedIfNecessary(
      events,
      source,
      reason,
      before,
      reachedMaxCursorCount: reachedMaxCursorCount,
    );
  }

  void setSelections(
    ViewModelEventsCollector events,
    String source,
    List<Selection> selections,
    CursorChangeReason reason,
  ) => setStates(
    events,
    source,
    reason,
    PartialModelCursorState.fromSelections(selections),
  );

  /// Gives the cursors the [selections] that they had when the editor was
  /// closed.
  void restoreSelections(
    ViewModelEventsCollector events,
    List<Selection> selections,
  ) {
    const source = kRestoreStateSource;
    setSelections(events, source, selections, .notSet);
    revealAll(events, source, scrollType: .immediate);
  }

  /// Where the last selection of columns goes from and to. After every other
  /// change of the cursors it stands for the primary cursor.
  ColumnSelectData get cursorColumnSelectData {
    if (_columnSelectData case final data?) return data;
    final SingleCursorState(:selectionStart, :position) =
        _cursors.primaryCursor.viewState;
    final start = selectionStart.startPosition;
    return ColumnSelectData(
      isReal: false,
      fromViewLineNumber: start.lineNumber,
      fromViewVisualColumn: _config.visibleColumnFromColumn(_viewModel, start),
      toViewLineNumber: position.lineNumber,
      toViewVisualColumn: _config.visibleColumnFromColumn(_viewModel, position),
    );
  }

  set cursorColumnSelectData(ColumnSelectData data) => _columnSelectData = data;

  void revealAll(
    ViewModelEventsCollector events,
    String source, {
    bool isMinimal = false,
    VerticalRevealType verticalType = .simple,
    bool revealsHorizontally = true,
    ScrollType scrollType = .smooth,
  }) => events.emitViewEvent(
    _cursors.hasOne
        ? ViewRevealRangeRequestEvent(
            .fromPositions(_cursors.primaryCursor.viewState.position),
            source: source,
            isMinimal: isMinimal,
            verticalType: verticalType,
            revealsHorizontally: revealsHorizontally,
            scrollType: scrollType,
          )
        : ViewRevealSelectionsRequestEvent(
            _cursors.getViewSelections(),
            source: source,
            isMinimal: isMinimal,
            verticalType: verticalType,
            revealsHorizontally: revealsHorizontally,
            scrollType: scrollType,
          ),
  );

  void revealPrimary(
    ViewModelEventsCollector events,
    String source, {
    bool isMinimal = false,
    VerticalRevealType verticalType = .simple,
    bool revealsHorizontally = true,
    ScrollType scrollType = .smooth,
  }) => events.emitViewEvent(
    ViewRevealSelectionsRequestEvent(
      [_cursors.primaryCursor.viewState.selection],
      source: source,
      isMinimal: isMinimal,
      verticalType: verticalType,
      revealsHorizontally: revealsHorizontally,
      scrollType: scrollType,
    ),
  );

  // endregion

  /// Has to be called after each change of the text, also for one that this
  /// object has made.
  void onModelContentChanged(
    ViewModelEventsCollector events,
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    switch (event) {
      case ModelInjectedTextChangedEvent():
        // If injected texts change, the view positions of all cursors need to
        // be updated.
        if (_isHandling) {
          // The view positions will be updated when handling finishes
          return;
        }
        // setStates might remove markers, which could trigger a decoration
        // change. If there are injected text decorations for that line,
        // `onModelContentChanged` is emitted again and an endless recursion
        // happens. _isHandling prevents that.
        _isHandling = true;
        try {
          setStates(events, 'modelChange', .notSet, cursorStates);
        } finally {
          _isHandling = false;
        }

      case InternalModelContentChangeEvent(:final rawContentChangedEvent):
        _knownModelVersionId = rawContentChangedEvent.versionId;
        if (_isHandling) return;
        prevEditOperationType = .other;
        _followChange(events, rawContentChangedEvent);

      case ModelSelectionsRestoredEvent(:final selections, :final isUndoing):
        if (_isHandling || !hasFocus) return;
        prevEditOperationType = .other;
        _restore(events, selections, isUndoing ? .undo : .redo);
    }
  }

  /// Puts the cursors where they were before or after a step of the history.
  void _restore(
    ViewModelEventsCollector events,
    List<Selection> selections,
    CursorChangeReason reason,
  ) {
    const source = 'modelChange';
    if (setStates(
      events,
      source,
      reason,
      PartialModelCursorState.fromSelections(selections),
    )) {
      revealAll(events, source);
    }
  }

  void _followChange(
    ViewModelEventsCollector events,
    ModelRawContentChangedEvent event,
  ) {
    const source = 'modelChange';
    if (event.containsEvent<ModelRawFlush>()) {
      // a model.setValue() was called
      _cursors.dispose();
      _cursors = CursorCollection(_context);
      _validateAutoClosedActions();
      _emitStateChangedIfNecessary(events, 'model', .contentFlush, null);
    } else if (event.resultingSelection case final selections?
        when hasFocus && selections.isNotEmpty) {
      final CursorChangeReason reason = event.isUndoing
          ? .undo
          : event.isRedoing
          ? .redo
          : .recoverFromMarkers;
      _restore(events, selections, reason);
    } else if (_cursors.readSelectionFromMarkers() case final selections
        when selections.isNotEmpty) {
      setSelections(events, source, selections, .recoverFromMarkers);
    } // Else whoever heard of it first has replaced the text, which is told next.
  }

  // region Events

  /// The version of the text with the states of the cursors in it.
  ({int versionId, List<CursorState> states}) _snapshot() =>
      (versionId: _model.versionId, states: cursorStates);

  /// Sends the events if something is not as it was [before], and tells
  /// whether that is so. Without [before] everything is new.
  bool _emitStateChangedIfNecessary(
    ViewModelEventsCollector events,
    String source,
    CursorChangeReason reason,
    ({int versionId, List<CursorState> states})? before, {
    bool reachedMaxCursorCount = false,
  }) {
    final (:versionId, :states) = _snapshot();
    if (before != null &&
        before.versionId == versionId &&
        _areEqual(before.states, states)) {
      return false;
    }

    final selections = this.selections;
    // Let the view get the event first.
    events.emitViewEvent(
      ViewCursorStateChangedEvent(
        selections: _cursors.getViewSelections(),
        modelSelections: selections,
        reason: reason,
      ),
    );

    // Only after the view has been notified, let the rest of the world know...
    if (before == null || !_haveSameModelStates(before.states, states)) {
      events.emitOutgoingEvent(
        CursorStateChangedEvent(
          oldSelections: before == null
              ? null
              : [for (final state in before.states) state.modelState.selection],
          selections: selections,
          oldModelVersionId: before?.versionId ?? 0,
          modelVersionId: versionId,
          source: source,
          reason: reason,
          reachedMaxCursorCount: reachedMaxCursorCount,
        ),
      );
    }
    return true;
  }

  static bool _areEqual(List<CursorState> a, List<CursorState> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _haveSameModelStates(List<CursorState> a, List<CursorState> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].modelState != b[i].modelState) return false;
    }
    return true;
  }

  // endregion

  // region Edits

  /// Follows the closing characters of [pairs], and the pairs as a whole.
  void _pushAutoClosedAction(
    List<({Range closeCharacter, Range enclosing})> pairs,
  ) {
    if (pairs.isEmpty) return;
    _autoClosedActions.add(
      _AutoClosedAction(
        _model,
        characterIds: _model.deltaDecorations(const [], [
          for (final pair in pairs)
            ModelDeltaDecoration(
              range: pair.closeCharacter,
              options: _kAutoClosedCharacterOptions,
            ),
        ]),
        enclosingIds: _model.deltaDecorations(const [], [
          for (final pair in pairs)
            ModelDeltaDecoration(
              range: pair.enclosing,
              options: _kAutoClosedEnclosingOptions,
            ),
        ]),
      ),
    );
  }

  /// The closing characters that the editor has typed.
  List<Range> get autoClosedCharacters => [
    for (final action in _autoClosedActions) ...action.characters,
  ];

  /// Runs [edit] with cursors that do not follow the change by themselves.
  ///
  /// An error of it goes to the application, and the cursors stay valid. It ends
  /// without one when a listener disposes of the text.
  void _executeEdit(
    ViewModelEventsCollector events,
    String source,
    void Function() edit, {
    CursorChangeReason reason = .notSet,
  }) {
    if (_config.readOnly) {
      // we cannot edit when read only...
      return;
    }

    final before = _snapshot();
    _cursors.stopTrackingSelections();
    _isHandling = true;
    try {
      _cursors.ensureValidState();
      edit();
    } on ModelDisposedError {
      // Who heard of a part of the edit has closed the text. Nothing is left to
      // edit.
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
    }
    _isHandling = false;
    if (_isDisposed) {
      _forgetDecorations(); // Those that came after it.
      return;
    }

    _cursors.startTrackingSelections();
    _validateAutoClosedActions();
    if (_emitStateChangedIfNecessary(events, source, reason, before)) {
      revealAll(events, source);
    }
  }

  /// Runs the commands that [operationFor] makes for the selections.
  ///
  /// To make them can compute brackets or tokens, and who hears of these can change
  /// the cursors. The commands still belong to the selections that they were made for.
  void _executeOperation(
    EditOperationResult? Function(List<Selection> selections) operationFor,
    TextModelEditSource reason,
  ) {
    final selections = this.selections;
    final operation = operationFor(selections);
    if (operation == null) return;

    if (operation.shouldPushStackElementBefore) {
      _model.pushStackElement();
    }
    final result = command_executor.executeCommands(
      _model,
      selections,
      operation.commands,
      reason: reason,
    );
    if (_model.isDisposed) return;

    if (result != null) {
      // The commands were applied correctly
      _columnSelectData = null;
      _cursors
        ..setSelections(
          result.isEmpty ? _cursors.readSelectionFromMarkers() : result,
        )
        ..normalize();
      _pushAutoClosedAction([
        for (final command in operation.commands)
          if (command case TypeWithAutoClosingCommand(:final pair?)) pair,
      ]);
      prevEditOperationType = operation.type;
    }
    if (operation.shouldPushStackElementAfter) {
      _model.pushStackElement();
    }

    if (operation.followUp case final followUp? when result != null) {
      _executeOperation(followUp, reason);
    }
  }

  /// Makes [edits] and gives the cursors the selections that
  /// [cursorStateComputer] finds for them.
  void executeEdits(
    ViewModelEventsCollector events,
    String source,
    List<SingleEditOperation> edits,
    CursorStateComputer cursorStateComputer,
    TextModelEditSource reason,
  ) {
    final inserted = source == 'snippet' || source == 'suggest'
        ? _findAutoClosingPairs(edits)
        : null;
    if (inserted != null) {
      // One is enough to tell the model.
      edits = [edits.first.asTracked(), ...edits.skip(1)];
    }

    var pairs = const <({Range closeCharacter, Range enclosing})>[];
    final List<Selection>? selections;
    final wasHandling = _isHandling;
    try {
      selections = _model.pushEditOperations(this.selections, edits, (
        undoEdits,
      ) {
        if (inserted != null) {
          pairs = [
            for (final (i, (:open, :close)) in inserted.indexed)
              _getInsertedPair(undoEdits[i].range, open, close),
          ];
        }
        final selections = cursorStateComputer(undoEdits);
        if (selections != null) {
          // Don't recover the selection from markers because we know what it
          // should be.
          _isHandling = true;
        }
        return selections;
      }, reason: reason);
    } finally {
      _isHandling = wasHandling;
    }
    if (_isDisposed) return;

    if (selections != null) {
      setSelections(events, source, selections, .notSet);
    }
    _pushAutoClosedAction(pairs);
  }

  /// The offsets of the last pair in the text of each of [edits], or null if
  /// one of them has none in its only line.
  List<({int open, int close})>? _findAutoClosingPairs(
    List<SingleEditOperation> edits,
  ) {
    final result = <({int open, int close})>[];
    for (final SingleEditOperation(:text) in edits) {
      if (text == null || text.contains('\n')) return null;

      final close = text.lastIndexOf(_closingCharacter);
      if (close == -1) return null;

      final candidates =
          _config.autoClosingPairs.autoClosingPairsCloseSingleChar[text[close]];
      if (candidates case [final pair]) {
        final open = text.lastIndexOf(pair.open, math.max(0, close - 1));
        if (open == -1) return null;
        result.add((open: open, close: close));
      } else {
        return null;
      }
    }
    return result.isEmpty ? null : result;
  }

  static final _closingCharacter = RegExp('[)\\]}>\'"`]');

  static ({Range closeCharacter, Range enclosing}) _getInsertedPair(
    Range inserted,
    int open,
    int close,
  ) {
    final Range(startLineNumber: line, startColumn: start) = inserted;
    final end = start + close + 1;
    return (
      closeCharacter: Range(line, end - 1, line, end),
      enclosing: Range(line, start + open, line, end),
    );
  }

  /// An input method starts to compose a text.
  void startComposition() =>
      _compositionState = _CompositionState(_model, selections);

  /// The input method has finished its text.
  void endComposition(ViewModelEventsCollector events, String source) {
    final outcomes = _compositionState?.deduceOutcome(_model, selections);
    _compositionState = null;

    _executeEdit(events, source, () {
      if (source != kKeyboardSource) return;
      // composition finishes, let's check if we need to auto complete if
      // necessary.
      _executeOperation(
        (selections) => _typeOperations.compositionEnd(
          outcomes,
          selections,
          autoClosedCharacters,
        ),
        .cursor(.compositionEnd, detailedSource: source),
      );
    });
  }

  TypeOperations get _typeOperations => TypeOperations(_config, _model);

  /// Types [text], with all that the editor does for a key if [source] is the
  /// keyboard.
  void type(ViewModelEventsCollector events, String text, String source) {
    final reason = TextModelEditSource.cursor(.type, detailedSource: source);
    _executeEdit(events, source, () {
      if (source != kKeyboardSource) {
        _executeOperation(
          (selections) => _typeOperations.typeWithoutInterceptors(
            prevEditOperationType,
            selections,
            text,
          ),
          reason,
        );
        return;
      }

      // Here we must interpret each typed character individually
      var offset = 0;
      while (offset < text.length && !_model.isDisposed) {
        final end = offset + strings.nextCharLength(text, offset);
        _executeOperation(
          (selections) => _typeOperations.type(
            prevEditOperationType,
            selections,
            autoClosedCharacters,
            text.substring(offset, end),
            isDoingComposition: _compositionState != null,
          ),
          reason,
        );
        offset = end;
      }
    });
  }

  /// Replaces the text around each cursor with that of an input method; see
  /// [TypeOperations.compositionType].
  void compositionType(
    ViewModelEventsCollector events,
    String text,
    String source, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
  }) {
    if (text.isEmpty &&
        replacePrevCharCount == 0 &&
        replaceNextCharCount == 0) {
      // this edit is a no-op
      if (positionDelta != 0) {
        // but it still wants to move the cursor
        setSelections(events, source, [
          for (final Selection(:position) in selections)
            .fromPositions(position.delta(0, positionDelta)),
        ], .notSet);
      }
      return;
    }
    _executeEdit(
      events,
      source,
      () => _executeOperation(
        (selections) => _typeOperations.compositionType(
          prevEditOperationType,
          selections,
          text,
          replacePrevCharCount: replacePrevCharCount,
          replaceNextCharCount: replaceNextCharCount,
          positionDelta: positionDelta,
          replaced: replaced,
        ),
        .cursor(.compositionType, detailedSource: source),
      ),
    );
  }

  /// See [PasteOperation.getEdits].
  void paste(
    ViewModelEventsCollector events,
    String text,
    String source, {
    required bool pasteOnNewLine,
    required List<String>? multicursorText,
    required bool isBlock,
  }) => _executeEdit(
    events,
    source,
    () => _executeOperation(
      (selections) => _typeOperations.paste(
        selections,
        text,
        pasteOnNewLine: pasteOnNewLine,
        multicursorText: multicursorText,
        isBlock: isBlock,
      ),
      .cursor(.paste, detailedSource: source),
    ),
    reason: .paste,
  );

  void cut(ViewModelEventsCollector events, String source) => _executeEdit(
    events,
    source,
    () => _executeOperation(
      DeleteOperations(_config, _model).cut,
      .cursor(.cut, detailedSource: source),
    ),
  );

  /// Runs [command] with the primary cursor. The others go away.
  void executeCommand(
    ViewModelEventsCollector events,
    ICommand command,
    String source,
  ) => _executeEdit(events, source, () {
    _cursors.killSecondaryCursors();
    _runCommands([command], .cursor(.executeCommand, detailedSource: source));
  });

  /// Runs one command for each cursor; null does nothing.
  void executeCommands(
    ViewModelEventsCollector events,
    List<ICommand?> commands,
    String source,
  ) => _executeEdit(
    events,
    source,
    () => _runCommands(
      commands,
      .cursor(.executeCommands, detailedSource: source),
    ),
  );

  void _runCommands(List<ICommand?> commands, TextModelEditSource reason) =>
      _executeOperation(
        (_) => EditOperationResult(
          .other,
          commands,
          shouldPushStackElementBefore: false,
          shouldPushStackElementAfter: false,
        ),
        reason,
      );

  // endregion
}

final _kAutoClosedCharacterOptions = ModelDecorationOptions(
  description: 'auto-closed-character',
  inlineClassName: 'auto-closed-character',
  stickiness: .neverGrowsWhenTypingAtEdges,
);

final _kAutoClosedEnclosingOptions = ModelDecorationOptions(
  description: 'auto-closed-enclosing',
  stickiness: .neverGrowsWhenTypingAtEdges,
);

/// The pairs that the editor has closed in one step, one for each cursor. The
/// ids are those of decorations.
class const _AutoClosedAction(
  final ITextModel _model, {
  required final List<String> _characterIds,
  required final List<String> _enclosingIds,
}) implements IDisposable {
  @override
  void dispose() => _model.changeDecorations((accessor) {
    accessor
      ..deltaDecorations(_characterIds, const [])
      ..deltaDecorations(_enclosingIds, const []);
  });

  List<Range> _rangesOf(List<String> ids) => [
    for (final id in ids) ?_model.getDecorationRange(id),
  ];

  /// The closing characters.
  List<Range> get characters => _rangesOf(_characterIds);

  /// Whether each of [selections], which are sorted, is inside of a pair.
  bool isValid(List<Range> selections) {
    final enclosing = _rangesOf(_enclosingIds)
      ..sort(Range.compareRangesUsingStarts);
    // Stop tracking if a range becomes multiline...
    return enclosing.every(
          (range) => range.startLineNumber == range.endLineNumber,
        ) &&
        selections.length <= enclosing.length &&
        selections.indexed.every(
          (selection) =>
              enclosing[selection.$1].strictContainsRange(selection.$2),
        );
  }
}

/// The lines of the cursors when an input method started to compose, or null if
/// a selection went over several lines.
///
/// Null also for cursors that are behind the text: in the middle of an edit it has
/// changed already, and they have not.
class _CompositionState(ITextModel model, List<Selection> selections) {
  final List<_CompositionLine>? _original = _capture(model, selections);

  static List<_CompositionLine>? _capture(
    ITextModel model,
    List<Selection> selections,
  ) =>
      selections.any(
        (selection) =>
            selection.startLineNumber != selection.endLineNumber ||
            selection.endLineNumber > model.lineCount ||
            selection.endColumn >
                model.getLineMaxColumn(selection.endLineNumber),
      )
      ? null
      : [
          for (final selection in selections)
            (
              text: model.getLineContent(selection.startLineNumber),
              lineNumber: selection.startLineNumber,
              start: selection.startColumn - 1,
              end: selection.endColumn - 1,
            ),
        ];

  /// What has changed at each cursor since then. Null if that cannot be told.
  List<CompositionOutcome>? deduceOutcome(
    ITextModel model,
    List<Selection> selections,
  ) {
    final original = _original;
    final current = _capture(model, selections);
    if (original == null ||
        current == null ||
        original.length != current.length) {
      return null;
    }
    return [
      for (final (i, line) in current.indexed) _compare(original[i], line),
    ];
  }

  static CompositionOutcome _compare(
    _CompositionLine original,
    _CompositionLine current,
  ) {
    final prefix = [
      original.start,
      current.start,
      strings.commonPrefixLength(original.text, current.text),
    ].min;
    final suffix = [
      original.text.length - original.end,
      current.text.length - current.end,
      strings.commonSuffixLength(original.text, current.text),
    ].min;
    final deletedText = original.text.substring(
      prefix,
      original.text.length - suffix,
    );
    final insertedEnd = current.text.length - suffix;
    return CompositionOutcome(
      deletedText: deletedText,
      deletedSelectionStart: original.start - prefix,
      deletedSelectionEnd: original.end - prefix,
      insertedText: current.text.substring(prefix, insertedEnd),
      insertedTextRange: Range(
        current.lineNumber,
        prefix + 1,
        current.lineNumber,
        insertedEnd + 1,
      ),
    );
  }
}

/// A line with the offsets of a selection in it.
typedef _CompositionLine = ({String text, int lineNumber, int start, int end});
