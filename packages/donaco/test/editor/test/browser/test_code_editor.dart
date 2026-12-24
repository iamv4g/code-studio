import 'package:collection/collection.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/editor_extensions.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart'
    as command_executor;
import 'package:donaco/src/editor/common/cursor/cursor_collection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_context.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/cursor_events.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';
import 'package:donaco/src/editor/common/languages/modes_registry.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model.dart';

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
    (options ?? EditorOptions()).validate().compute(
      EnvironmentalOptions(
        outerWidth: 100,
        outerHeight: 100,
        fontInfo: createTestFontInfo(),
        emptySelectionClipboard: true,
      ),
    ),
    configurations,
  );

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
    if (viewModel.cursorConfig.readOnly) return;
    viewModel.executeCommands(commands);
  }

  final List<String> announced = [];

  @override
  void announce(String message) => announced.add(message);
}

/// Stands for the view model and the controller of the cursors until they are
/// ported.
class TestViewModel(
  @override final TextModel model,
  final ComputedEditorOptions _options,
  ILanguageConfigurationService configurations,
) implements ICursorViewModel {
  @override
  final CursorConfiguration cursorConfig = CursorConfiguration(
    model.languageId,
    model.options,
    _options,
    configurations,
  );

  @override
  final ICoordinatesConverter coordinatesConverter =
      IdentityCoordinatesConverter(model);

  late final CursorCollection _cursors = CursorCollection(
    CursorContext(model, model, coordinatesConverter, cursorConfig),
  );

  /// What commands wanted to show.
  final List<Object> revealed = [];

  /// Who moved the cursors last, and why.
  (String, CursorChangeReason)? lastChange;

  @override
  T getEditorOption<T>(EditorOption<T> option) => _options.get(option);

  void dispose() => _cursors.dispose();

  @override
  List<Selection> get selections => _cursors.getSelections();

  @override
  List<CursorState> get cursorStates => _cursors.getAll();

  @override
  CursorState get primaryCursorState => _cursors.primaryCursor;

  @override
  int get lastAddedCursorIndex => _cursors.lastAddedCursorIndex;

  ColumnSelectData? _columnSelectData;

  @override
  ColumnSelectData get cursorColumnSelectData {
    final viewState = primaryCursorState.viewState;
    final start = viewState.selectionStart.startPosition;
    return _columnSelectData ??
        ColumnSelectData(
          isReal: false,
          fromViewLineNumber: start.lineNumber,
          fromViewVisualColumn: cursorConfig.visibleColumnFromColumn(
            this,
            start,
          ),
          toViewLineNumber: viewState.position.lineNumber,
          toViewVisualColumn: cursorConfig.visibleColumnFromColumn(
            this,
            viewState.position,
          ),
        );
  }

  @override
  set cursorColumnSelectData(ColumnSelectData data) => _columnSelectData = data;

  @override
  Range completelyVisibleViewRange = const Range(1, 1, 1, 1);

  @override
  List<Range> hiddenAreas = [];

  /// The lines that go from right to left.
  Set<int> rtlLines = {};

  @override
  EditorTextDirection getTextDirection(int lineNumber) =>
      rtlLines.contains(lineNumber) ? .rtl : .ltr;

  @override
  List<Range> cursorAutoClosedCharacters = [];

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) {
    lastChange = (source, reason);
    final before = cursorStates;
    _cursors
      ..setStates(states)
      ..normalize();
    _columnSelectData = null;
    return !const ListEquality<CursorState>().equals(before, cursorStates);
  }

  void executeCommands(List<ICommand?> commands) {
    _cursors
      ..stopTrackingSelections()
      ..ensureValidState();
    final result = command_executor.executeCommands(
      model,
      _cursors.getSelections(),
      commands,
    );
    if (result != null) {
      _cursors
        ..setSelections(result)
        ..normalize();
    }
    _cursors.startTrackingSelections();
  }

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
