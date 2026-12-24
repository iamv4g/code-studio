import 'dart:math' as math;

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor_atomic_move_operations.dart';
import 'package:donaco/src/editor/common/cursor/cursor_collection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_column_selection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_context.dart';
import 'package:donaco/src/editor/common/cursor/cursor_move_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';

import '../cursor_setup.dart';
import '../scenario.dart';

/// Pieces of text whose characters are more than one code unit, have no width,
/// go from right to left, or are typed with an input method.
const _texts = [
  ...['a', 'b', 'foo', ' ', '  ', '    ', '\t', '\t\t', '.', '('],
  ...['\n', '\n', '\n', '\n\n', '\n    ', '\n\t', '\n  \t'],
  ...['😀', '👨‍👩‍👧', '\ud83d', '\ude00', 'e\u0301', 'שלום', 'א', '中文'],
  ...['tiếng Việt', 'tie\u0302\u0301ng', 'ệ', '\u200b'],
];

String cursorText(Rng rng, int max) => [
  for (var i = rng.below(max + 1); i > 0; i--) _texts[rng.below(_texts.length)],
].join();

/// Covers `oneCursor.ts`, `cursorCollection.ts`, `cursorMoveOperations.ts`,
/// `cursorAtomicMoveOperations.ts`, `cursorColumnSelection.ts`,
/// `coordinatesConverter.ts` and the states of `cursorCommon.ts`: several
/// cursors that move, select and merge while the text changes, in a view that
/// shows the text as it is or wraps its lines.
class CursorsScenario extends Scenario {
  const CursorsScenario();

  @override
  String get name => 'cursors';

  /// The number of kinds of operations in [_Run.apply].
  static const _kinds = 24;

  @override
  Object? generate(Rng rng) => {
    'text': cursorText(rng, rng.below(3) == 0 ? 60 : 16),
    'tabSize': 1 + rng.below(8),
    'sticky': rng.below(3) == 0,
    'merges': rng.below(6) > 0,
    // Without a width the view shows the text as it is.
    'width': rng.below(3) == 0 ? 0 : 1 + rng.below(12),
    'indent': rng.below(3),
    'injected': rng.below(2) == 0,
    'height': rng.below(200),
    'operations': [
      for (var i = 1 + rng.below(14); i > 0; i--)
        {
          'kind': rng.below(_kinds),
          'flags': rng.below(64),
          'count': 1 + rng.below(rng.below(4) == 0 ? 12 : 3),
          // Selections near one offset, so that many touch or are equal
          'offsets': [
            for (
              var j = 2 * (1 + rng.below(rng.below(3) == 0 ? 14 : 4));
              j > 0;
              j--
            )
              rng.below(1 << 20),
          ],
          'near': rng.below(3) == 0 ? 0 : 1 + rng.below(8),
          'wild': [
            for (var j = 0; j < 12; j++)
              rng.below(8) == 0 ? rng.below(40) - 4 : 1 + rng.below(7),
          ],
          'text': cursorText(rng, 3),
        },
    ],
  };

  @override
  Object? run(Object? input) {
    final run = _Run(input! as Map<String, Object?>);
    try {
      return run.result();
    } finally {
      run.dispose();
    }
  }
}

List<Object?> describePosition(Position position) => [
  position.lineNumber,
  position.column,
];

List<Object?> describeRange(Range range) => [
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

List<Object?> describeSelection(Selection selection) => [
  selection.selectionStartLineNumber,
  selection.selectionStartColumn,
  selection.positionLineNumber,
  selection.positionColumn,
];

List<Object?> describeState(SingleCursorState state) => [
  ...describeRange(state.selectionStart),
  state.selectionStartKind.index,
  state.selectionStartLeftoverVisibleColumns,
  ...describePosition(state.position),
  state.leftoverVisibleColumns,
  ...describeSelection(state.selection),
  state.hasSelection,
];

class _Run(final Map<String, Object?> input) {
  final _configurations = Configurations(const LanguageConfiguration());
  late final TextModel _model = createModel(
    input['text']! as String,
    _configurations,
    tabSize: input['tabSize']! as int,
  );
  late final WrappedView? _wrapped = input['width'] == 0
      ? null
      : WrappedView(
          _model,
          input['width']! as int,
          input['indent']! as int,
          hasInjectedText: input['injected']! as bool,
        );
  late final ICursorSimpleModel _view = _wrapped ?? _model;
  late final ICoordinatesConverter _converter =
      _wrapped ?? IdentityCoordinatesConverter(_model);

  CursorConfiguration _createConfig({required bool sticky}) =>
      CursorConfiguration(
        'plaintext',
        _model.options,
        computeOptions({
          'stickyTabStops': sticky,
          'multiCursorMergeOverlapping': input['merges'],
        }, height: (input['height']! as int).toDouble()),
        _configurations,
      );

  late CursorConfiguration _config = _createConfig(
    sticky: input['sticky']! as bool,
  );

  CursorContext get _context =>
      CursorContext(_model, _view, _converter, _config);

  late final CursorCollection _cursors;

  this {
    // It has to be there before the first edit, to follow it.
    _cursors = CursorCollection(_context);
  }

  void dispose() => _model.dispose();

  List<Object?> result() {
    final log = [
      for (final operation in input['operations']! as List<Object?>)
        [apply(operation! as Map<String, Object?>), ..._state()],
    ];
    _cursors.dispose();
    return [...log, _trackedCount];
  }

  int get _trackedCount => _model.getAllDecorations().length;

  List<Object?> _state() => [
    _trackedCount,
    [
      for (final state in _cursors.getAll())
        [describeState(state.modelState), describeState(state.viewState)],
    ],
    _cursors.lastAddedCursorIndex,
    describePosition(_cursors.topMostViewPosition),
    describePosition(_cursors.bottomMostViewPosition),
    _cursors.getViewPositions().map(describePosition).toList(),
    _cursors.getSelections().map(describeSelection).toList(),
    _cursors.getViewSelections().map(describeSelection).toList(),
    describeState(_cursors.primaryCursor.modelState),
  ];

  /// Moves all cursors in the view or in the text.
  void _moveAll(
    bool inView,
    SingleCursorState Function(MoveOperations moves, SingleCursorState state)
    move,
  ) {
    final moves = MoveOperations(_config, inView ? _view : _model);
    _cursors.setStates([
      for (final state in _cursors.getAll())
        inView
            ? PartialViewCursorState(move(moves, state.viewState))
            : PartialModelCursorState(move(moves, state.modelState)),
    ]);
  }

  List<Selection> _selections(Map<String, Object?> operation) {
    final offsets = (operation['offsets']! as List<Object?>).cast<int>();
    final near = operation['near']! as int;
    final length = _model.getValueLength();
    final start = offsets.first % (length + 1);
    Position at(int i) => _model.getPositionAt(
      near == 0
          ? offsets[i] % (length + 1)
          : math.min(length, start + offsets[i] % near),
    );
    return [
      for (var i = 0; i < offsets.length; i += 2)
        Selection.fromPositions(
          at(i),
          offsets[i + 1] % 3 == 0 ? at(i) : at(i + 1),
        ),
    ];
  }

  Object? apply(Map<String, Object?> operation) {
    final flags = operation['flags']! as int;
    final select = flags & 1 != 0;
    final inView = flags & 2 != 0;
    final normalizes = flags & 4 != 0;
    final option = flags & 8 != 0;
    final count = operation['count']! as int;
    final wild = (operation['wild']! as List<Object?>).cast<int>();
    Object? result;
    switch (operation['kind']! as int) {
      case 0 || 1:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveLeft(state, count, inSelectionMode: select),
        );
      case 2 || 3:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveRight(state, count, inSelectionMode: select),
        );
      case 4:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveDown(state, count, inSelectionMode: select),
        );
      case 5:
        _moveAll(
          inView,
          (moves, state) => moves.moveUp(state, count, inSelectionMode: select),
        );
      case 6:
        _moveAll(inView, (moves, state) => moves.translateDown(state));
      case 7:
        _moveAll(inView, (moves, state) => moves.translateUp(state));
      case 8:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveToPrevBlankLine(state, inSelectionMode: select),
        );
      case 9:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveToNextBlankLine(state, inSelectionMode: select),
        );
      case 10:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveToBeginningOfLine(state, inSelectionMode: select),
        );
      case 11:
        _moveAll(
          inView,
          (moves, state) => moves.moveToEndOfLine(
            state,
            inSelectionMode: select,
            sticky: option,
          ),
        );
      case 12:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveToBeginningOfBuffer(state, inSelectionMode: select),
        );
      case 13:
        _moveAll(
          inView,
          (moves, state) =>
              moves.moveToEndOfBuffer(state, inSelectionMode: select),
        );
      case 14 || 15 || 16:
        _cursors.setSelections(_selections(operation));
      case 17:
        result = _selectColumns(wild, flags);
      case 18:
        final offsets = _selections(operation);
        _model.applyEdits([
          for (final range in _withoutOverlaps(offsets))
            SingleEditOperation(
              range: range,
              text: operation['text']! as String,
              forceMoveMarkers: option,
            ),
        ]);
        _wrapped?.update();
        final recovered = _cursors.readSelectionFromMarkers();
        result = recovered.map(describeSelection).toList();
        if (select) {
          _cursors.setSelections(recovered);
        } else {
          _cursors.ensureValidState();
        }
      case 19:
        _setWildStates(wild, flags);
      case 20:
        if (option) {
          _cursors.killSecondaryCursors();
        } else {
          _cursors
            ..stopTrackingSelections()
            ..ensureValidState();
          final whileStopped = _trackedCount;
          _cursors.startTrackingSelections();
          result = [
            whileStopped,
            ..._cursors.readSelectionFromMarkers().map(describeSelection),
          ];
        }
      case 21:
        final state = _cursors.primaryCursor;
        final position = (inView ? state.viewState : state.modelState).position;
        final target = MoveOperations(_config, inView ? _view : _model)
            .vertical(
              position,
              count - 1,
              position.lineNumber + wild.first - 4,
              allowMoveOnEdgeLine: select,
              normalizationAffinity: option
                  ? PositionAffinity.values[wild[1].abs() % 5]
                  : null,
            );
        result = [
          target.lineNumber,
          target.column,
          target.leftoverVisibleColumns,
        ];
      case 22:
        _config = _createConfig(sticky: option);
        _cursors.updateContext(_context);
      case 23:
        final model = inView ? _view : _model;
        final line = 1 + wild.first.abs() % model.lineCount;
        final text = model.getLineContent(line);
        result = [
          for (var column = 1; column <= model.getLineMaxColumn(line); column++)
            [
              if (column >= model.getLineMinColumn(line)) ...[
                describePosition(leftPosition(model, Position(line, column))),
                describePosition(rightPosition(model, Position(line, column))),
              ],
              for (final direction in AtomicTabMoveDirection.values)
                atomicTabPosition(
                      text,
                      column - 1,
                      _config.tabSize,
                      direction,
                    ) ??
                    -1,
            ],
        ];
    }
    if (normalizes) {
      _cursors.normalize();
    }
    return result;
  }

  /// Upstream refuses edits that overlap when the model has made them valid.
  List<Range> _withoutOverlaps(List<Selection> selections) {
    final ranges = <Range>[];
    for (final selection in selections) {
      final valid = _model.validateRange(selection);
      if (ranges.every(
        (range) =>
            range.endPosition.isBefore(valid.startPosition) ||
            valid.endPosition.isBefore(range.startPosition),
      )) {
        ranges.add(valid);
      }
    }
    return ranges;
  }

  Object? _selectColumns(List<int> wild, int flags) {
    final model = _view;
    int line(int i) => 1 + wild[i].abs() % model.lineCount;
    final columns = ColumnSelection(_config, model);
    var result = columns.columnSelect(
      fromLineNumber: line(0),
      fromVisibleColumn: wild[1].abs() - 1,
      toLineNumber: line(2),
      toVisibleColumn: flags & 8 != 0 ? wild[1].abs() - 1 : wild[3].abs() - 1,
    );
    final log = <Object?>[_describeColumns(result)];
    for (final direction in wild.skip(4).take(5)) {
      final data = ColumnSelectData(
        isReal: true,
        fromViewLineNumber: result.fromLineNumber,
        fromViewVisualColumn: result.fromVisualColumn,
        toViewLineNumber: result.toLineNumber,
        toViewVisualColumn: result.toVisualColumn,
      );
      result = switch (direction.abs() % 6) {
        0 => columns.columnSelectLeft(data),
        1 => columns.columnSelectRight(data),
        2 => columns.columnSelectUp(data, isPaged: false),
        3 => columns.columnSelectDown(data, isPaged: false),
        4 => columns.columnSelectUp(data, isPaged: true),
        _ => columns.columnSelectDown(data, isPaged: true),
      };
      log.add(_describeColumns(result));
    }
    _cursors.setStates(
      result.viewStates.map(PartialViewCursorState.new).toList(),
    );
    return log;
  }

  static Object? _describeColumns(ColumnSelectResult result) => [
    result.viewStates.map(describeState).toList(),
    result.reversed,
    result.fromLineNumber,
    result.fromVisualColumn,
    result.toLineNumber,
    result.toVisualColumn,
  ];

  /// Sets states that no operation gives, also outside of the text.
  void _setWildStates(List<int> wild, int flags) {
    SingleCursorState state(int i) => SingleCursorState(
      Range(wild[i], wild[i + 1], wild[i + 2], wild[i + 3]),
      SelectionStartKind.values[wild[i].abs() % 3],
      wild[i + 1].abs(),
      Position(wild[i + 4], wild[i + 5]),
      wild[i + 2].abs(),
    );
    // The view takes only lines that it has.
    SingleCursorState viewState(int i) {
      final line = 1 + wild[i].abs() % _view.lineCount;
      final other = 1 + wild[i + 2].abs() % _view.lineCount;
      return SingleCursorState(
        Range(line, wild[i + 1], other, wild[i + 3]),
        SelectionStartKind.values[wild[i].abs() % 3],
        wild[i + 1].abs(),
        Position(1 + wild[i + 4].abs() % _view.lineCount, wild[i + 5]),
        wild[i + 2].abs(),
      );
    }

    _cursors.setStates([
      switch (flags & 3) {
        0 => PartialModelCursorState(state(0)),
        1 => PartialViewCursorState(viewState(0)),
        _ => CursorState(state(0), viewState(0)),
      },
      if (flags & 8 != 0)
        flags & 16 != 0
            ? CursorState(state(6), viewState(6))
            : PartialViewCursorState(viewState(6)),
    ]);
  }
}
