import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor_collection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_context.dart';
import 'package:donaco/src/editor/common/cursor/cursor_move_commands.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/view_model.dart';

import '../cursor_setup.dart';
import '../scenario.dart';
import 'cursors.dart';

/// The commands of the scenario of this name, which need more of the view.
const List<EditorCommand<Object?>> scrollCommands = [
  CoreNavigationCommands.editorScroll,
  CoreNavigationCommands.scrollLineUp,
  CoreNavigationCommands.scrollPageUp,
  CoreNavigationCommands.scrollEditorTop,
  CoreNavigationCommands.scrollLineDown,
  CoreNavigationCommands.scrollPageDown,
  CoreNavigationCommands.scrollEditorBottom,
  CoreNavigationCommands.scrollLeft,
  CoreNavigationCommands.scrollRight,
  CoreNavigationCommands.revealLine,
];

/// Commands that are not in `coreCommands.ts`, but use the same operations.
final _others = <String, List<PartialCursorState> Function(_View view)>{
  'addCursorDown': (view) =>
      CursorMoveCommands(view)
          .addCursorDown(view.cursorStates, useLogicalLine: false),
  'addCursorDownInText': (view) =>
      CursorMoveCommands(view)
          .addCursorDown(view.cursorStates, useLogicalLine: true),
  'addCursorUp': (view) =>
      CursorMoveCommands(view)
          .addCursorUp(view.cursorStates, useLogicalLine: false),
  'addCursorUpInText': (view) =>
      CursorMoveCommands(view)
          .addCursorUp(view.cursorStates, useLogicalLine: true),
  'expandLineSelection': (view) => [
    for (final cursor in view.cursorStates)
      CursorMoveCommands(view).expandLineSelection(cursor),
  ],
};

final _ids = [
  for (final command in CoreNavigationCommands.all)
    if (!scrollCommands.contains(command)) command.id,
  ..._others.keys,
];

/// Covers `cursorMoveCommands.ts` and the commands of `coreCommands.ts` that
/// move the cursors and select, with the arguments that they get from the
/// settings and the mouse.
///
/// The view wraps lines, has folds, lines from right to left and places that
/// behave as injected text. What the cursors show is compared as the calls to
/// the view model.
class CursorCommandsScenario extends Scenario {
  const CursorCommandsScenario();

  @override
  String get name => 'cursorCommands';

  @override
  Object? generate(Rng rng) {
    final text = cursorText(rng, rng.below(3) == 0 ? 60 : 24);
    final lineCount = RegExp('\r\n|\r|\n').allMatches(text).length + 1;
    return {
      'text': text,
      'tabSize': 1 + rng.below(8),
      'sticky': rng.below(3) == 0,
      'merges': rng.below(6) > 0,
      'height': rng.below(200),
      // So wide that nothing is wrapped, or narrow
      'width': rng.below(3) == 0 ? 1000 : 1 + rng.below(12),
      'indent': rng.below(3),
      'injected': rng.below(4) == 0,
      // Every line, some or none
      'rtl': 1 + rng.below(rng.below(2) == 0 ? 3 : 100),
      'visible': [
        for (var i = 0; i < 3; i++) [rng.below(1 << 20), rng.below(6)],
      ],
      'folds': rng.below(3) == 0
          ? <Object?>[]
          : [
              for (
                var line = 1 + rng.below(4);
                line <= lineCount;
                line += 1 + rng.below(4)
              )
                [line, line = math.min(lineCount, line + rng.below(3))],
            ],
      'calls': [
        for (var i = 1 + rng.below(12); i > 0; i--)
          _call(rng, _ids[rng.below(_ids.length)]),
      ],
    };
  }

  static const _directions = [
    ...['left', 'right', 'up', 'down', 'up', 'down', 'up', 'down'],
    ...['prevBlankLine', 'nextBlankLine', 'wrappedLineStart', 'wrappedLineEnd'],
    'wrappedLineFirstNonWhitespaceCharacter',
    'wrappedLineLastNonWhitespaceCharacter',
    ...['wrappedLineColumnCenter', 'viewPortTop', 'viewPortCenter'],
    ...['viewPortBottom', 'viewPortIfOutside', 'nowhere', ''],
  ];

  static const _units = [
    ...['line', 'wrappedLine', 'character', 'halfLine', 'foldedLine'],
    ...['foldedLine', 'something', ''],
  ];

  Map<String, Object?> _call(Rng rng, String id) {
    // The general command has most of the operations.
    if (rng.below(4) == 0) id = 'cursorMove';
    Map<String, Object?> position() => {
      'lineNumber': rng.below(10),
      'column': rng.below(16),
    };
    return {
      'id': id,
      'args': switch (id) {
        'cursorMove' => {
          'to': _directions[rng.below(_directions.length)],
          if (rng.below(3) > 0) 'by': _units[rng.below(_units.length)],
          if (rng.below(2) == 0) 'value': rng.below(6) - 1,
          if (rng.below(2) == 0) 'select': rng.below(2) == 0,
          if (rng.below(4) == 0) 'noHistory': rng.below(2) == 0,
        },
        'cursorEnd' || 'cursorEndSelect' when rng.below(2) == 0 => {
          'sticky': rng.below(3) > 0,
        },
        'cursorPageUp' ||
        'cursorPageDown' ||
        'cursorPageUpSelect' ||
        'cursorPageDownSelect' when rng.below(3) == 0 => {
          'pageSize': rng.below(4),
        },
        'columnSelect' => {
          'position': position(),
          'viewPosition': position(),
          'mouseColumn': 1 + rng.below(24),
          'doColumnSelect': rng.below(2) == 0,
          'source': 'mouse',
        },
        'setSelection' => {
          'selection': {
            'selectionStartLineNumber': rng.below(10),
            'selectionStartColumn': rng.below(16),
            'positionLineNumber': rng.below(10),
            'positionColumn': rng.below(16),
          },
        },
        _ => {
          // Only the commands of the mouse read these.
          'position': position(),
          if (rng.below(2) == 0) 'viewPosition': position(),
          'revealType': rng.below(3),
          if (rng.below(3) == 0) 'wholeLine': rng.below(3) > 0,
          'source': 'mouse',
        },
      },
    };
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final configurations = Configurations(const LanguageConfiguration());
    final model = createModel(
      input['text']! as String,
      configurations,
      tabSize: input['tabSize']! as int,
    );
    final options = computeOptions({
      'stickyTabStops': input['sticky'],
      'multiCursorMergeOverlapping': input['merges'],
    }, height: (input['height']! as int).toDouble());
    final view = _View(
      model,
      input,
      options,
      CursorConfiguration('plaintext', model.options, options, configurations),
    );
    final editor = _Editor(view);
    final registry = EditorCommandRegistry(CoreNavigationCommands.all);
    try {
      return [
        for (final (i, call) in (input['calls']! as List<Object?>).indexed)
          _run(registry, editor, i, call! as Map<String, Object?>),
      ];
    } finally {
      view.dispose();
      model.dispose();
    }
  }

  Object? _run(
    EditorCommandRegistry registry,
    _Editor editor,
    int index,
    Map<String, Object?> call,
  ) {
    final view = editor.viewModel
      ..log = []
      ..visibleIndex = index;
    _touch(view.model);
    final id = call['id']! as String;
    final arguments = call['args'] as Map<String, Object?>?;
    if (_others[id] case final other?) {
      view.setCursorStates(kProgramSource, .notSet, other(view));
    } else {
      registry.execute(
        id,
        editor,
        arguments,
        arguments?['source'] as String? ?? kKeyboardSource,
      );
    }
    _touch(view.model);
    view.model.undo();
    final isStep = view.model.canUndo;
    if (isStep) view.model.undo();
    final data = view.cursorColumnSelectData;
    return [
      view.log,
      isStep,
      [
        for (final state in view.cursorStates)
          [describeState(state.modelState), describeState(state.viewState)],
      ],
      view.lastAddedCursorIndex,
      [
        data.isReal,
        data.fromViewLineNumber,
        data.fromViewVisualColumn,
        data.toViewLineNumber,
        data.toViewVisualColumn,
      ],
    ];
  }

  /// An edit that changes nothing, but can be undone.
  static void _touch(TextModel model) {
    final range = Range(1, 1, 1, model.getLineMaxColumn(1));
    model.pushEditOperations(null, [
      SingleEditOperation(range: range, text: model.getValueInRange(range)),
    ], null);
  }
}

class _Editor(@override final _View viewModel) implements ICommandEditor {
  @override
  void announce(String message) {}

  @override
  void pushUndoStop() {}

  @override
  void executeCommands(String source, List<ICommand?> commands) {}

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) => throw UnimplementedError();

  @override
  LanguageFeatures get languageFeatures => throw UnimplementedError();

  @override
  Object? getSetting(String name) => null;

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      throw UnimplementedError();

  @override
  IQuickInputService? get quickInput => null;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;
}

class _View(
  @override final TextModel model,
  final Map<String, Object?> _input,
  final ComputedEditorOptions _options,
  @override final CursorConfiguration cursorConfig,
) extends WrappedView implements ICursorViewModel {
  this
    : super(
        model,
        _input['width']! as int,
        _input['indent']! as int,
        hasInjectedText: _input['injected']! as bool,
      );

  late final CursorCollection _cursors = CursorCollection(
    CursorContext(model, this, this, cursorConfig),
  );

  @override
  bool get isDisposed => false;

  List<Object?> log = [];

  /// Which of the visible ranges of the input is there.
  int visibleIndex = 0;

  void dispose() => _cursors.dispose();

  @override
  ICoordinatesConverter get coordinatesConverter => this;

  @override
  T getEditorOption<T>(EditorOption<T> option) => _options.get(option);

  @override
  List<Selection> get selections => _cursors.getSelections();

  @override
  List<CursorState> get cursorStates => _cursors.getAll();

  @override
  CursorState get primaryCursorState => _cursors.primaryCursor;

  @override
  int get lastAddedCursorIndex => _cursors.lastAddedCursorIndex;

  ColumnSelectData? _columns;

  @override
  ColumnSelectData get cursorColumnSelectData {
    final viewState = primaryCursorState.viewState;
    final start = viewState.selectionStart.startPosition;
    final position = viewState.position;
    return _columns ??
        ColumnSelectData(
          isReal: false,
          fromViewLineNumber: start.lineNumber,
          fromViewVisualColumn: cursorConfig.visibleColumnFromColumn(
            this,
            start,
          ),
          toViewLineNumber: position.lineNumber,
          toViewVisualColumn: cursorConfig.visibleColumnFromColumn(
            this,
            position,
          ),
        );
  }

  @override
  set cursorColumnSelectData(ColumnSelectData data) => _columns = data;

  @override
  bool setCursorStates(
    String source,
    CursorChangeReason reason,
    List<PartialCursorState> states,
  ) {
    final before = cursorStates;
    _cursors
      ..setStates(states)
      ..normalize();
    _columns = null;
    log.add(['set', source, reason.index]);
    final after = cursorStates;
    return before.length != after.length ||
        before.indexed.any((entry) => entry.$2 != after[entry.$1]);
  }

  @override
  Range get completelyVisibleViewRange {
    final visible = _input['visible']! as List<Object?>;
    final [from, to] =
        (visible[visibleIndex % visible.length]! as List<Object?>).cast<int>();
    final start = 1 + from % lineCount;
    final end = math.min(lineCount, start + to);
    return Range(start, getLineMinColumn(start), end, getLineMaxColumn(end));
  }

  @override
  List<Range> get hiddenAreas => [
    for (final fold in _input['folds']! as List<Object?>)
      if (fold case [final int start, final int end]) Range(start, 1, end, 1),
  ];

  @override
  EditorTextDirection getTextDirection(int lineNumber) =>
      lineNumber % (_input['rtl']! as int) == 0 ? .rtl : .ltr;

  @override
  List<Range> get cursorAutoClosedCharacters => const [];

  @override
  EditOperationType prevEditOperationType = .other;

  @override
  void revealPosition(Position position, {bool smooth = false}) {}

  @override
  void revealAllCursors(
    String source, {
    required bool horizontally,
    bool minimally = false,
  }) => log.add(['all', source, horizontally, minimally]);

  @override
  void revealPrimaryCursor(String source, {required bool horizontally}) =>
      log.add(['primary', source, horizontally]);

  @override
  void revealTopMostCursor(String source) => log.add(['top', source]);

  @override
  void revealBottomMostCursor(String source) => log.add(['bottom', source]);

  // Only the commands that scroll need these. The scenario scrollCommands has
  // them, with a real view model.

  @override
  Never get viewLayout => throw UnsupportedError('It does not scroll');

  @override
  Never getCompletelyVisibleViewRangeAtScrollTop(num scrollTop) => viewLayout;

  @override
  Never getViewRangeWithCursorPadding(Range viewRange) => viewLayout;

  @override
  Never revealRange(
    String source,
    Range viewRange, {
    required VerticalRevealType verticalType,
    required bool horizontally,
  }) => viewLayout;
}
