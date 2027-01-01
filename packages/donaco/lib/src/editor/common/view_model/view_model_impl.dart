import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../../../base/common/async.dart';
import '../../../base/common/color.dart';
import '../../../base/common/event.dart';
import '../../../base/common/js_number.dart';
import '../../../base/common/lifecycle.dart';
import '../../../base/common/platform.dart';
import '../../../base/common/scrollable.dart';
import '../../../base/common/strings.dart' as strings;
import '../../../platform/theme/common/theme_service.dart';
import '../config/editor_configuration.dart';
import '../config/editor_options.dart';
import '../config/font_info.dart';
import '../coordinates_converter.dart';
import '../core/edit_operation.dart';
import '../core/position.dart';
import '../core/range.dart';
import '../core/selection.dart';
import '../cursor/cursor.dart';
import '../cursor/cursor_type_edit_operations.dart' show ReplacedText;
import '../cursor_common.dart';
import '../cursor_events.dart';
import '../editor_common.dart';
import '../encoded_token_attributes.dart';
import '../languages.dart';
import '../languages/language_configuration_registry.dart';
import '../languages/modes_registry.dart';
import '../languages/text_to_html_tokenizer.dart';
import '../model.dart';
import '../model_line_projection_data.dart';
import '../text_model_edit_source.dart';
import '../text_model_events.dart';
import '../text_model_guides.dart';
import '../view_event_handler.dart';
import '../view_events.dart';
import '../view_layout/line_heights.dart';
import '../view_layout/lines_layout.dart';
import '../view_layout/view_layout.dart';
import '../view_model.dart';
import '../view_model_event_dispatcher.dart';
import 'glyph_lanes_model.dart';
import 'inline_decorations.dart';
import 'screen_reader_simple_model.dart';
import 'view_model_decoration.dart';
import 'view_model_decorations.dart';
import 'view_model_lines.dart';

/// Runs a change of an editor and returns its result. All that follows from it
/// can then be handled at once.
typedef BatchChanges = T Function<T>(T Function() change);

/// How far the view was scrolled, by the line of the text at its top. It stays
/// right when the lines above it change their number or their height.
typedef ViewState = ({
  int scrollLeft,
  Position firstPosition,
  int firstPositionDeltaTop,
});

/// The text of a model as one editor shows it: its lines wrapped and folded,
/// with their decorations, where they are, and the cursors in them.
///
/// Lines and columns are those of the view where nothing else is said.
class ViewModel({
  required final int _editorId,
  required final IEditorConfiguration _configuration,
  @override required final ITextModel model,

  /// Asks a view where it breaks a line, for the option `wrappingStrategy`
  /// `advanced`.
  required ILineBreaksComputerFactory advancedLineBreaksComputerFactory,

  /// Counts the columns of the characters.
  required ILineBreaksComputerFactory simpleLineBreaksComputerFactory,

  /// Calls a function before the next picture is drawn, unless the result is
  /// disposed before.
  required final IDisposable Function(void Function() callback)
  _scheduleAtNextAnimationFrame,
  required final ILanguageConfigurationService _languageConfigurationService,
  required final IThemeService _themeService,

  /// What `ITextModel.onBeforeAttached` has returned for this editor.
  required final IAttachedView _attachedView,

  /// Whether [model] only stands for a text that is not open. Nobody can change it,
  /// without the message that comes with the option `readOnly`, and the options do
  /// not count its lines.
  final bool _isPlaceholder = false,
  final BatchChanges _batchChanges = _runChange,
}) extends Disposable implements IViewModel, ICursorViewModel, ISimpleModel {
  static T _runChange<T>(T Function() change) => change();

  final IViewModelLines _lines = model.isTooLargeForTokenization
      ? ViewModelLinesFromModelAsIs(model)
      : ViewModelLinesFromProjectedModel(
          editorId: _editorId,
          model: model,
          advancedLineBreaksComputerFactory: advancedLineBreaksComputerFactory,
          simpleLineBreaksComputerFactory: simpleLineBreaksComputerFactory,
          tabSize: model.options.tabSize,
          wrapping: _wrappingSettings(_configuration.options),
        );

  final _dispatcher = ViewModelEventDispatcher();
  Event<OutgoingViewModelEvent> get onEvent => _dispatcher.onEvent;

  /// Tells of each change of the text as soon as the lines of the view have followed
  /// it, before anybody else hears of it. It is for what has a place in the text and
  /// has to follow it too. A listener may not change the text: other views have not
  /// followed it yet.
  Event<ModelContentChangedEvent> get onDidFollowText => _onDidFollowText.event;
  late final _onDidFollowText = registerDisposable(
    Emitter<ModelContentChangedEvent>(),
  );

  @override
  ICoordinatesConverter get coordinatesConverter => _lines.coordinatesConverter;

  /// The options of the editor, as they are now.
  ComputedEditorOptions get options => _configuration.options;

  @override
  CursorConfiguration get cursorConfig => _cursorConfig;
  late CursorConfiguration _cursorConfig = _createCursorConfiguration();

  @visibleForTesting
  CursorsController get cursors => _cursors;
  late final _cursors = CursorsController(
    model,
    this,
    coordinatesConverter,
    _cursorConfig,
  );

  @override
  late final viewLayout = ViewLayout(
    _configuration,
    lineCount,
    _getCustomLineHeights(),
    scheduleAtNextAnimationFrame: _scheduleAtNextAnimationFrame,
  );

  late final _decorations = ViewModelDecorations(
    editorId: _editorId,
    model: model,
    configuration: _configuration,
    lines: _lines,
    coordinatesConverter: coordinatesConverter,
  );

  /// The lanes of the glyph margin that the lines need. The view fills it.
  final IGlyphMarginLanesModel glyphLanes = GlyphMarginLanesModel(0);

  final _viewportStart = _ViewportStart(model);

  /// Tells the configuration the number of lines, which may change the layout,
  /// after the change that is going on.
  late final _lineCountUpdate = RunOnceScheduler(
    _updateConfigurationLineCount,
    .zero,
  );
  bool _hasFocus = false;

  this {
    registerDisposable(_lineCountUpdate);
    registerDisposable(_cursors);
    registerDisposable(viewLayout);
    registerDisposable(viewLayout.onDidScroll.listen(_onDidScroll));
    registerDisposable(
      viewLayout.onDidContentSizeChange.listen(_dispatcher.emitOutgoingEvent),
    );
    _listenToModel();
    registerDisposable(
      _configuration.onDidChangeFast.listen(
        (event) => _dispatcher.collectViewEvents(
          (events) => _onConfigurationChanged(events, event),
        ),
      ),
    );
    registerDisposable(
      tokenizationRegistry.onDidChange.listen((event) {
        if (event.changedColorMap) {
          _dispatcher.emitSingleViewEvent(const ViewTokensColorsChangedEvent());
        }
      }),
    );
    registerDisposable(
      _themeService.onDidColorThemeChange.listen(
        (theme) =>
            _dispatcher.emitSingleViewEvent(ViewThemeChangedEvent(theme)),
      ),
    );
    _updateConfigurationLineCount();
    model.registerViewModel(this);
  }

  @override
  void dispose() {
    _isDisposed = true;
    // First remove listeners, as disposing the lines might end up sending
    // model decoration changed events ... and we no longer care about them ...
    super.dispose();
    _lines.dispose();
    _viewportStart.dispose();
    _dispatcher.dispose();
    model.unregisterViewModel(this);
  }

  ComputedEditorOptions get _options => _configuration.options;

  @override
  T getEditorOption<T>(EditorOption<T> option) => _options.get(option);

  static WrappingSettings _wrappingSettings(ComputedEditorOptions options) =>
      WrappingSettings(
        fontInfo: options.get(.fontInfo),
        wrappingStrategy: options.get(.wrappingStrategy),
        wrappingColumn: options.get(.layoutInfo).wrappingColumn,
        wrappingIndent: options.get(.wrappingIndent),
        wordBreak: options.get(.wordBreak),
        wrapOnEscapedLineFeeds: options.get(.wrapOnEscapedLineFeeds),
        useTwoCellFullwidthCharacters:
            options.get(.fullwidthCharacterWidth) == .twoCells,
      );

  CursorConfiguration _createCursorConfiguration() => CursorConfiguration(
    model.languageId,
    model.options,
    _options,
    _languageConfigurationService,
  );

  void _updateCursorConfiguration() => _cursors.updateConfiguration(
    _cursorConfig = _createCursorConfiguration(),
  );

  ILineBreaksComputer createLineBreaksComputer([
    ILineBreaksComputerContext? context,
  ]) => _lines.createLineBreaksComputer(context);

  // region Events

  void addViewEventHandler(ViewEventHandler eventHandler) =>
      _dispatcher.addViewEventHandler(eventHandler);

  void removeViewEventHandler(ViewEventHandler eventHandler) =>
      _dispatcher.removeViewEventHandler(eventHandler);

  T _change<T>(T Function(ViewModelEventsCollector events) change) =>
      _batchChanges(() => _dispatcher.collectViewEvents(change));

  /// Runs [change], and sends what follows from all of it at its end.
  void batchEvents(void Function() change) => _change((_) => change());

  // endregion

  // region Focus and input

  /// Whether nothing shows it any more. What is told later must not wake it up.
  @override
  bool get isDisposed => _isDisposed;
  bool _isDisposed = false;

  /// Whether what the user types comes to the text.
  bool get hasFocus => _hasFocus;
  set hasFocus(bool value) {
    _hasFocus = value;
    _cursors.hasFocus = value;
    _dispatcher
      ..emitSingleViewEvent(ViewFocusChangedEvent(isFocused: value))
      ..emitOutgoingEvent(
        FocusChangedEvent(oldHasFocus: !value, hasFocus: value),
      );
  }

  /// Whether the text or a widget of the editor has the focus.
  bool get hasWidgetFocus => _hasWidgetFocus;
  bool _hasWidgetFocus = false;
  set hasWidgetFocus(bool value) {
    _hasWidgetFocus = value;
    _dispatcher.emitOutgoingEvent(
      WidgetFocusChangedEvent(oldHasFocus: !value, hasFocus: value),
    );
  }

  void onCompositionStart() =>
      _dispatcher.emitSingleViewEvent(const ViewCompositionStartEvent());

  void onCompositionEnd() =>
      _dispatcher.emitSingleViewEvent(const ViewCompositionEndEvent());

  // endregion

  // region Changes

  void _updateConfigurationLineCount() {
    if (!_isPlaceholder) {
      _configuration.viewLineCount = lineCount;
    }
  }

  void _onDidScroll(ScrollEvent event) {
    if (event.scrollTopChanged) {
      _tellVisibleLines(stabilized: false);
      _viewportStart.invalidate();
    }
    _dispatcher
      ..emitSingleViewEvent(ViewScrollChangedEvent(event))
      ..emitOutgoingEvent(
        ScrollChangedEvent(oldState: event.oldState, state: event.state),
      );
  }

  /// Has to be called after the lines were made anew, hidden or shown.
  void _onLinesRemade(ViewModelEventsCollector events) {
    events
      ..emitViewEvent(const ViewFlushedEvent())
      ..emitViewEvent(const ViewLineMappingChangedEvent())
      ..emitViewEvent(const ViewDecorationsChangedEvent.all());
    _cursors.onLineMappingChanged(events);
    _decorations.reset();
    viewLayout.onFlushed(lineCount, _getCustomLineHeights());
  }

  void _onConfigurationChanged(
    ViewModelEventsCollector events,
    ConfigurationChangedEvent event,
  ) {
    final viewportStart = _captureViewportStart();
    if (_lines.setWrappingSettings(_wrappingSettings(_options))) {
      _onLinesRemade(events);
      _lineCountUpdate.schedule();
    } else if (event.hasChanged(.allowVariableLineHeights) ||
        event.hasChanged(.fontInfo)) {
      // They are multiples of the usual height.
      viewLayout.onFlushed(lineCount, _getCustomLineHeights());
    }
    if (event.hasChanged(.readOnly) ||
        event.hasChanged(.renderValidationDecorations) ||
        event.hasChanged(.allowVariableFonts)) {
      _decorations.reset();
      events.emitViewEvent(const ViewDecorationsChangedEvent.all());
    }

    events.emitViewEvent(ViewConfigurationChangedEvent(event));
    viewLayout.onConfigurationChanged(event);
    _recoverViewportStart(viewportStart);

    if (CursorConfiguration.shouldRecreate(event)) {
      _updateCursorConfiguration();
    }
  }

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {
    _dispatcher.hold();
    _dispatcher.collectViewEvents((events) {
      switch (event) {
        case InternalModelContentChangeEvent(
          :final rawContentChangedEvent,
          :final contentChangedEvent,
        ):
          _followChanges(
            events,
            rawContentChangedEvent.changes,
            rawContentChangedEvent.versionId,
          );
          _onDidFollowText.fire(contentChangedEvent);
        case ModelInjectedTextChangedEvent(:final changes):
          _followChanges(events, changes, null);
        case ModelSelectionsRestoredEvent():
          break; // No line has changed.
      }
    });
  }

  @override
  void emitFollowedChanges() {
    _dispatcher.release();
    if (_isDisposed) {
      return; // By who heard of the new size of the text.
    }

    // Update the configuration and reset the centered view line
    final oldViewportStart = _viewportStart.line;
    _viewportStart.invalidate();
    if (!_isPlaceholder) {
      _configuration.modelLineCount = model.lineCount;
    }
    _updateConfigurationLineCount();
    if (_isDisposed) {
      return; // By who heard of the wider line numbers.
    }

    // Another editor has changed the text: this one goes on to show the same.
    if (oldViewportStart != null &&
        !_hasFocus &&
        model.attachedEditorCount >= 2) {
      // A listener of the configuration can have drawn the view again.
      final (lineNumber: _, :lineDelta) =
          _viewportStart.line ?? oldViewportStart;
      if (_viewportStart.position case final position?) {
        _recoverViewportStart((position: position, lineDelta: lineDelta));
      }
    }
    _tellVisibleLines(stabilized: false);
  }

  void _followChanges(
    ViewModelEventsCollector events,
    List<ModelRawChange> changes,
    int? versionId,
  ) {
    // Do a first pass to compute line mappings, and a second pass to actually
    // interpret them
    final computer = _lines.createLineBreaksComputer();
    for (final change in changes) {
      switch (change) {
        case ModelRawLinesInserted(:final fromLineNumberPostEdit, :final count):
          for (var i = 0; i < count; i++) {
            computer.addRequest(fromLineNumberPostEdit + i, null);
          }
        case ModelRawLineChanged(:final lineNumberPostEdit):
          computer.addRequest(lineNumberPostEdit, null);
        case ModelRawFlush() || ModelRawLinesDeleted() || ModelRawEolChanged():
          break;
      }
    }
    final lineBreaks = computer.finalize();
    var next = 0;

    var hasOtherLines = false;
    var hasOtherWrapping = false;

    // The lines of the text whose heights have to be asked for again. That
    // waits until all lines are known, as the places in the view need them.
    final changedLines = <({int from, int to})>[];

    void onDeleted(ViewLinesDeletedEvent? event, int lineNumber) {
      if (event != null) {
        events.emitViewEvent(event);
        viewLayout.onLinesDeleted(event.fromLineNumber, event.toLineNumber);
        changedLines.add((from: lineNumber, to: lineNumber));
      }
    }

    void onInserted(ViewLinesInsertedEvent? event, int from, int to) {
      if (event != null) {
        events.emitViewEvent(event);
        viewLayout.onLinesInserted(event.fromLineNumber, event.toLineNumber);
        changedLines.add((from: from, to: to));
      }
    }

    for (final change in changes) {
      switch (change) {
        case ModelRawFlush():
          _lines.onModelFlushed();
          events.emitViewEvent(const ViewFlushedEvent());
          _decorations.reset();
          // No other change comes with this one.
          viewLayout.onFlushed(lineCount, _getCustomLineHeights());
        case ModelRawLinesDeleted(
          :final fromLineNumber,
          :final toLineNumber,
          :final lastUntouchedLinePostEdit,
        ):
          onDeleted(
            _lines.onModelLinesDeleted(versionId, fromLineNumber, toLineNumber),
            lastUntouchedLinePostEdit,
          );
          hasOtherLines = true;
        case ModelRawLinesInserted(
          :final fromLineNumber,
          :final toLineNumber,
          :final fromLineNumberPostEdit,
          :final toLineNumberPostEdit,
          :final count,
        ):
          onInserted(
            _lines.onModelLinesInserted(
              versionId,
              fromLineNumber,
              toLineNumber,
              lineBreaks.sublist(next, next += count),
            ),
            fromLineNumberPostEdit,
            toLineNumberPostEdit,
          );
          hasOtherLines = true;
        case ModelRawLineChanged(:final lineNumber, :final lineNumberPostEdit):
          final ViewLineChange(
            :lineMappingChanged,
            :changed,
            :inserted,
            :deleted,
          ) = _lines.onModelLineChanged(
            versionId,
            lineNumber,
            lineBreaks[next++],
          );
          hasOtherWrapping |= lineMappingChanged;
          if (changed != null) {
            events.emitViewEvent(changed);
          }
          onInserted(inserted, lineNumberPostEdit, lineNumberPostEdit);
          onDeleted(deleted, lineNumberPostEdit);
        case ModelRawEolChanged():
          // Nothing to do. The new version will be accepted below
          break;
      }
    }
    if (versionId != null && _lines.acceptVersionId(versionId)) {
      // The view knows of no line any more. Upstream does not tell it of this
      // one, so that it still counts none.
      onInserted(
        ViewLinesInsertedEvent(fromLineNumber: 1, toLineNumber: lineCount),
        1,
        1,
      );
    }
    if (changedLines.isNotEmpty) {
      _updateCustomLineHeights(changedLines);
    }
    viewLayout.onHeightMaybeChanged();

    if (hasOtherWrapping && !hasOtherLines) {
      events
        ..emitViewEvent(const ViewLineMappingChangedEvent())
        ..emitViewEvent(const ViewDecorationsChangedEvent.all());
      _cursors.onLineMappingChanged(events);
      _decorations.reset();
    }
  }

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _dispatcher.collectViewEvents((events) {
        if (event case InternalModelContentChangeEvent(
          :final contentChangedEvent,
        )) {
          events.emitOutgoingEvent(
            OutgoingModelContentChangedEvent(contentChangedEvent),
          );
        }
        _cursors.onModelContentChanged(events, event);
      });

  void _listenToModel() {
    bool isOurs(int ownerId) => ownerId == _editorId || ownerId == 0;

    registerDisposable(
      model.onDidChangeLineHeight.listen((event) {
        final changes = [
          for (final change in event.changes)
            if (isOurs(change.ownerId)) change,
        ];
        if (changes.isNotEmpty && _options.get(.allowVariableLineHeights)) {
          _changeCustomLineHeights(changes);
          _dispatcher.emitOutgoingEvent(
            OutgoingModelLineHeightChangedEvent(
              ModelLineHeightChangedEvent(changes),
            ),
          );
        }
      }),
    );
    registerDisposable(
      model.onDidChangeFont.listen((event) {
        final changes = [
          for (final change in event.changes)
            if (isOurs(change.ownerId)) change,
        ];
        if (changes.isNotEmpty && _options.get(.allowVariableFonts)) {
          _dispatcher.emitOutgoingEvent(
            OutgoingModelFontChangedEvent(ModelFontChangedEvent(changes)),
          );
        }
      }),
    );
    registerDisposable(
      model.onDidChangeTokens.listen((event) {
        int viewLineOf(int lineNumber, int column) => coordinatesConverter
            .convertModelPositionToViewPosition(Position(lineNumber, column))
            .lineNumber;
        _dispatcher
          ..emitSingleViewEvent(
            ViewTokensChangedEvent([
              for (final (:fromLineNumber, :toLineNumber) in event.ranges)
                (
                  fromLineNumber: viewLineOf(fromLineNumber, 1),
                  toLineNumber: viewLineOf(
                    toLineNumber,
                    model.getLineMaxColumn(toLineNumber),
                  ),
                ),
            ]),
          )
          ..emitOutgoingEvent(OutgoingModelTokensChangedEvent(event));
      }),
    );
    registerDisposable(
      model.onDidChangeLanguageConfiguration.listen((event) {
        _dispatcher.emitSingleViewEvent(const ViewLanguageConfigurationEvent());
        _updateCursorConfiguration();
        _dispatcher.emitOutgoingEvent(
          OutgoingModelLanguageConfigurationChangedEvent(event),
        );
      }),
    );
    registerDisposable(
      model.onDidChangeLanguage.listen((event) {
        _updateCursorConfiguration();
        _dispatcher.emitOutgoingEvent(OutgoingModelLanguageChangedEvent(event));
      }),
    );
    registerDisposable(
      model.onDidChangeOptions.listen((event) {
        // A tab size change causes a line mapping changed event => all view
        // parts will repaint OK, no further event needed here
        if (_lines.setTabSize(model.options.tabSize)) {
          _dispatcher.collectViewEvents(_onLinesRemade);
          _lineCountUpdate.schedule();
        } else if (event.tabSize) {
          // The lines of a very large text are never made, but they look
          // different.
          _dispatcher.emitSingleViewEvent(
            ViewLinesChangedEvent(fromLineNumber: 1, count: lineCount),
          );
        }
        _updateCursorConfiguration();
        _dispatcher.emitOutgoingEvent(OutgoingModelOptionsChangedEvent(event));
      }),
    );
    registerDisposable(
      model.onDidChangeDecorations.listen((event) {
        _decorations.reset();
        _dispatcher
          ..emitSingleViewEvent(ViewDecorationsChangedEvent.ofModel(event))
          ..emitOutgoingEvent(OutgoingModelDecorationsChangedEvent(event));
      }),
    );
  }

  // endregion

  // region Heights of lines

  /// Changes the space between the lines.
  void changeWhitespace(
    void Function(IWhitespaceChangeAccessor accessor) callback,
  ) {
    if (viewLayout.changeWhitespace(callback)) {
      _dispatcher
        ..emitSingleViewEvent(const ViewZonesChangedEvent())
        ..emitOutgoingEvent(const OutgoingViewZonesChangedEvent());
    }
  }

  int get _defaultLineHeight => _options.get(.fontInfo).lineHeight;

  List<CustomLineHeightData> _toCustomLineHeights(
    List<ModelDecoration> decorations,
  ) => [
    for (final decoration in decorations)
      .ofDecoration(
        decoration,
        coordinatesConverter,
        defaultLineHeight: _defaultLineHeight,
      ),
  ];

  List<CustomLineHeightData> _getCustomLineHeights() =>
      !_options.get(.allowVariableLineHeights)
      ? const []
      : _toCustomLineHeights(
          model.getCustomLineHeightsDecorations(ownerId: _editorId),
        );

  void _updateCustomLineHeights(List<({int from, int to})> changedLines) {
    if (!_options.get(.allowVariableLineHeights)) {
      return;
    }
    viewLayout.changeLineHeights((accessor) {
      for (final (:from, :to) in changedLines) {
        final decorations = model.getCustomLineHeightsDecorationsInRange(
          Range(from, 1, to, model.getLineMaxColumn(to)),
          ownerId: _editorId,
        );
        for (final CustomLineHeightData(
              :decorationId,
              :startLineNumber,
              :endLineNumber,
              :lineHeight,
            )
            in _toCustomLineHeights(decorations)) {
          accessor.insertOrChangeCustomLineHeight(
            decorationId,
            startLineNumber: startLineNumber,
            endLineNumber: endLineNumber,
            lineHeight: lineHeight,
          );
        }
      }
    });
  }

  void _changeCustomLineHeights(List<ModelLineHeightChanged> changes) =>
      viewLayout.changeLineHeights((accessor) {
        for (final ModelLineHeightChanged(
              :decorationId,
              :lineNumber,
              :lineHeightMultiplier,
            )
            in changes) {
          if (lineHeightMultiplier == null) {
            accessor.removeCustomLineHeight(decorationId);
            continue;
          }
          final Range(:startLineNumber, :endLineNumber) = coordinatesConverter
              .convertModelRangeToViewRange(
                Range(
                  lineNumber,
                  1,
                  lineNumber,
                  model.getLineMaxColumn(lineNumber),
                ),
              );
          accessor.insertOrChangeCustomLineHeight(
            decorationId,
            startLineNumber: startLineNumber,
            endLineNumber: endLineNumber,
            lineHeight: lineHeightMultiplier * _defaultLineHeight,
          );
        }
      });

  // endregion

  // region What is visible

  /// The regions of each source that hides lines, such as folding.
  final Map<Object?, List<Range>> _hiddenAreas = {};

  @override
  List<Range> get hiddenAreas => _lines.getHiddenAreas();

  /// Hides the lines of the text in [ranges], and shows those that [source] has
  /// hidden before.
  void setHiddenAreas(List<Range> ranges, {Object? source}) {
    _hiddenAreas[source] = ranges;
    final merged = [for (final ranges in _hiddenAreas.values) ...ranges];
    final viewportStart = _captureViewportStart();
    final hasChanged = _dispatcher.collectViewEvents((events) {
      // An edit can leave lines hidden or visible that should not be, so that
      // this is asked also for the regions that were set last.
      if (!_lines.setHiddenAreas(merged)) {
        return false;
      }
      _onLinesRemade(events);
      viewLayout.onHeightMaybeChanged();

      final line = viewportStart?.position.lineNumber;
      if (line != null &&
          !merged.any(
            (range) =>
                range.startLineNumber <= line && line <= range.endLineNumber,
          )) {
        _recoverViewportStart(viewportStart);
      }
      return true;
    });
    if (hasChanged) {
      _lineCountUpdate.schedule();
      _dispatcher.emitOutgoingEvent(const HiddenAreasChangedEvent());
    }
  }

  /// Gives a hint that the view shows the lines from [startLineNumber] on now.
  void setViewport(int startLineNumber) =>
      _viewportStart.update(this, startLineNumber);

  /// What of the text is at the top of the view, to go on to show it after a
  /// change. Null at the top of the text, or if it is not known.
  _ViewportPosition? _captureViewportStart() {
    final line = _viewportStart.line;
    if (line == null || viewLayout.currentScrollTop <= 0) {
      return null;
    }
    final (:lineNumber, :lineDelta) = line;
    return (
      position: coordinatesConverter.convertViewPositionToModelPosition(
        Position(lineNumber, getLineMinColumn(lineNumber)),
      ),
      lineDelta: lineDelta,
    );
  }

  void _recoverViewportStart(_ViewportPosition? start) {
    if (start case (:final position, :final lineDelta)) {
      final lineNumber = coordinatesConverter
          .convertModelPositionToViewPosition(position)
          .lineNumber;
      viewLayout.setScrollPosition(
        .immediate,
        scrollTop:
            (viewLayout.getVerticalOffsetForLineNumber(lineNumber) + lineDelta)
                .toDouble(),
      );
    }
  }

  /// Has to be called when the view stays where it is for a while.
  void visibleLinesStabilized() => _tellVisibleLines(stabilized: true);

  void _tellVisibleLines({required bool stabilized}) {
    _attachedView.setVisibleLines([
      for (final Range(:startLineNumber, :endLineNumber) in partlyVisibleRanges)
        (startLineNumber: startLineNumber, endLineNumber: endLineNumber),
    ], stabilized: stabilized);
  }

  Range _getLinesRange(int from, int to) =>
      Range(from, getLineMinColumn(from), to, getLineMaxColumn(to));

  /// The parts of the text in [viewRange], without the lines that are hidden.
  List<Range> _toVisibleRanges(Range viewRange) {
    final range = coordinatesConverter.convertViewRangeToModelRange(viewRange);
    return [
      for (final (:from, :to) in _lines.getVisibleLines(
        range.startLineNumber,
        range.endLineNumber,
      ))
        Range(
          from,
          from == range.startLineNumber ? range.startColumn : 1,
          to,
          to == range.endLineNumber
              ? range.endColumn
              : model.getLineMaxColumn(to),
        ),
    ];
  }

  @override
  Range get completelyVisibleViewRange =>
      _toCompletelyVisible(viewLayout.getLinesViewportData());

  /// The lines that could be seen as a whole at another place.
  @override
  Range getCompletelyVisibleViewRangeAtScrollTop(num scrollTop) =>
      _toCompletelyVisible(
        viewLayout.getLinesViewportDataAtScrollTop(scrollTop),
      );

  Range _toCompletelyVisible(PartialViewLinesViewportData data) =>
      _getLinesRange(
        data.completelyVisibleStartLineNumber,
        data.completelyVisibleEndLineNumber,
      );

  /// The parts of the text that can be seen as a whole.
  List<Range> get visibleRanges => _toVisibleRanges(completelyVisibleViewRange);

  /// The parts of the text of which something can be seen.
  List<Range> get partlyVisibleRanges {
    final PartialViewLinesViewportData(:startLineNumber, :endLineNumber) =
        viewLayout.getLinesViewportData();
    return _toVisibleRanges(_getLinesRange(startLineNumber, endLineNumber));
  }

  /// [visibleRanges] with about as many lines above and below.
  List<Range> get visibleRangesPlusViewportAboveBelow {
    final linesAround = math.max(
      20,
      (_options.get(.layoutInfo).height / math.max(1, _defaultLineHeight))
          .round(),
    );
    final PartialViewLinesViewportData(
      :completelyVisibleStartLineNumber,
      :completelyVisibleEndLineNumber,
    ) = viewLayout
        .getLinesViewportData();
    return _toVisibleRanges(
      _getLinesRange(
        math.max(1, completelyVisibleStartLineNumber - linesAround),
        math.min(lineCount, completelyVisibleEndLineNumber + linesAround),
      ),
    );
  }

  ViewState saveState() {
    final (:scrollTop, :scrollLeft, scrollTopWithoutViewZones: _) = viewLayout
        .saveState();
    final lineNumber = viewLayout.getLineNumberAtVerticalOffset(scrollTop);
    return (
      scrollLeft: scrollLeft,
      firstPosition: coordinatesConverter.convertViewPositionToModelPosition(
        Position(lineNumber, getLineMinColumn(lineNumber)),
      ),
      firstPositionDeltaTop:
          viewLayout.getVerticalOffsetForLineNumber(lineNumber) - scrollTop,
    );
  }

  /// Where to scroll to, to show again what [state] was saved from.
  ({int scrollLeft, int scrollTop}) reduceRestoreState(ViewState state) {
    final Position(:lineNumber) = coordinatesConverter
        .convertModelPositionToViewPosition(
          model.validatePosition(state.firstPosition),
        );
    return (
      scrollLeft: state.scrollLeft,
      scrollTop:
          viewLayout.getVerticalOffsetForLineNumber(lineNumber) -
          state.firstPositionDeltaTop,
    );
  }

  /// The part of [viewRange] in which a cursor has the lines around it that the
  /// user wants to see, and none is below the sticky lines.
  @override
  Range getViewRangeWithCursorPadding(Range viewRange) {
    final Range(:startLineNumber, :endLineNumber) = viewRange;
    final stickyScroll = _options.get(.stickyScroll);
    final int padding = math.min(
      math.max(
        _options.get(.cursorSurroundingLines),
        stickyScroll.enabled ? stickyScroll.maxLineCount : 0,
      ),
      (endLineNumber - startLineNumber + 1) ~/ 2,
    );
    return padding == 0
        ? viewRange
        : _getLinesRange(
            startLineNumber + padding,
            endLineNumber - padding + 1,
          );
  }

  // endregion

  // region Lines

  @override
  int get lineCount => _lines.viewLineCount;

  ActiveIndentGuideInfo getActiveIndentGuide(
    int lineNumber,
    int minLineNumber,
    int maxLineNumber,
  ) => _lines.getActiveIndentGuide(lineNumber, minLineNumber, maxLineNumber);

  List<int> getLinesIndentGuides(int startLineNumber, int endLineNumber) =>
      _lines.getViewLinesIndentGuides(startLineNumber, endLineNumber);

  List<List<IndentGuide>> getBracketGuidesInRangeByLine(
    int startLineNumber,
    int endLineNumber,
    Position? activePosition,
    BracketGuideOptions options,
  ) => _lines.getViewLinesBracketGuides(
    startLineNumber,
    endLineNumber,
    activePosition,
    options,
  );

  @override
  String getLineContent(int lineNumber) =>
      _lines.getViewLineContent(lineNumber);

  int getLineLength(int lineNumber) => _lines.getViewLineLength(lineNumber);

  @override
  int getLineMinColumn(int lineNumber) =>
      _lines.getViewLineMinColumn(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) =>
      _lines.getViewLineMaxColumn(lineNumber);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      strings.firstNonWhitespaceIndex(getLineContent(lineNumber)) + 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      switch (strings.lastNonWhitespaceIndex(getLineContent(lineNumber))) {
        -1 => 0,
        final index => index + 2,
      };

  bool getViewLineContinuesWithWrappedLine(int lineNumber) =>
      _lines.getViewLineContinuesWithWrappedLine(lineNumber);

  ViewLineData getViewLineData(int lineNumber) =>
      _lines.getViewLineData(lineNumber);

  /// The lines from [startLineNumber] to [endLineNumber], with null for those
  /// that are not [needed].
  List<ViewLineData?> getViewLinesData(
    int startLineNumber,
    int endLineNumber,
    List<bool> needed,
  ) => _lines.getViewLinesData(startLineNumber, endLineNumber, needed);

  /// What is drawn of a line in [visibleRange], which stays the same while its
  /// lines are drawn.
  ViewLineRenderingData getViewportViewLineRenderingData(
    Range visibleRange,
    int lineNumber,
  ) => _getViewLineRenderingData(
    lineNumber,
    _decorations.getDecorationsViewportData(visibleRange),
    lineNumber - visibleRange.startLineNumber,
  );

  /// The part of [getViewportViewLineRenderingData] that can change without an
  /// event that names the line. It does not read the text.
  ViewLineConditions getViewportLineConditions(
    Range visibleRange,
    int lineNumber,
  ) {
    final collection = _decorations.getDecorationsViewportData(visibleRange);
    final index = lineNumber - visibleRange.startLineNumber;
    return ViewLineConditions(
      lineNumber: lineNumber,
      inlineDecorations: collection.inlineDecorations[index],
      textDirection: _getTextDirection(lineNumber, collection.decorations),
      hasVariableFonts: collection.hasVariableFonts[index],
      tabSize: model.options.tabSize,
      mightContainRtl: model.mightContainRtl,
    );
  }

  /// What is drawn of a line that may be anywhere.
  ViewLineRenderingData getViewLineRenderingData(int lineNumber) =>
      _getViewLineRenderingData(
        lineNumber,
        _decorations.getDecorationsOnLine(lineNumber),
        0,
      );

  ViewLineRenderingData _getViewLineRenderingData(
    int lineNumber,
    ViewDecorationsCollection collection,
    int index,
  ) {
    final line = _lines.getViewLineData(lineNumber);
    final content = line.content;
    final isBasicAscii =
        !model.mightContainNonBasicAscii && !line.hasInjectedText ||
        strings.isBasicAscii(content);
    return ViewLineRenderingData(
      line,
      isBasicAscii: isBasicAscii,
      containsRtl:
          !isBasicAscii &&
          model.mightContainRtl &&
          strings.containsRtl(content),
      inlineDecorations: line.inlineDecorations.isEmpty
          ? collection.inlineDecorations[index]
          : [...collection.inlineDecorations[index], ...line.inlineDecorations],
      tabSize: model.options.tabSize,
      textDirection: _getTextDirection(lineNumber, collection.decorations),
      hasVariableFonts: collection.hasVariableFonts[index],
    );
  }

  @override
  EditorTextDirection getTextDirection(int lineNumber) => _getTextDirection(
    lineNumber,
    _decorations.getDecorationsOnLine(lineNumber).decorations,
  );

  static EditorTextDirection _getTextDirection(
    int lineNumber,
    List<ViewModelDecoration> decorations,
  ) {
    var rtlCount = 0;
    for (final ViewModelDecoration(:range, :options) in decorations) {
      if (range.startLineNumber <= lineNumber &&
          lineNumber <= range.endLineNumber) {
        rtlCount += switch (options.textDirection) {
          .rtl => 1,
          .ltr => -1,
          null => 0,
        };
      }
    }
    return rtlCount > 0 ? .rtl : .ltr;
  }

  // endregion

  // region Decorations

  List<ViewModelDecoration> getMinimapDecorationsInRange(Range range) =>
      _decorations.getMinimapDecorationsInRange(range);

  List<ViewModelDecoration> getDecorationsInViewport(Range visibleRange) =>
      _decorations.getDecorationsViewportData(visibleRange).decorations;

  InjectedTextOptions? getInjectedTextAt(Position viewPosition) =>
      _lines.getInjectedTextAt(viewPosition);

  /// What the overview ruler shows with [theme], in groups of one color.
  List<OverviewRulerDecorationsGroup> getAllOverviewRulerDecorations(
    IColorTheme theme,
  ) {
    final groups = <EditorColor?, OverviewRulerDecorationsGroup>{};
    OverviewRulerDecorationsGroup? group;
    int viewLineOf(Position position) => coordinatesConverter
        .getViewLineNumberOfModelPosition(position.lineNumber, position.column);
    for (final ModelDecoration(:range, :options)
        in model.getOverviewRulerDecorations(
          ownerId: _editorId,
          filterOutValidation: _decorations.filterOutValidation,
          filterFontDecorations: _decorations.filterFontDecorations,
        )) {
      if (options.overviewRuler case final ruler?) {
        final color = ruler.getColor(theme);
        // Most have the color of the one before them.
        if (group == null || !identical(color, group.color)) {
          group = groups[color] ??= OverviewRulerDecorationsGroup(
            color,
            options.zIndex,
          );
        }
        group.add(
          ruler.position,
          viewLineOf(range.startPosition),
          viewLineOf(range.endPosition),
        );
      }
    }
    return groups.values.toList();
  }

  /// The size of the font at a position of the text as it is written in CSS, or
  /// null if all lines have the font of the options.
  String? getFontSizeAtPosition(Position position) {
    if (!_options.get(.allowVariableFonts)) {
      return null;
    }
    for (final decoration in model.getFontDecorationsInRange(
      .fromPositions(position),
      ownerId: _editorId,
    )) {
      if (decoration.options.fontSize case final fontSize?
          when fontSize.isNotEmpty) {
        return fontSize;
      }
    }
    return '${formatJsNumber(_options.get(.fontInfo).fontSize)}px';
  }

  // endregion

  // region Text

  @override
  String getValueInRange(Range range, EndOfLinePreference eol) =>
      model.getValueInRange(
        coordinatesConverter.convertViewRangeToModelRange(range),
        eol,
      );

  @override
  int getValueLengthInRange(Range range, EndOfLinePreference eol) =>
      model.getValueLengthInRange(
        coordinatesConverter.convertViewRangeToModelRange(range),
        eol,
      );

  @override
  Position modifyPosition(Position position, int offset) =>
      coordinatesConverter.convertModelPositionToViewPosition(
        model.modifyPosition(
          coordinatesConverter.convertViewPositionToModelPosition(position),
          offset,
        ),
      );

  /// The position of the text that is [deltaOffset] characters behind
  /// [viewAnchorPosition], where each of the [lineFeedCount] line breaks between
  /// them counts as one.
  Position deduceModelPositionRelativeToViewPosition(
    Position viewAnchorPosition,
    int deltaOffset,
    int lineFeedCount,
  ) {
    final anchor = coordinatesConverter.convertViewPositionToModelPosition(
      viewAnchorPosition,
    );
    final lineFeeds = model.eol.length == 2 ? lineFeedCount : 0;
    return model.getPositionAt(
      model.getOffsetAt(anchor) +
          deltaOffset +
          (deltaOffset < 0 ? -lineFeeds : lineFeeds),
    );
  }

  /// The texts to copy of [modelRanges], in their order in the text.
  ///
  /// With [emptySelectionClipboard] a range that is empty copies its line, once
  /// for each line. Otherwise it copies nothing.
  List<({Range range, String text})> getPlainTextToCopy(
    List<Range> modelRanges, {
    required bool emptySelectionClipboard,
    required bool forceCrlf,
  }) {
    if (_isPlaceholder) {
      return const []; // Not the break of its empty line.
    }
    final eol = forceCrlf ? '\r\n' : model.eol;
    ({Range range, String text}) copy(Range range, {bool isLine = false}) => (
      range: range,
      text:
          model.getValueInRange(range, forceCrlf ? .crlf : .textDefined) +
          (isLine ? eol : ''),
    );

    final result = <({Range range, String text})>[];
    var previousLine = 0;
    for (final range in modelRanges.sorted(Range.compareRangesUsingStarts)) {
      final line = range.startLineNumber;
      if (!range.isEmpty) {
        result.add(copy(range));
      } else if (emptySelectionClipboard && line != previousLine) {
        result.add(
          copy(
            Range(
              line,
              model.getLineMinColumn(line),
              line,
              model.getLineMaxColumn(line),
            ),
            isLine: true,
          ),
        );
      }
      previousLine = line;
    }
    return result;
  }

  /// The language of the text of [modelRanges], and what makes the text in its
  /// colors as HTML, as long as nobody changes it.
  ///
  /// Null if there is nothing to copy, for several ranges and for a text without
  /// a language.
  ({String mode, String Function() toHtml})? getRichTextToCopy(
    List<Range> modelRanges, {
    required bool emptySelectionClipboard,
  }) {
    final languageId = model.languageId;
    if (languageId == kPlaintextLanguageId || modelRanges.length != 1) {
      return null;
    }
    var range = modelRanges.single;
    if (range.isEmpty) {
      if (!emptySelectionClipboard) {
        return null;
      }
      final line = range.startLineNumber;
      range = Range(
        line,
        model.getLineMinColumn(line),
        line,
        model.getLineMaxColumn(line),
      );
    }
    return (mode: languageId, toHtml: () => _toHtml(range));
  }

  String _toHtml(Range range) {
    final fontInfo = _options.get(.fontInfo);
    final colorMap = [
      '#000000',
      for (final color in (tokenizationRegistry.colorMap ?? const []).skip(1))
        color.formatHex(),
    ];
    final html = StringBuffer('<div style="');
    for (final (name, value) in [
      ('color', colorMap.elementAtOrNull(ColorId.defaultForeground.value)),
      (
        'background-color',
        colorMap.elementAtOrNull(ColorId.defaultBackground.value),
      ),
      ('font-family', _fontFamilyForHtml(fontInfo.fontFamily)),
      ('font-weight', fontInfo.fontWeight),
      ('font-size', '${formatJsNumber(fontInfo.fontSize)}px'),
      ('line-height', '${fontInfo.lineHeight}px'),
      ('white-space', 'pre'),
    ]) {
      if (value != null) {
        html.write('$name: $value;');
      }
    }
    html.write('">');
    final lines = ColoredLineWriter(
      html,
      colorMap: colorMap,
      tabSize: model.options.tabSize,
      useNbsp: isWindows,
    );
    for (
      var line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      final tokens = model.tokenization.getLineTokens(line);
      final text = tokens.lineContent;
      if (text.isEmpty) {
        html.write('<br>');
      } else {
        lines.write(
          text,
          tokens,
          startOffset: line == range.startLineNumber
              ? range.startColumn - 1
              : 0,
          endOffset: line == range.endLineNumber
              ? range.endColumn - 1
              : text.length,
        );
      }
    }
    html.write('</div>');
    return html.toString();
  }

  /// The names of [fontFamily] and then those of the default, for an attribute
  /// in double quotes. Only the default if it has a sign that could end the style.
  static String _fontFamilyForHtml(String fontFamily) {
    if (fontFamily == defaultFontFamily ||
        fontFamily.contains(RegExp(r'[:;\\/<>]'))) {
      return defaultFontFamily;
    }
    final names = fontFamily.replaceAll('"', "'");
    final needsQuotes =
        !names.contains(RegExp("[,']")) && names.contains(RegExp('[+ ]'));
    return "${needsQuotes ? "'$names'" : names}, $defaultFontFamily";
  }

  // endregion

  // region Cursors

  @override
  CursorState get primaryCursorState => _cursors.primaryCursorState;

  @override
  int get lastAddedCursorIndex => _cursors.lastAddedCursorIndex;

  @override
  List<CursorState> get cursorStates => _cursors.cursorStates;

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) => _change((events) => _cursors.setStates(events, source, reason, states));

  @override
  ColumnSelectData get cursorColumnSelectData =>
      _cursors.cursorColumnSelectData;
  @override
  set cursorColumnSelectData(ColumnSelectData data) =>
      _cursors.cursorColumnSelectData = data;

  @override
  List<Range> get cursorAutoClosedCharacters => _cursors.autoClosedCharacters;

  @override
  EditOperationType get prevEditOperationType => _cursors.prevEditOperationType;
  @override
  set prevEditOperationType(EditOperationType type) =>
      _cursors.prevEditOperationType = type;

  @override
  List<Selection> get selections => _cursors.selections;

  Selection get selection => primaryCursorState.modelState.selection;

  void setSelections(
    String source,
    List<Selection> selections, [
    CursorChangeReason reason = .notSet,
  ]) => _change(
    (events) => _cursors.setSelections(events, source, selections, reason),
  );

  /// Gives the cursors the [selections] that they had when the editor was
  /// closed.
  void restoreSelections(List<Selection> selections) =>
      _change((events) => _cursors.restoreSelections(events, selections));

  void _edit(void Function(ViewModelEventsCollector events) edit) {
    if (_isPlaceholder) {
      return;
    }
    if (_cursorConfig.readOnly) {
      _dispatcher.emitOutgoingEvent(const ReadOnlyEditAttemptEvent());
    } else {
      _change(edit);
    }
  }

  /// Makes [edits] and gives the cursors the selections that
  /// [cursorStateComputer] finds for them.
  void executeEdits(
    String source,
    List<SingleEditOperation> edits,
    CursorStateComputer cursorStateComputer,
    TextModelEditSource reason,
  ) => _edit(
    (events) => _cursors.executeEdits(
      events,
      source,
      edits,
      cursorStateComputer,
      reason,
    ),
  );

  void startComposition() => _edit((_) => _cursors.startComposition());

  void endComposition(String source) =>
      _edit((events) => _cursors.endComposition(events, source));

  void type(String text, String source) =>
      _edit((events) => _cursors.type(events, text, source));

  /// See [CursorsController.compositionType].
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
    required String source,
  }) => _edit(
    (events) => _cursors.compositionType(
      events,
      text,
      source,
      replacePrevCharCount: replacePrevCharCount,
      replaceNextCharCount: replaceNextCharCount,
      positionDelta: positionDelta,
      replaced: replaced,
    ),
  );

  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    bool isBlock = false,
    required String source,
  }) => _edit(
    (events) => _cursors.paste(
      events,
      text,
      source,
      pasteOnNewLine: pasteOnNewLine,
      multicursorText: multicursorText,
      isBlock: isBlock,
    ),
  );

  void cut(String source) => _edit((events) => _cursors.cut(events, source));

  void executeCommand(ICommand command, String source) =>
      _edit((events) => _cursors.executeCommand(events, command, source));

  /// Runs one command for each cursor; null does nothing.
  void executeCommands(List<ICommand?> commands, String source) =>
      _edit((events) => _cursors.executeCommands(events, commands, source));

  @override
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) => _change(
    (events) => _cursors.revealAll(
      events,
      source,
      isMinimal: minimally,
      revealsHorizontally: horizontally,
    ),
  );

  @override
  void revealPrimaryCursor(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) => _change(
    (events) => _cursors.revealPrimary(
      events,
      source,
      isMinimal: minimally,
      revealsHorizontally: horizontally,
    ),
  );

  @override
  void revealTopMostCursor(String source) =>
      revealRange(source, .fromPositions(_cursors.topMostViewPosition));

  @override
  void revealBottomMostCursor(String source) =>
      revealRange(source, .fromPositions(_cursors.bottomMostViewPosition));

  @override
  void revealPosition(Position position, {bool smooth = true}) => revealRange(
    'api',
    // Between two lines of one that wraps it is the end of the upper one, as for
    // any empty range.
    coordinatesConverter.convertModelRangeToViewRange(
      .fromPositions(model.validatePosition(position)),
    ),
    scrollType: smooth ? .smooth : .immediate,
  );

  @override
  void revealRange(
    String source,
    Range viewRange, {
    VerticalRevealType verticalType = .simple,
    bool horizontally = true,
    ScrollType scrollType = .smooth,
  }) => _change(
    (events) => events.emitViewEvent(
      ViewRevealRangeRequestEvent(
        viewRange,
        source: source,
        isMinimal: false,
        verticalType: verticalType,
        revealsHorizontally: horizontally,
        scrollType: scrollType,
      ),
    ),
  );

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) =>
      _lines.normalizePosition(position, affinity);

  @override
  int getLineIndentColumn(int lineNumber) =>
      _lines.getLineIndentColumn(lineNumber);

  // endregion
}

/// A position of the text that was in the first line of the view, and how far
/// that line was scrolled over the top.
typedef _ViewportPosition = ({Position position, int lineDelta});

/// The first line of the view, as it was drawn last.
class _ViewportStart(final ITextModel _model) implements IDisposable {
  /// Its number, and how far it was scrolled over the top. Null if it was not
  /// drawn yet or something has changed since then.
  ({int lineNumber, int lineDelta})? get line => _line;
  ({int lineNumber, int lineDelta})? _line;

  /// Follows the start of the line through the edits.
  String? _trackedRange;

  /// Where the start of the line is now.
  Position? get position => switch (_trackedRange) {
    final id? => _model.getTrackedRange(id)?.startPosition,
    null => null,
  };

  void _track(Range? range) => _trackedRange = _model.setTrackedRange(
    _trackedRange,
    range,
    .neverGrowsWhenTypingAtEdges,
  );

  @override
  void dispose() => _track(null);

  void update(ViewModel viewModel, int lineNumber) {
    final layout = viewModel.viewLayout;
    _track(
      .fromPositions(
        viewModel.coordinatesConverter.convertViewPositionToModelPosition(
          Position(lineNumber, viewModel.getLineMinColumn(lineNumber)),
        ),
      ),
    );
    _line = (
      lineNumber: lineNumber,
      lineDelta:
          layout.currentScrollTop -
          layout.getVerticalOffsetForLineNumber(lineNumber),
    );
  }

  void invalidate() => _line = null;
}
