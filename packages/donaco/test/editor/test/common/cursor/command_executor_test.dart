import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/commands/replace_command.dart';
import 'package:donaco/src/editor/common/cursor/command_executor.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/text_model_events.dart';
import 'package:donaco/src/editor/common/view_model.dart';
import 'package:test/test.dart';

import '../test_text_model.dart';

/// Does what its function says, and fails afterwards if it should.
class const _Command(
  final void Function(IEditOperationBuilder builder) edit, {
  final Selection Function(ICursorStateComputerData helper)? select,
  final bool fails = false,
}) implements ICommand {
  @override
  bool get insertsAutoWhitespace => false;

  @override
  void getEditOperations(ITextModel model, IEditOperationBuilder builder) {
    edit(builder);
    if (fails) throw StateError('test');
  }

  @override
  Selection computeCursorState(
    ITextModel model,
    ICursorStateComputerData helper,
  ) => select!(helper);
}

/// Keeps the selections that undo and redo give the cursors.
class _SelectionsOfHistory implements IViewModel {
  final selections = <List<Selection>?>[];

  @override
  void onDidChangeContentOrInjectedText(
    ModelContentOrInjectedTextChangedEvent event,
  ) {}

  @override
  void emitFollowedChanges() {}

  @override
  void emitContentChangeEvent(ModelContentOrInjectedTextChangedEvent event) {
    if (event
        case InternalModelContentChangeEvent(:final rawContentChangedEvent)
        when rawContentChangedEvent.isUndoing ||
            rawContentChangedEvent.isRedoing) {
      selections.add(rawContentChangedEvent.resultingSelection);
    }
  }
}

/// The indexes of [edits] that `_getLoserCursorMap` of upstream finds.
Set<int> _losersOfUpstream(List<Range> edits) {
  final losers = <int>{};
  final left = [...edits.indexed]
    ..sort((a, b) => Range.compareRangesUsingEnds(b.$2, a.$2));
  for (var i = 1; i < left.length;) {
    final (previousIndex, previous) = left[i - 1];
    final (index, range) = left[i];
    if (previous.startPosition.isBefore(range.endPosition)) {
      final loser = previousIndex > index ? previousIndex : index;
      losers.add(loser);
      left.removeWhere((it) => it.$1 == loser);
      i = 1;
    } else {
      i++;
    }
  }
  return losers;
}

/// Upstream tests the executor through the editor. These are the cases that
/// decide which command loses; the scenario `cursorDelete` has the others.
void main() {
  late TextModel model;

  setUp(() {
    model = createTextModel('one two three');
    addTearDown(() {
      // Nothing stays tracked.
      expect(model.getAllDecorations(), isEmpty);
      model.dispose();
    });
  });

  List<Selection> cursors(List<int> columns) => [
    for (final column in columns) Selection(1, column, 1, column),
  ];

  test('a cursor that is skipped stays in its place', () {
    const selections = [
      Selection(1, 1, 1, 4),
      Selection(1, 5, 1, 5),
      Selection(1, 14, 1, 9),
    ];
    List<Selection>? run(List<ICommand?> commands) =>
        executeCommands(model, selections, commands);

    const replace = ReplaceCommand(Range(1, 1, 1, 4), 'eleven');
    expect(
      run([replace, for (final it in selections.skip(1)) SkipCommand(it)]),
      const [
        Selection(1, 7, 1, 7),
        Selection(1, 8, 1, 8),
        Selection(1, 17, 1, 12),
      ],
    );
    model.undo();
    // Without a command it has the numbers from before, as upstream.
    expect(run([replace, null, null]), [
      const Selection(1, 7, 1, 7),
      ...selections.skip(1),
    ]);
    model.undo();
    expect(run([for (final it in selections) SkipCommand(it)]), isNull);
    expect(model.getValue(), 'one two three');
  });

  test('a command that overlaps itself leaves the others alone', () {
    // Upstream asks for a first edit too, although there is none left.
    expect(
      executeCommands(model, cursors([1, 1]), [
        null,
        _Command(
          (builder) => builder
            ..addTrackedEditOperation(const Range(1, 1, 1, 4), 'x')
            ..addTrackedEditOperation(const Range(1, 2, 1, 5), 'y'),
        ),
      ]),
      cursors([1]),
    );
    expect(model.getValue(), 'one two three');
  });

  test('every one of many cursors moves with its edit', () {
    // From 1000 edits on the model makes one of them if nobody tracks them.
    const count = 1200;
    model.setValue('\n' * (count - 1));
    expect(
      executeCommands(
        model,
        [for (var i = 1; i <= count; i++) Selection(i, 1, i, 1)],
        [
          for (var i = 1; i <= count; i++)
            ReplaceCommand(Range(i, 1, i, 1), 'x'),
        ],
      ),
      [for (var i = 1; i <= count; i++) Selection(i, 2, i, 2)],
    );
  });

  test('the model joins many edits only if no command follows its own', () {
    const count = 1200;
    for (final isTracked in [false, true]) {
      model.setValue('\n' * (count - 1));
      late int changes;
      final listener = model.onDidChangeContent.listen(
        (event) => changes = event.changes.length,
      );
      executeCommands(model, cursors([1]), [
        _Command((builder) {
          final add = isTracked
              ? builder.addTrackedEditOperation
              : builder.addEditOperation;
          for (var i = 1; i <= count; i++) {
            add(Range(i, 1, i, 1), 'x');
          }
        }, select: (_) => const Selection(1, 1, 1, 1)),
      ]);
      listener.dispose();
      expect(model.getValue(), List.filled(count, 'x').join('\n'));
      expect(changes, isTracked ? count : 1);
    }
  });

  test('the model learns why it is edited', () {
    final reasons = <TextModelEditSource>[];
    final listener = model.onDidChangeContent.listen(
      (event) => reasons.addAll(event.detailedReasons),
    );
    addTearDown(listener.dispose);
    const commands = [ReplaceCommand(Range(1, 1, 1, 1), 'x')];
    executeCommands(model, cursors([1]), commands);
    executeCommands(model, cursors([1]), commands, reason: .setValue);
    expect(reasons, [
      isA<TextModelEditSource>().having(
        (reason) => '$reason',
        'text',
        '${TextModelEditSource.unknown(name: 'executeCommands')}',
      ),
      same(TextModelEditSource.setValue),
    ]);
  });

  test('nothing to do', () {
    expect(executeCommands(model, cursors([1]), [null]), isNull);
    expect(
      executeCommands(model, cursors([1]), const [
        ReplaceCommand(Range(1, 1, 1, 1), ''),
      ]),
      isNull,
    );
    expect(model.canUndo, isFalse);
  });

  test('a cursor without a command keeps its place', () {
    final result = executeCommands(model, cursors([1, 5]), const [
      null,
      ReplaceCommand(Range(1, 5, 1, 8), '2'),
    ]);
    expect(model.getValue(), 'one 2 three');
    expect(result, cursors([1, 6]));
  });

  test('cursors behind the last command keep their place', () {
    final result = executeCommands(model, cursors([1, 5, 9]), const [
      ReplaceCommand(Range(1, 1, 1, 4), '1'),
    ]);
    expect(model.getValue(), '1 two three');
    expect(result, cursors([2, 5, 9]));
  });

  test('of overlapping commands the first one wins', () {
    final result = executeCommands(model, cursors([1, 3, 9]), const [
      ReplaceCommand(Range(1, 1, 1, 5), 'A'),
      ReplaceCommand(Range(1, 3, 1, 10), 'B'),
      ReplaceCommand(Range(1, 9, 1, 14), 'C'),
    ]);
    // The second loses against the first, and the third does not touch that.
    // But the third met the second before and lost.
    expect(model.getValue(), 'Atwo three');
    expect(result, cursors([2]));
  });

  test('any three edits have the losers that upstream finds', () {
    model.setValue('one\ntwo');
    const places = [
      Position(1, 1),
      Position(1, 2),
      Position(1, 4),
      Position(2, 1),
      Position(2, 3),
    ];
    final ranges = [
      for (final (i, start) in places.indexed)
        for (final end in places.skip(i)) Range.fromPositions(start, end),
    ];
    for (final a in ranges) {
      for (final b in ranges) {
        for (final c in ranges) {
          final edits = [a, b, c];
          final losers = _losersOfUpstream(edits);
          final result = executeCommands(model, cursors([1, 1, 1]), [
            for (final (i, range) in edits.indexed)
              _Command(
                (builder) => builder.addEditOperation(range, 'x'),
                select: (_) => Selection(1, 1, 1, i + 1),
              ),
          ]);
          expect(result?.map((it) => it.positionColumn - 1), [
            for (var i = 0; i < 3; i++)
              if (!losers.contains(i)) i,
          ], reason: '$edits');
          model.undo();
        }
      }
    }
  });

  test('redo does not bring back the cursor of a command that lost', () {
    final history = _SelectionsOfHistory();
    model.registerViewModel(history);
    addTearDown(() => model.unregisterViewModel(history));
    final before = cursors([1, 3, 14]);
    final after = executeCommands(model, before, const [
      ReplaceCommand(Range(1, 1, 1, 5), 'A'),
      ReplaceCommand(Range(1, 3, 1, 6), 'B'),
      null,
    ]);
    expect(after, cursors([2, 14]));
    model
      ..undo()
      ..redo();
    expect(history.selections, [before, after]);
  });

  test('all edits of a command go away with one that overlaps', () {
    final result = executeCommands(model, cursors([5, 1]), [
      const ReplaceCommand(Range(1, 5, 1, 8), '2'),
      _Command((builder) {
        builder
          ..addEditOperation(const Range(1, 1, 1, 4), '1')
          ..addEditOperation(const Range(1, 6, 1, 7), 'x')
          ..addEditOperation(const Range(1, 9, 1, 14), '3');
      }),
    ]);
    expect(model.getValue(), 'one 2 three');
    expect(result, cursors([6]));
  });

  test('a command that overlaps itself is ignored', () {
    void overlap(IEditOperationBuilder builder) => builder
      ..addEditOperation(const Range(1, 1, 1, 4), '1')
      ..addEditOperation(const Range(1, 2, 1, 5), '2');
    expect(executeCommands(model, cursors([1]), [_Command(overlap)]), isNull);
    expect(model.getValue(), 'one two three');

    final result = executeCommands(model, cursors([14, 1]), [
      const ReplaceCommand(Range(1, 14, 1, 14), '!'),
      _Command(overlap),
    ]);
    expect(model.getValue(), 'one two three!');
    expect(result, cursors([15]));
  });

  test('a command that fails does nothing', () {
    final errors = <Object>[];
    final previous = errorHandler.unexpectedErrorHandler;
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);

    final result = executeCommands(model, cursors([1, 14]), [
      _Command(fails: true, (builder) {
        builder
          ..addEditOperation(const Range(1, 1, 1, 4), '')
          ..trackSelection(const Selection(1, 1, 1, 2));
      }),
      const ReplaceCommand(Range(1, 14, 1, 14), '!'),
    ]);
    expect(errors, [isStateError]);
    expect(model.getValue(), 'one two three!');
    expect(result, cursors([1, 15]));
  });

  test('the cursors stay if a command does not know where its own goes', () {
    final errors = <Object>[];
    final previous = errorHandler.unexpectedErrorHandler;
    addTearDown(() => errorHandler.unexpectedErrorHandler = previous);
    errorHandler.unexpectedErrorHandler = (error, _) => errors.add(error);

    final result = executeCommands(model, cursors([1, 3, 14]), [
      _Command(
        (builder) => builder.addEditOperation(const Range(1, 1, 1, 5), 'A'),
        select: (_) => throw StateError('test'),
      ),
      const ReplaceCommand(Range(1, 3, 1, 6), 'B'),
      null,
    ]);
    expect(errors, [isStateError]);
    expect(model.getValue(), 'Atwo three');
    expect(result, cursors([1, 14]));
  });

  test(
    'a selection that is kept stays before text at the end unless forced',
    () {
      for (final (forceMoveMarkers, expected) in [(null, 4), (true, 5)]) {
        model.setValue('one');
        const range = Range(1, 4, 1, 4);
        const selection = Selection(1, 4, 1, 4);
        expect(
          executeCommands(model, cursors([4]), [
            forceMoveMarkers == null
                ? ReplaceCommandThatPreservesSelection(range, 'x', selection)
                : ReplaceCommandThatPreservesSelection(
                    range,
                    'x',
                    selection,
                    forceMoveMarkers: forceMoveMarkers,
                  ),
          ]),
          cursors([expected]),
        );
      }
    },
  );

  test('a tracked selection moves with the edits', () {
    // At the end of the line an empty selection stays behind its character,
    // elsewhere before the next one, unless the command decides.
    for (final (column, trackPrevious, text, expected) in [
      (4, null, 'one', 4),
      (4, true, 'one', 4),
      (4, false, 'one', 5),
      (4, null, 'one two', 5),
      (4, true, 'one two', 4),
      (4, false, 'one two', 5),
    ]) {
      final model = createTextModel(text);
      addTearDown(model.dispose);
      late String id;
      final result = executeCommands(model, cursors([column]), [
        _Command((builder) {
          id = builder.trackSelection(
            Selection(1, column, 1, column),
            trackPreviousOnEmpty: trackPrevious,
          );
          builder.addEditOperation(Range(1, column, 1, column), '-');
        }, select: (helper) => helper.getTrackedSelection(id)),
      ]);
      expect(result, cursors([expected]), reason: '$trackPrevious $text');
    }
  });

  test('a command gets its own inverse edits in its order', () {
    late List<Range> inverse;
    executeCommands(model, cursors([1, 9]), [
      _Command(
        (builder) => builder
          ..addTrackedEditOperation(const Range(1, 5, 1, 8), '2')
          ..addTrackedEditOperation(const Range(1, 1, 1, 4), null),
        select: (helper) {
          inverse = [
            for (final edit in helper.inverseEditOperations) edit.range,
          ];
          return const Selection(1, 1, 1, 1);
        },
      ),
      const ReplaceCommand(Range(1, 9, 1, 14), '3'),
    ]);
    expect(model.getValue(), ' 2 3');
    expect(inverse, const [Range(1, 2, 1, 3), Range(1, 1, 1, 1)]);
  });
}
