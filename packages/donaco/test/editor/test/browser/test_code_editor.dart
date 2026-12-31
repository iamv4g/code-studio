import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_event_handler.dart';
import 'package:donaco/src/editor/common/view_events.dart';
import 'package:donaco/src/editor/common/view_model/monospace_line_breaks_computer.dart';
import 'package:donaco/src/editor/common/view_model/view_model_impl.dart';

import '../../../platform/theme/test/common/test_theme_service.dart';
import '../common/modes/test_language_configuration_service.dart';
import '../common/test_text_model.dart';
import 'config/test_configuration.dart';
import 'view_model/test_view_model.dart';

/// Runs [callback] with an editor on [text], which it disposes of.
/// [configuration] is that of its language.
void withTestCodeEditor(
  String text,
  void Function(TestCodeEditor editor) callback, {
  EditorOptions? options,
  String languageId = kPlaintextLanguageId,
  LanguageConfiguration? configuration,
}) {
  final configurations = TestLanguageConfigurationService();
  final registration = configuration == null
      ? null
      : configurations.register(languageId, configuration);
  final model = createTextModel(
    text,
    languageId: languageId,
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

/// An editor without a view.
class TestCodeEditor(
  final TextModel model,
  final ILanguageConfigurationService configurations, {
  EditorOptions? options,
}) implements ICommandEditor {
  final configuration = TestConfiguration(options ?? EditorOptions());
  final _themeService = TestThemeService();

  @override
  late final TestViewModel viewModel = TestViewModel(
    model: model,
    configuration: configuration,
    languageConfigurationService: configurations,
    themeService: _themeService,
  )..hasFocus = true;

  void dispose() {
    viewModel.dispose();
    configuration.dispose();
    _themeService.dispose();
  }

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

  /// The settings of the application.
  final Map<String, Object?> settings = {};

  @override
  final languageFeatures = LanguageFeatures();

  @override
  Object? getSetting(String name) => settings[name];

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) {
    if (viewModel.cursorConfig.readOnly) return;
    executed.add(source);
    viewModel.executeEdits(source, edits, (_) => selections);
  }

  final List<String> announced = [];

  @override
  void announce(String message) => announced.add(message);

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      throw UnimplementedError();

  @override
  IQuickInputService? quickInput;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;
}

/// A view model that notes what it is asked for, and whose view can be said to
/// show something else.
class TestViewModel({
  required super.model,
  required TestConfiguration configuration,
  required super.languageConfigurationService,
  required super.themeService,
}) extends ViewModel {
  /// How often a text was made in its colors.
  int htmlCount = 0;

  @override
  ({String mode, String Function() toHtml})? getRichTextToCopy(
    List<Range> modelRanges, {
    required bool emptySelectionClipboard,
  }) => switch (super.getRichTextToCopy(
    modelRanges,
    emptySelectionClipboard: emptySelectionClipboard,
  )) {
    (:final mode, :final toHtml) => (
      mode: mode,
      toHtml: () {
        htmlCount++;
        return toHtml();
      },
    ),
    null => null,
  };

  this
    : super(
        editorId: 1,
        configuration: configuration,
        advancedLineBreaksComputerFactory:
            MonospaceLineBreaksComputerFactory.fromOptions(
              configuration.options,
            ),
        simpleLineBreaksComputerFactory:
            MonospaceLineBreaksComputerFactory.fromOptions(
              configuration.options,
            ),
        scheduleAtNextAnimationFrame: (_) => throw UnimplementedError(),
        attachedView: const NoAttachedView(),
      ) {
    addViewEventHandler(_handler);
  }

  late final _handler = _ViewEvents();

  /// What the view has got.
  List<ViewEvent> get viewEvents => _handler.events;

  @override
  void dispose() {
    _handler.dispose();
    super.dispose();
  }

  /// Who moved the cursors last, and why.
  (String, CursorChangeReason)? lastChange;

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) {
    lastChange = (source, reason);
    return super.setCursorStates(source, reason, states);
  }

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits,
    CursorStateComputer cursorStateComputer, [
    TextModelEditSource? reason,
  ]) => super.executeEdits(
    source,
    edits,
    cursorStateComputer,
    reason ?? .unknown(name: source),
  );

  @override
  void type(String text, [String source = kProgramSource]) =>
      super.type(text, source);

  @override
  void cut([String source = kKeyboardSource]) => super.cut(source);

  @override
  void endComposition([String source = kKeyboardSource]) =>
      super.endComposition(source);

  @override
  void compositionType(
    String text, {
    int replacePrevCharCount = 0,
    int replaceNextCharCount = 0,
    int positionDelta = 0,
    ReplacedText? replaced,
    String source = kKeyboardSource,
  }) => super.compositionType(
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
    replaced: replaced,
    source: source,
  );

  @override
  void paste(
    String text, {
    bool pasteOnNewLine = false,
    List<String>? multicursorText,
    bool isBlock = false,
    String source = kKeyboardSource,
  }) => super.paste(
    text,
    pasteOnNewLine: pasteOnNewLine,
    multicursorText: multicursorText,
    isBlock: isBlock,
    source: source,
  );

  @override
  void executeCommand(ICommand command, [String source = kProgramSource]) =>
      super.executeCommand(command, source);

  @override
  void executeCommands(
    List<ICommand?> commands, [
    String source = kProgramSource,
  ]) => super.executeCommands(commands, source);

  /// What is visible, if it is not what the layout says.
  Range? visibleViewRange;

  @override
  Range get completelyVisibleViewRange =>
      visibleViewRange ?? super.completelyVisibleViewRange;

  /// The lines that go from right to left.
  Set<int> rtlLines = {};

  @override
  EditorTextDirection getTextDirection(int lineNumber) =>
      rtlLines.contains(lineNumber) ? .rtl : super.getTextDirection(lineNumber);

  /// What commands wanted to show.
  final List<Object> revealed = [];

  /// The ranges of the view that commands wanted to show, also by one of the others.
  final List<Object> revealedRanges = [];

  @override
  void revealPosition(Position position, {bool smooth = true}) {
    revealed.add((position, smooth: smooth));
    super.revealPosition(position, smooth: smooth);
  }

  @override
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) {
    revealed.add((
      'all',
      source,
      horizontally: horizontally,
      minimally: minimally,
    ));
    super.revealAllCursors(
      source,
      horizontally: horizontally,
      minimally: minimally,
    );
  }

  @override
  void revealRange(
    String source,
    Range viewRange, {
    VerticalRevealType verticalType = .simple,
    bool horizontally = true,
    ScrollType scrollType = .smooth,
  }) {
    revealedRanges.add((
      viewRange,
      source,
      verticalType: verticalType,
      horizontally: horizontally,
    ));
    super.revealRange(
      source,
      viewRange,
      verticalType: verticalType,
      horizontally: horizontally,
      scrollType: scrollType,
    );
  }

  @override
  void revealTopMostCursor(String source) {
    revealed.add(('top', source));
    super.revealTopMostCursor(source);
  }

  @override
  void revealBottomMostCursor(String source) {
    revealed.add(('bottom', source));
    super.revealBottomMostCursor(source);
  }
}

class _ViewEvents() extends ViewEventHandler {
  final List<ViewEvent> events = [];

  @override
  void handleEvents(List<ViewEvent> events) => this.events.addAll(events);
}
