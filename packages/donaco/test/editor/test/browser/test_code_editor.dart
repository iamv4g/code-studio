import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_edit_source.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:donaco/src/editor/common/view_model_event_dispatcher.dart';

import '../common/modes/test_language_configuration_service.dart';
import '../common/test_font_info.dart';
import '../common/test_text_model.dart';

/// Runs [callback] with an editor on [text], which it disposes of.
/// [configuration] is that of its language.
void withTestCodeEditor(
  String text,
  void Function(TestCodeEditor editor) callback, {
  EditorOptions? options,
  LanguageConfiguration? configuration,
}) {
  final configurations = TestLanguageConfigurationService();
  final registration = configuration == null
      ? null
      : configurations.register(kPlaintextLanguageId, configuration);
  final model = createTextModel(
    text,
    languageConfigurationService: configurations,
  );
  final editor = TestCodeEditor(model, configurations, options: options);
  try {
    callback(editor);
  } finally {
    editor.dispose();
    model.dispose();
    registration?.dispose();
    configurations.dispose();
  }
}

/// An editor that shows each line of [model] as it is.
class TestCodeEditor(
  final TextModel model,
  final ILanguageConfigurationService configurations, {
  EditorOptions? options,
}) implements ICommandEditor {
  @override
  final TestViewModel viewModel = TestViewModel(
    model,
    _computeOptions(options ?? EditorOptions()),
    configurations,
  )..cursors.hasFocus = true;

  void dispose() => viewModel.dispose();

  String get value => model.getValue();

  Position get position => selection.position;
  set position(Position position) => selection = .fromPositions(position);

  Selection get selection => viewModel.selections.first;
  set selection(Selection selection) => selections = [selection];

  List<Selection> get selections => viewModel.selections;
  set selections(List<Selection> selections) => viewModel.setCursorStates(
    'api',
    .notSet,
    PartialModelCursorState.fromSelections(selections),
  );

  @override
  void pushUndoStop() {
    if (viewModel.cursorConfig.readOnly) return;
    model.pushStackElement();
  }

  /// Who changed the text.
  final List<String> executed = [];

  @override
  void executeCommands(String source, List<ICommand?> commands) {
    executed.add(source);
    viewModel.executeCommands(commands, source);
  }

  /// Makes [edits], and gives the cursors [selections] if they are there.
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) {
    if (viewModel.cursorConfig.readOnly) return;
    viewModel.executeEdits(source, edits, (_) => selections);
  }

  final List<String> announced = [];

  @override
  void announce(String message) => announced.add(message);
}

ComputedEditorOptions _computeOptions(EditorOptions options) =>
    options.validate().compute(
      EnvironmentalOptions(
        outerWidth: 100,
        outerHeight: 100,
        fontInfo: createTestFontInfo(),
        emptySelectionClipboard: true,
      ),
    );

/// Stands for the view model until it is ported. Each line of the text is one
/// of the view.
class TestViewModel(
  @override final TextModel model,
  var ComputedEditorOptions _options,
  final ILanguageConfigurationService _configurations,
) extends Disposable implements ICursorViewModel, IViewModel {
  this {
    // Every change from here on concerns the cursors.
    model.registerViewModel(this);
    registerDisposable(toDisposable(() => model.unregisterViewModel(this)));
    registerDisposable(cursors);
    registerDisposable(_onEvent);
    registerDisposable(
      model.onDidChangeLanguage.listen((_) => _updateConfiguration()),
    );
    registerDisposable(
      model.onDidChangeLanguageConfiguration.listen(
        (_) => _updateConfiguration(),
      ),
    );
    registerDisposable(
      model.onDidChangeOptions.listen((event) {
        if (event.tabSize) _collect(cursors.onLineMappingChanged);
        _updateConfiguration();
      }),
    );
  }

  CursorConfiguration _createConfiguration() => CursorConfiguration(
    model.languageId,
    model.options,
    _options,
    _configurations,
  );

  @override
  late CursorConfiguration cursorConfig = _createConfiguration();

  void _updateConfiguration() =>
      cursors.updateConfiguration(cursorConfig = _createConfiguration());

  set options(EditorOptions options) {
    _options = _computeOptions(options);
    _updateConfiguration();
  }

  @override
  T getEditorOption<T>(EditorOption<T> option) => _options.get(option);

  @override
  late final ICoordinatesConverter coordinatesConverter =
      IdentityCoordinatesConverter(model);

  late final cursors = CursorsController(
    model,
    model,
    coordinatesConverter,
    cursorConfig,
  );

  // Events. All of a change are sent together at its end.

  ViewModelEventsCollector? _collector;

  /// What the view would have got.
  final List<ViewEvent> viewEvents = [];

  final _onEvent = Emitter<OutgoingViewModelEvent>();
  Event<OutgoingViewModelEvent> get onEvent => _onEvent.event;

  T _collect<T>(T Function(ViewModelEventsCollector events) callback) {
    if (_collector case final collector?) return callback(collector);
    final collector = _collector = ViewModelEventsCollector();
    try {
      return callback(collector);
    } finally {
      _collector = null;
      viewEvents.addAll(collector.viewEvents);
      collector.outgoingEvents.forEach(_onEvent.fire);
    }
  }

  void _edit(void Function(ViewModelEventsCollector events) callback) =>
      _collect(
        cursorConfig.readOnly
            ? (events) =>
                  events.emitOutgoingEvent(const ReadOnlyEditAttemptEvent())
            : callback,
      );

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) =>
      _collect((events) => cursors.onModelContentChanged(events, event));

  // The cursors.

  @override
  List<Selection> get selections => cursors.selections;

  Selection get selection => selections.first;

  @override
  List<CursorState> get cursorStates => cursors.cursorStates;

  @override
  CursorState get primaryCursorState => cursors.primaryCursorState;

  @override
  int get lastAddedCursorIndex => cursors.lastAddedCursorIndex;

  @override
  ColumnSelectData get cursorColumnSelectData => cursors.cursorColumnSelectData;
  @override
  set cursorColumnSelectData(ColumnSelectData data) =>
      cursors.cursorColumnSelectData = data;

  @override
  List<Range> get cursorAutoClosedCharacters => cursors.autoClosedCharacters;

  @override
  EditOperationType get prevEditOperationType => cursors.prevEditOperationType;
  @override
  set prevEditOperationType(EditOperationType type) =>
      cursors.prevEditOperationType = type;

  /// Who moved the cursors last, and why.
  (String, CursorChangeReason)? lastChange;

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) {
    lastChange = (source, reason);
    return _collect(
      (events) => cursors.setStates(events, source, reason, states),
    );
  }

  void setSelections(
    String source,
    List<Selection> selections, [
    CursorChangeReason reason = .notSet,
  ]) => _collect(
    (events) => cursors.setSelections(events, source, selections, reason),
  );

  void restoreSelections(List<Selection> selections) =>
      _collect((events) => cursors.restoreSelections(events, selections));

  void executeEdits(
    String source,
    List<SingleEditOperation> edits,
    CursorStateComputer cursorStateComputer, [
    TextModelEditSource? reason,
  ]) => _edit(
    (events) => cursors.executeEdits(
      events,
      source,
      edits,
      cursorStateComputer,
      reason ?? .unknown(name: source),
    ),
  );

  void startComposition() => _edit((_) => cursors.startComposition());

  void endComposition([String source = kKeyboardSource]) =>
      _edit((events) => cursors.endComposition(events, source));

  void type(String text, [String source = kProgramSource]) =>
      _edit((events) => cursors.type(events, text, source));

  void compositionType(
    String text, {
    int replacePrevCharCount = 0,
    int replaceNextCharCount = 0,
    int positionDelta = 0,
    String source = kKeyboardSource,
  }) => _edit(
    (events) => cursors.compositionType(
      events,
      text,
      source,
      replacePrevCharCount: replacePrevCharCount,
      replaceNextCharCount: replaceNextCharCount,
      positionDelta: positionDelta,
    ),
  );

  void paste(
    String text, {
    bool pasteOnNewLine = false,
    List<String>? multicursorText,
    bool isBlock = false,
    String source = kKeyboardSource,
  }) => _edit(
    (events) => cursors.paste(
      events,
      text,
      source,
      pasteOnNewLine: pasteOnNewLine,
      multicursorText: multicursorText,
      isBlock: isBlock,
    ),
  );

  void cut([String source = kKeyboardSource]) =>
      _edit((events) => cursors.cut(events, source));

  void executeCommand(ICommand command, [String source = kProgramSource]) =>
      _edit((events) => cursors.executeCommand(events, command, source));

  void executeCommands(
    List<ICommand?> commands, [
    String source = kProgramSource,
  ]) => _edit((events) => cursors.executeCommands(events, commands, source));

  // The view.

  @override
  Range completelyVisibleViewRange = const Range(1, 1, 1, 1);

  @override
  List<Range> hiddenAreas = [];

  /// The lines that go from right to left.
  Set<int> rtlLines = {};

  @override
  EditorTextDirection getTextDirection(int lineNumber) =>
      rtlLines.contains(lineNumber) ? .rtl : .ltr;

  /// What commands wanted to show.
  final List<Object> revealed = [];

  @override
  void revealPosition(Position position, {bool smooth = false}) =>
      revealed.add((position, smooth: smooth));

  @override
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) => revealed.add((
    'all',
    source,
    horizontally: horizontally,
    minimally: minimally,
  ));

  @override
  void revealTopMostCursor(String source) => revealed.add(('top', source));

  @override
  void revealBottomMostCursor(String source) =>
      revealed.add(('bottom', source));

  @override
  int get lineCount => model.lineCount;

  @override
  String getLineContent(int lineNumber) => model.getLineContent(lineNumber);

  @override
  int getLineMinColumn(int lineNumber) => model.getLineMinColumn(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => model.getLineMaxColumn(lineNumber);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      model.getLineFirstNonWhitespaceColumn(lineNumber);

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      model.getLineLastNonWhitespaceColumn(lineNumber);

  @override
  Position normalizePosition(Position position, PositionAffinity affinity) =>
      model.normalizePosition(position, affinity);

  @override
  int getLineIndentColumn(int lineNumber) =>
      model.getLineIndentColumn(lineNumber);
}
