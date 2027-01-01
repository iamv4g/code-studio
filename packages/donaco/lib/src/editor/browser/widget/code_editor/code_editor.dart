import '../../../../base/common/errors.dart';
import '../../../../base/common/event.dart';
import '../../../../base/common/lifecycle.dart';
import '../../../../nls.dart';
import '../../../../platform/quickinput/common/quick_input.dart';
import '../../../common/config/editor_options.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_type_edit_operations.dart'
    show PasteOperation, ReplacedText;
import '../../../common/cursor_events.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/services/language_features.dart';
import '../../../common/text_model_edit_source.dart';
import '../../../common/text_model_events.dart';
import '../../../common/view_events.dart';
import '../../../common/view_model/monospace_line_breaks_computer.dart';
import '../../../common/view_model/view_model_impl.dart';
import '../../../common/view_model_event_dispatcher.dart';
import '../../config/editor_configuration.dart';
import '../../controller/edit_context/clipboard_utils.dart'
    show ClipboardAction;
import '../../controller/edit_context/clipboard_utils.dart' as clipboard_utils;
import '../../editor_extensions.dart';
import '../../services/editor_services.dart';
import '../../view/view_controller.dart';
import '../../view/view_user_input_events.dart';
import '../../view_parts/content_widgets/content_widgets.dart';
import '../../view_parts/glyph_margin/glyph_margin.dart';
import '../../view_parts/overlay_widgets/overlay_widgets.dart';
import '../../view_parts/view_zones/view_zones.dart';

const _kNls = Nls('vs/editor/browser/widget/codeEditor/codeEditorWidget');

/// An editor shows another text. Null stands for no open text.
class const EditorTextChangedEvent({
  required final ITextModel? oldText,
  required final ITextModel? newText,
});

/// Text was pasted, and now is in [range]. [languageId] is its language, if that
/// was known where it was copied.
class const PasteEvent({
  required final Range range,
  required final String? languageId,
});

/// The cursors of an editor and the place that it shows, to come back to them.
class const EditorViewState({
  required final List<Selection> selections,
  required final ViewState view,

  /// What the parts of the editor have saved, such as which lines are folded.
  final Map<EditorContribution<IDisposable>, Object> contributions = const {},
});

/// A text in an editor.
class _Shown(
  final ITextModel text,
  final ViewModel viewModel,
  final ViewZones zones,
  final IAttachedView _attachedView, {

  /// Whether the text belongs to the editor, because none is open.
  required final bool isPlaceholder,
}) {
  final listeners = DisposableStore();

  void detach() {
    listeners.dispose();
    text.onBeforeDetached(_attachedView);
    zones.dispose();
    viewModel.dispose();
  }
}

/// An editor without a screen: its text, options, selections and commands, and
/// what others want to hear of them.
///
/// It works without a view, but has no size then. The application makes it and
/// disposes of it. It never disposes of a text that it was given, because another
/// editor can show the same one.
class CodeEditor(
  final EditorServices services, {
  ITextModel? text,
  EditorOptions? options,

  /// Whether it is a small one within something else, which the zoom of the
  /// editors leaves alone.
  bool isSimpleWidget = false,
}) extends Disposable implements ICommandEditor, ICommandDelegate {
  static int _lastId = 0;

  /// The owner of the decorations that only this editor shows.
  final int id = ++_lastId;

  /// The options and the size, for the view.
  late final EditorConfiguration configuration = registerDisposable(
    EditorConfiguration(
      _initialOptions,
      fontMeasurements: services.fontMeasurements,
      environment: const EditorEnvironment(width: 0, height: 0),
      isSimpleWidget: _isSimpleWidget,
    ),
  );
  final EditorOptions _initialOptions = options ?? EditorOptions();
  final bool _isSimpleWidget = isSimpleWidget;

  late _Shown _shown;

  this {
    registerDisposable(
      configuration.onDidChange.listen((event) {
        final held = _heldOptions;
        held == null ? _onDidChangeOptions.fire(event) : held.add(event);
      }),
    );
    _shown = _attach(text);
    _createContributions();
    if (!_isDisposed) services.addEditor(this);
  }

  final Map<EditorContribution<IDisposable>, IDisposable> _contributions = {};

  /// One that fails leaves the editor and the others as they are.
  void _createContributions() {
    for (final contribution in services.contributions) {
      if (_contributions.containsKey(contribution)) continue;
      try {
        final created = contribution.create(this);
        if (_isDisposed) {
          // It has disposed of the editor, and is too late for the others.
          _disposeContribution(created);
          return;
        }
        _contributions[contribution] = created;
      } catch (error, stackTrace) {
        onUnexpectedError(error, stackTrace);
        if (_isDisposed) return;
      }
    }
  }

  static void _disposeContribution(IDisposable contribution) {
    try {
      contribution.dispose();
    } catch (error, stackTrace) {
      onUnexpectedError(error, stackTrace);
    }
  }

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => _contributions[contribution] as T?;

  bool get isDisposed => _isDisposed;
  bool _isDisposed = false;

  @override
  void dispose() {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    services.removeEditor(this);
    _contributions.values.forEach(_disposeContribution);
    _contributions.clear();
    contentWidgets.dispose();
    overlayWidgets.dispose();
    glyphMarginWidgets.dispose();
    mouseEvents.dispose();
    _shown.detach();
    _forget(_shown);
    _isComposing = false;
    _onDidDispose
      ..fire(null)
      ..dispose();
    super.dispose();
  }

  final _onDidDispose = Emitter<void>();
  Event<void> get onDidDispose => _onDidDispose.event;

  // region Events

  /// All emitters have the same, so that who listens hears the events in the
  /// order in which they happen: what a listener causes waits until everybody
  /// has heard of the event before.
  final _deliveryQueue = EventDeliveryQueue();

  /// They are made when somebody needs them, which can be after the end.
  Emitter<T> _emitter<T>() {
    final emitter = Emitter<T>(deliveryQueue: _deliveryQueue);
    if (_isDisposed) {
      emitter.dispose();
    } else {
      registerDisposable(emitter);
    }
    return emitter;
  }

  /// Before the editor lets go of its text and its view model.
  Event<EditorTextChangedEvent> get onWillChangeText => _onWillChangeText.event;
  late final _onWillChangeText = _emitter<EditorTextChangedEvent>();

  /// The editor shows another text, or none, with a new view model.
  Event<EditorTextChangedEvent> get onDidChangeText => _onDidChangeText.event;
  late final _onDidChangeText = _emitter<EditorTextChangedEvent>();

  /// The view should give the keyboard to the text.
  Event<void> get onDidAskForFocus => _onDidAskForFocus.event;
  late final _onDidAskForFocus = _emitter<void>();

  /// Asks the view to give the keyboard to the text. Without one nothing happens.
  void focus() => _onDidAskForFocus.fire(null);

  Event<ModelContentChangedEvent> get onDidChangeContent =>
      _onDidChangeContent.event;
  late final _onDidChangeContent = _emitter<ModelContentChangedEvent>();

  Event<ModelLanguageChangedEvent> get onDidChangeLanguage =>
      _onDidChangeLanguage.event;
  late final _onDidChangeLanguage = _emitter<ModelLanguageChangedEvent>();

  Event<ModelLanguageConfigurationChangedEvent>
  get onDidChangeLanguageConfiguration =>
      _onDidChangeLanguageConfiguration.event;
  late final _onDidChangeLanguageConfiguration =
      _emitter<ModelLanguageConfigurationChangedEvent>();

  /// The options of the text, such as the size of a tab.
  Event<ModelOptionsChangedEvent> get onDidChangeTextOptions =>
      _onDidChangeTextOptions.event;
  late final _onDidChangeTextOptions = _emitter<ModelOptionsChangedEvent>();

  Event<ModelDecorationsChangedEvent> get onDidChangeDecorations =>
      _onDidChangeDecorations.event;
  late final _onDidChangeDecorations = _emitter<ModelDecorationsChangedEvent>();

  Event<ModelTokensChangedEvent> get onDidChangeTokens =>
      _onDidChangeTokens.event;
  late final _onDidChangeTokens = _emitter<ModelTokensChangedEvent>();

  Event<ModelLineHeightChangedEvent> get onDidChangeLineHeight =>
      _onDidChangeLineHeight.event;
  late final _onDidChangeLineHeight = _emitter<ModelLineHeightChangedEvent>();

  Event<ModelFontChangedEvent> get onDidChangeFont => _onDidChangeFont.event;
  late final _onDidChangeFont = _emitter<ModelFontChangedEvent>();

  /// The options of the editor. Its size is one of them, in `layoutInfo`.
  Event<ConfigurationChangedEvent> get onDidChangeOptions =>
      _onDidChangeOptions.event;
  late final _onDidChangeOptions = _emitter<ConfigurationChangedEvent>();

  Event<CursorStateChangedEvent> get onDidChangeCursor =>
      _onDidChangeCursor.event;
  late final _onDidChangeCursor = _emitter<CursorStateChangedEvent>();

  Event<ScrollChangedEvent> get onDidScroll => _onDidScroll.event;
  late final _onDidScroll = _emitter<ScrollChangedEvent>();

  Event<ContentSizeChangedEvent> get onDidChangeContentSize =>
      _onDidChangeContentSize.event;
  late final _onDidChangeContentSize = _emitter<ContentSizeChangedEvent>();

  Event<void> get onDidChangeHiddenAreas => _onDidChangeHiddenAreas.event;
  late final _onDidChangeHiddenAreas = _emitter<void>();

  Event<void> get onDidChangeViewZones => _onDidChangeViewZones.event;
  late final _onDidChangeViewZones = _emitter<void>();

  /// Somebody wanted to change the text of an editor that is read-only.
  Event<void> get onDidAttemptReadOnlyEdit => _onDidAttemptReadOnlyEdit.event;
  late final _onDidAttemptReadOnlyEdit = _emitter<void>();

  /// Whether the text has the focus now.
  Event<bool> get onDidChangeTextFocus => _onDidChangeTextFocus.event;
  late final _onDidChangeTextFocus = _emitter<bool>();

  /// Whether the text or a widget of the editor has the focus now.
  Event<bool> get onDidChangeWidgetFocus => _onDidChangeWidgetFocus.event;
  late final _onDidChangeWidgetFocus = _emitter<bool>();

  /// The user types a text.
  Event<String> get onWillType => _onWillType.event;
  late final _onWillType = _emitter<String>();

  /// The user has typed a text. The events of the change came before.
  Event<String> get onDidType => _onDidType.event;
  late final _onDidType = _emitter<String>();

  /// The user has pasted something.
  Event<PasteEvent> get onDidPaste => _onDidPaste.event;
  late final _onDidPaste = _emitter<PasteEvent>();

  /// An input method has begun to compose a text, or has ended it.
  Event<bool> get onDidChangeComposition => _onDidChangeComposition.event;
  late final _onDidChangeComposition = _emitter<bool>();

  void _onViewModelEvent(OutgoingViewModelEvent event) {
    if (!hasOpenText &&
        event is! FocusChangedEvent &&
        event is! WidgetFocusChangedEvent) {
      return; // Nobody has to know that there is a text.
    }
    switch (event) {
      case FocusChangedEvent(:final hasFocus):
        if (hasFocus != _toldTextFocus) {
          _toldTextFocus = hasFocus;
          _onFocus(hasFocus);
          _onDidChangeTextFocus.fire(hasFocus);
        }
      case WidgetFocusChangedEvent(:final hasFocus):
        if (hasFocus != _toldWidgetFocus) {
          _toldWidgetFocus = hasFocus;
          _onFocus(hasFocus);
          _onDidChangeWidgetFocus.fire(hasFocus);
        }
      case CursorStateChangedEvent():
        if (event.reachedMaxCursorCount) {
          _tellCursorLimit();
        }
        _onDidChangeCursor.fire(event);
      case ScrollChangedEvent():
        _onDidScroll.fire(event);
      case ContentSizeChangedEvent():
        _onDidChangeContentSize.fire(event);
      case OutgoingViewZonesChangedEvent():
        _onDidChangeViewZones.fire(null);
      case HiddenAreasChangedEvent():
        _onDidChangeHiddenAreas.fire(null);
      case ReadOnlyEditAttemptEvent():
        _onDidAttemptReadOnlyEdit.fire(null);
      case OutgoingModelContentChangedEvent(:final event):
        _onDidChangeContent.fire(event);
      case OutgoingModelLanguageChangedEvent(:final event):
        _onDidChangeLanguage.fire(event);
      case OutgoingModelLanguageConfigurationChangedEvent(:final event):
        _onDidChangeLanguageConfiguration.fire(event);
      case OutgoingModelOptionsChangedEvent(:final event):
        _onDidChangeTextOptions.fire(event);
      case OutgoingModelDecorationsChangedEvent(:final event):
        _onDidChangeDecorations.fire(event);
      case OutgoingModelTokensChangedEvent(:final event):
        _onDidChangeTokens.fire(event);
      case OutgoingModelLineHeightChangedEvent(:final event):
        _onDidChangeLineHeight.fire(event);
      case OutgoingModelFontChangedEvent(:final event):
        _onDidChangeFont.fire(event);
    }
  }

  /// What the listeners have heard last.
  bool _toldTextFocus = false;
  bool _toldWidgetFocus = false;

  void _onFocus(bool hasFocus) {
    if (hasFocus) {
      services.onDidFocusEditor(this);
    }
  }

  void _tellCursorLimit() {
    final run = services.runApplicationCommand;
    services.notifications.warnWithChoices(
      .format(
        _kNls.localize(
          'cursors.maximumLinked',
          'The number of cursors has been limited to {0}. Consider using {1} '
              'for larger changes or increase the editor multi cursor limit '
              'setting.',
        ),
        [
          (text: '${getOption(.multiCursorLimit)}', link: null),
          (
            text: _kNls.localize(
              'cursors.findAndReplaceLink',
              'find and replace',
            ),
            link:
                'https://code.visualstudio.com/docs/editor/codebasics'
                '#_find-and-replace',
          ),
        ],
      ),
      [
        if (run != null) ...[
          (
            label: 'Find and Replace',
            run: () => run('editor.action.startFindReplaceAction'),
          ),
          (
            label: _kNls.localize('goToSetting', 'Increase Multi Cursor Limit'),
            run: () => run('workbench.action.openSettings2', {
              'query': 'editor.multiCursorLimit',
            }),
          ),
        ],
      ],
    );
  }

  // endregion

  // region Text

  /// What the editor shows. Without an open text it is an empty one of its own,
  /// into which nobody can type.
  ITextModel get text => _shown.text;

  /// Whether [text] is one that the editor was given. An editor that was disposed
  /// of has none.
  bool get hasOpenText => !_isDisposed && !_shown.isPlaceholder;

  /// Shows [newText] from its start, or with null no open text. The options, the
  /// focus and who listens stay.
  ///
  /// The editor does the same by itself when its text is disposed of.
  void setText(ITextModel? newText) {
    if (_isDisposed) {
      throw BugIndicatingError('The editor is disposed of');
    }
    if (identical(newText, _openText)) {
      return; // Also while it is being disposed of.
    }
    if (newText != null && _isGone(newText)) {
      throw BugIndicatingError('The text is disposed of');
    }
    // The input method composes in the old text only. Who hears of it can show
    // another one, or dispose of the new one.
    endComposition();
    if (newText != null && _isGone(newText)) {
      newText = null;
    }
    if (_isDisposed || identical(newText, _openText)) {
      return;
    }
    _onWillChangeText.fire(
      EditorTextChangedEvent(oldText: _openText, newText: newText),
    );
    // Who heard of it can have disposed of the new text or of the editor, or
    // shown yet another text.
    if (newText != null && _isGone(newText)) {
      newText = null;
    }
    final oldText = _openText;
    if (_isDisposed || identical(newText, oldText)) {
      return;
    }
    _replace(
      newText,
      EditorTextChangedEvent(oldText: oldText, newText: newText),
    );
  }

  ITextModel? get _openText => hasOpenText ? text : null;

  static bool _isGone(ITextModel text) => text.isDisposed || text.isDisposing;

  /// Lets go of the text, attaches [newText] and tells [event].
  void _replace(ITextModel? newText, [EditorTextChangedEvent? event]) {
    final held = _heldOptions = [];
    final old = _shown..detach();
    _shown = _attach(newText);
    _heldOptions = null;
    viewModel
      ..hasFocus = old.viewModel.hasFocus
      ..hasWidgetFocus = old.viewModel.hasWidgetFocus;
    if (event != null) {
      _onDidChangeText.fire(event);
    }
    // After the others have heard of it, who may still want to know where they
    // were.
    _forget(old);
    if (!_isDisposed) {
      held.forEach(_onDidChangeOptions.fire);
    }
  }

  /// What another text changes in the options, such as the width of the line
  /// numbers. It is told when all have heard of that text: before, the editor has
  /// none, and who hears of the options can show yet another one.
  List<ConfigurationChangedEvent>? _heldOptions;

  _Shown _attach(ITextModel? openText) {
    final text = openText ?? services.createText('');
    // Nobody sees the empty one, so the options wait for the next text.
    if (openText != null) {
      configuration
        ..isDominatedByLongLines = text.isDominatedByLongLines()
        ..modelLineCount = text.lineCount;
    }
    final attachedView = text.onBeforeAttached();
    final lineBreaks = MonospaceLineBreaksComputerFactory.fromOptions(
      configuration.options,
    );
    final viewModel = ViewModel(
      editorId: id,
      configuration: configuration,
      model: text,
      isPlaceholder: openText == null,
      advancedLineBreaksComputerFactory: lineBreaks,
      simpleLineBreaksComputerFactory: lineBreaks,
      scheduleAtNextAnimationFrame: services.scheduleAtNextAnimationFrame,
      languageConfigurationService: services.languageConfigurations,
      themeService: services.themes,
      attachedView: attachedView,
    );
    final shown = _Shown(
      text,
      viewModel,
      ViewZones(configuration, viewModel),
      attachedView,
      isPlaceholder: openText == null,
    );
    // Before the editor listens: what they change in the new view is no event of an
    // editor that still has the old one.
    final openViewModel = openText == null ? null : viewModel;
    contentWidgets.attachTo(openViewModel);
    overlayWidgets.attachTo(openViewModel);
    glyphMarginWidgets.attachTo(openViewModel);
    shown.listeners
      ..add(
        text.onWillDispose.listen(
          (_) => shown.isPlaceholder ? _replace(null) : setText(null),
        ),
      )
      ..add(viewModel.onEvent.listen(_onViewModelEvent));
    return shown;
  }

  /// Removes what is left of this editor in a text that it no longer shows.
  void _forget(_Shown old) {
    if (old.isPlaceholder) {
      old.text.dispose();
    } else if (!old.text.isDisposed) {
      old.text.removeAllDecorationsWithOwnerId(id);
    }
  }

  /// The text as the editor shows it: wrapped, folded, with its cursors. Another
  /// text has another one.
  @override
  ViewModel get viewModel => _shown.viewModel;

  /// The room between the lines for something else. Another text has none at first,
  /// and other [ViewZones].
  ViewZones get zones => _shown.zones;

  /// What stands at places in the text and scrolls with it. Another text keeps them,
  /// at the same numbers of lines and columns.
  final ContentWidgets contentWidgets = ContentWidgets();

  /// What stands at places of the editor. Another text keeps them.
  final OverlayWidgets overlayWidgets = OverlayWidgets();

  /// What stands in the margin beside lines of the text. Another text keeps them, at
  /// the same numbers of lines.
  final GlyphMarginWidgets glyphMarginWidgets = GlyphMarginWidgets();

  /// What the mouse does on the editor, whatever shows it.
  final EditorMouseEvents mouseEvents = EditorMouseEvents();

  // endregion

  // region Options

  ComputedEditorOptions get options => configuration.options;
  T getOption<T>(EditorOption<T> option) => options.get(option);

  /// Changes those options that [update] has.
  void updateOptions(EditorOptions update) =>
      configuration.updateOptions(update);

  // endregion

  // region Focus

  /// Whether what the user types comes here.
  bool get hasTextFocus => viewModel.hasFocus;

  /// Whether the text or a widget of the editor has the focus.
  bool get hasWidgetFocus => viewModel.hasWidgetFocus;

  // endregion

  // region Cursors

  /// That of the first cursor first.
  List<Selection> get selections => viewModel.selections;
  set selections(List<Selection> selections) => setSelections(selections);

  Selection get selection => viewModel.selection;
  set selection(Selection selection) => setSelections([selection]);

  /// Where the first cursor is.
  Position get position => selection.position;
  set position(Position position) => selection = .fromPositions(position);

  /// Sets all cursors. [source] says who asks for it; the event has it.
  void setSelections(
    List<Selection> selections, {
    String source = kProgramSource,
    CursorChangeReason reason = .notSet,
  }) {
    if (selections.isEmpty) {
      throw ArgumentError.value(selections, 'selections', 'There are none');
    }
    viewModel.setSelections(source, selections, reason);
  }

  // endregion

  // region Scrolling

  /// The lines that can be seen in full, without those that are folded.
  List<Range> get visibleRanges => viewModel.visibleRanges;

  int get scrollTop => viewModel.viewLayout.currentScrollTop;
  int get scrollLeft => viewModel.viewLayout.currentScrollLeft;

  void scrollTo({
    double? top,
    double? left,
    ScrollType scrollType = .immediate,
  }) => viewModel.viewLayout.setScrollPosition(
    scrollType,
    scrollTop: top,
    scrollLeft: left,
  );

  /// Scrolls until [range] can be seen. A range that is not in the text is moved
  /// into it.
  void reveal(
    Range range, {
    VerticalRevealType place = .simple,
    bool horizontally = true,
    ScrollType scrollType = .smooth,
  }) => viewModel.revealRange(
    kProgramSource,
    viewModel.coordinatesConverter.convertModelRangeToViewRange(
      text.validateRange(range),
    ),
    verticalType: place,
    horizontally: horizontally,
    scrollType: scrollType,
  );

  /// Scrolls up or down until the lines from [from] to [to] can be seen.
  void revealLines(
    int from,
    int to, {
    VerticalRevealType place = .simple,
    ScrollType scrollType = .smooth,
  }) => reveal(
    Range(from, 1, to, 1),
    place: place,
    horizontally: false,
    scrollType: scrollType,
  );

  /// How far the place [position] is from the start of the text.
  int getTopForPosition(Position position) => viewModel.viewLayout
      .getVerticalOffsetForLineNumber(_toViewPosition(position).lineNumber);

  /// How far the end of the line [lineNumber] is from the start of the text, with
  /// all of its parts if it is wrapped.
  int getBottomForLineNumber(int lineNumber, {bool includeViewZones = false}) =>
      viewModel.viewLayout.getVerticalOffsetAfterLineNumber(
        _toViewPosition(
          Position(lineNumber, text.getLineMaxColumn(_toLine(lineNumber))),
        ).lineNumber,
        includeViewZones: includeViewZones,
      );

  int _toLine(int lineNumber) => lineNumber.clamp(1, text.lineCount);

  Position _toViewPosition(Position position) => viewModel.coordinatesConverter
      .convertModelPositionToViewPosition(text.validatePosition(position));

  /// The cursors and the place that is shown, for [restoreViewState]. A text that
  /// is shown again starts at its top without it.
  EditorViewState saveViewState() => EditorViewState(
    selections: selections,
    view: viewModel.saveState(),
    contributions: {
      for (final MapEntry(key: contribution, value: part)
          in _contributions.entries)
        if (part is IEditorContributionWithState)
          contribution: ?part.saveViewState(),
    },
  );

  void restoreViewState(EditorViewState state) {
    final EditorViewState(:selections, :view, :contributions) = state;
    if (selections.isNotEmpty) {
      viewModel.restoreSelections(selections);
    }
    for (final MapEntry(key: contribution, value: saved)
        in contributions.entries) {
      if (_contributions[contribution]
          case final IEditorContributionWithState part) {
        part.restoreViewState(saved);
      }
    }
    final (:scrollTop, :scrollLeft) = viewModel.reduceRestoreState(view);
    scrollTo(top: scrollTop.toDouble(), left: scrollLeft.toDouble());
    viewModel.visibleLinesStabilized();
  }

  // endregion

  // region Edits

  bool get _isEditable => hasOpenText && !getOption(.readOnly);

  /// Ends the current step to undo.
  @override
  void pushUndoStop() {
    if (_isEditable) {
      text.pushStackElement();
    }
  }

  /// Goes on with the last step to undo.
  void popUndoStop() {
    if (_isEditable) {
      text.popStackElement();
    }
  }

  /// Makes [edits], which the user can undo, and returns whether they could be
  /// made: not in an editor that is read-only.
  ///
  /// The cursors go with the text, unless [selections] says where they are to be.
  bool edit(
    List<SingleEditOperation> edits, {
    CursorStateComputer? selections,
    String source = kProgramSource,
    TextModelEditSource? reason,
  }) {
    if (!_isEditable) {
      return false;
    }
    viewModel.executeEdits(
      source,
      edits,
      selections ?? (_) => null,
      reason ?? .unknown(name: source),
    );
    return true;
  }

  /// Changes the decorations that only this editor shows. They go when it shows
  /// another text. An editor that was disposed of changes none.
  T? changeDecorations<T>(
    T Function(IModelDecorationsChangeAccessor accessor) change,
  ) => _isDisposed ? null : text.changeDecorations(change, ownerId: id);

  @override
  void executeCommands(String source, List<ICommand?> commands) {
    if (hasOpenText) {
      viewModel.executeCommands(commands, source);
    }
  }

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) => edit(edits, selections: (_) => selections, source: source);

  @override
  Object? getSetting(String name) => services.configuration.getValue(
    name,
    .new(overrideIdentifier: text.languageId, resource: text.uri),
  );

  @override
  IQuickInputService? get quickInput => services.quickInput;

  @override
  LanguageFeatures get languageFeatures => services.languageFeatures;

  @override
  void announce(String message) => services.announce(message);

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      clipboard_utils.useClipboard(action, services.clipboard, viewModel, this);

  /// Copies what is selected. Without a selection it is the line of the cursor,
  /// unless the option `emptySelectionClipboard` is off.
  ///
  /// This and the two below are for a menu. They do what the keys do, also while
  /// the editor does not have the focus.
  Future<void> copyToClipboard() => useClipboard(.copy);

  /// Copies as [copyToClipboard] does, and deletes it at once.
  Future<void> cutToClipboard() => useClipboard(.cut);

  /// Pastes when the clipboard answers, if the editor still has the same text.
  Future<void> pasteFromClipboard() => useClipboard(.paste);

  /// Runs the command with this name in VS Code. [arguments] is a value of JSON.
  CommandExecution runCommand(
    String id, {
    Object? arguments,
    String source = kProgramSource,
  }) => services.commands.execute(id, this, arguments, source);

  // endregion

  // region What the user types

  /// Whether an input method composes a text.
  bool get isComposing => _isComposing;
  bool _isComposing = false;

  @override
  void type(String text) {
    if (text.isEmpty || !hasOpenText) {
      return;
    }
    _onWillType.fire(text);
    if (!hasOpenText) {
      return; // Who heard of it has disposed of the text.
    }
    viewModel.type(text, kKeyboardSource);
    _onDidType.fire(text);
  }

  @override
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
  }) {
    if (hasOpenText) {
      viewModel.compositionType(
        text,
        replacePrevCharCount: replacePrevCharCount,
        replaceNextCharCount: replaceNextCharCount,
        positionDelta: positionDelta,
        replaced: replaced,
        source: kKeyboardSource,
      );
    }
  }

  @override
  void startComposition() {
    if (!hasOpenText) {
      return;
    }
    _isComposing = true;
    viewModel.startComposition();
    _onDidChangeComposition.fire(true);
  }

  @override
  void endComposition() {
    if (!_isComposing) {
      return;
    }
    _isComposing = false;
    viewModel.endComposition(kKeyboardSource);
    _onDidChangeComposition.fire(false);
  }

  @override
  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    String? mode,
    bool isBlock = false,
  }) {
    if (!hasOpenText) {
      return;
    }
    final shown = _shown;
    var start = selection.startPosition;
    // A line goes above that of the cursor, which stays beside what it is at.
    final isLine =
        pasteOnNewLine &&
        selections.length == 1 &&
        selection.isEmpty &&
        PasteOperation.isWholeLine(text);
    shown.viewModel.paste(
      text,
      pasteOnNewLine: pasteOnNewLine,
      multicursorText: multicursorText,
      isBlock: isBlock,
      source: kKeyboardSource,
    );
    if (!identical(shown, _shown)) {
      return; // Who heard of the change has shown another text.
    }
    var end = selection.startPosition;
    if (isLine && end.lineNumber > start.lineNumber) {
      start = Position(start.lineNumber, 1);
      end = Position(end.lineNumber, 1);
    }
    _onDidPaste.fire(
      PasteEvent(range: .fromPositions(start, end), languageId: mode),
    );
  }

  @override
  void cut() {
    if (hasOpenText) {
      viewModel.cut(kKeyboardSource);
    }
  }

  // endregion
}
