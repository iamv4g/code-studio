import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/model/edit_stack.dart';

import '../scenario.dart';

/// Covers the elements of `editStack.ts` and their bytes, with models that
/// only write down what is undone and redone.
class EditStackScenario extends Scenario {
  const EditStackScenario();

  static const _paths = ['/a.txt', '/dir/b', '/dir/b', '/c//', '', '/é 😀'];

  static const _texts = [
    '',
    '',
    'a',
    'bc\n',
    '\r\n',
    'é😀',
    '\ud83d',
    '\ufeff',
  ];

  @override
  String get name => 'editStack';

  static List<List<int>>? _selections(Rng rng) => rng.below(3) == 0
      ? null
      : [
          for (var i = rng.below(3); i > 0; i--)
            [for (var j = 0; j < 4; j++) 1 + rng.below(1 << 20)],
        ];

  @override
  Object? generate(Rng rng) => {
    'paths': [
      for (var i = 1 + rng.below(3); i > 0; i--)
        _paths[rng.below(_paths.length)],
    ],
    'crlf': rng.below(2) == 0,
    'before': _selections(rng),
    'operations': [
      for (var i = 1 + rng.below(12); i > 0; i--)
        {
          'kind': rng.below(10),
          'single': rng.below(2) == 0,
          'model': rng.below(3),
          'after': _selections(rng),
          'crlf': rng.below(2) == 0,
          'version': rng.below(1 << 30),
          // Each is behind the one before it.
          'changes': [
            for (var j = rng.below(3); j > 0; j--)
              [
                rng.below(4),
                _texts[rng.below(_texts.length)],
                _texts[rng.below(_texts.length)],
              ],
          ],
        },
    ],
  };

  static List<Selection>? _toSelections(Object? selections) =>
      (selections as List<Object?>?)?.map((selection) {
        final [a, b, c, d] = (selection! as List<Object?>).cast<int>();
        return Selection(a, b, c, d);
      }).toList();

  static List<TextChange> _toChanges(Object? input) {
    final changes = <TextChange>[];
    var oldEnd = 0;
    var newEnd = 0;
    for (final change in input! as List<Object?>) {
      final [gap as int, oldText as String, newText as String] =
          change! as List<Object?>;
      changes.add(TextChange(oldEnd + gap, oldText, newEnd + gap, newText));
      oldEnd = changes.last.oldEnd;
      newEnd = changes.last.newEnd;
    }
    return changes;
  }

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final log = <Object?>[];
    final before = _toSelections(input['before']);
    final models = [
      for (final path in input['paths']! as List<Object?>)
        _Model(path! as String, log, isCrlf: input['crlf']! as bool),
    ];
    final singles = [
      for (final model in models)
        SingleModelEditStackElement('label', 'code', model, before),
    ];
    final multi = MultiModelEditStackElement('label', 'code', singles);

    for (final operation in input['operations']! as List<Object?>) {
      operation as Map<String, Object?>;
      final index = (operation['model']! as int) % models.length;
      final model = models[index];
      final element = operation['single']! as bool
          ? singles[index]
          : multi as EditStackElement;
      final data = SingleModelEditStackData.create(model, before)
        ..append(
          _toChanges(operation['changes']),
          afterEol: operation['crlf']! as bool ? .crlf : .lf,
          afterVersionId: operation['version']! as int,
          afterCursorState: _toSelections(operation['after']),
        );
      switch (operation['kind']! as int) {
        case 0:
          element.close();
        case 1:
          element.open();
        case 2:
          log.add(element.heapSize(model.uri));
        case 3:
          element.releaseModel(model.uri);
        case 4:
          element.setModel(model);
        case 5:
          _undoRedo(
            element is SingleModelEditStackElement ? element.undo : multi.undo,
            log,
          );
        case 6:
          _undoRedo(
            element is SingleModelEditStackElement ? element.redo : multi.redo,
            log,
          );
        default:
          log.add(element.canAppend(model));
          element.append(
            model,
            data.changes,
            afterEol: data.afterEol,
            afterVersionId: data.afterVersionId,
            afterCursorState: data.afterCursorState,
          );
      }
      log.add([
        '$element',
        [for (final uri in multi.missingModels) '$uri'],
        data.serialize(),
        _describe(.deserialize(data.serialize())),
      ]);
    }
    return log;
  }

  static void _undoRedo(void Function() body, List<Object?> log) {
    try {
      body();
    } on StateError catch (error) {
      log.add(error.message);
    }
  }

  static Object _describe(SingleModelEditStackData data) => [
    data.beforeVersionId,
    data.afterVersionId,
    data.beforeEol.index,
    data.afterEol.index,
    '${data.beforeCursorState}',
    '${data.afterCursorState}',
    data.changes.join(', '),
  ];
}

class _Model(
  String path,
  final List<Object?> _log, {
  required final bool isCrlf,
}) implements ITextModel {
  @override
  final ResourceUri uri = ResourceUri(scheme: 'test', path: path);

  @override
  int get alternativeVersionId => 1;

  @override
  EndOfLineSequence get endOfLineSequence => isCrlf ? .crlf : .lf;

  @override
  void applyUndo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  }) => _log.add([
    'undo $uri',
    changes.join(', '),
    eol.index,
    resultingAlternativeVersionId,
    '$resultingSelection',
  ]);

  @override
  void applyRedo(
    List<TextChange> changes,
    EndOfLineSequence eol,
    int resultingAlternativeVersionId,
    List<Selection>? resultingSelection, {
    required int fromAlternativeVersionId,
  }) => _log.add([
    'redo $uri',
    changes.join(', '),
    eol.index,
    resultingAlternativeVersionId,
    '$resultingSelection',
  ]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
