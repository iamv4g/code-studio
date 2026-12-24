import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor_collection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_column_selection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_context.dart';
import 'package:donaco/src/editor/common/cursor/cursor_move_operations.dart';
import 'package:donaco/src/editor/common/cursor/cursor_word_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';

import 'measure.dart';

/// The same work as in `cursor.ts`: what the keys do that move and select, in a
/// view that shows the text as it is.
void main() {
  final options = computeOptions({'multiCursorLimit': 5});
  var read = 0;
  measure('read 4 options', 4, (_) {
    read += options.get(.multiCursorLimit);
    read += options.get(.readOnly) ? 1 : 0;
    read += options.get(.wordSeparators).length;
    read += options.get(.fontInfo).lineHeight;
  });
  keep(read);
  for (final lines in [2000, 100000]) {
    for (final count in [1, 1000]) {
      _measure(lines, count);
    }
  }
}

void _measure(int lines, int count) {
  final configurations = Configurations(const LanguageConfiguration());
  final model = createModel(
    [
      for (var i = 0; i < lines; i++)
        i % 10 == 0
            ? '  // Tính tổng các giá trị ở đây, dòng $i'
            : '  const value$i = compute(${i * 7919 % 10007}, "text");',
    ].join('\n'),
    configurations,
  );
  final config = CursorConfiguration(
    'plaintext',
    model.options,
    computeOptions(const {}),
    configurations,
  );
  final cursors = CursorCollection(
    CursorContext(model, model, IdentityCoordinatesConverter(model), config),
  );
  final moves = MoveOperations(config, model);
  final columns = ColumnSelection(config, model);
  final step = lines ~/ (count + 1);
  final start = [
    for (var i = 1; i <= count; i++)
      Selection(i * step + 1, 10, i * step + 1, 10),
  ];
  final name = '$lines lines and $count cursors: ';

  void moveAll(SingleCursorState Function(SingleCursorState state) move) {
    cursors
      ..setStates([
        for (final state in cursors.getAll())
          PartialViewCursorState(move(state.viewState)),
      ])
      ..normalize();
  }

  // Each of these ends where it started.
  cursors.setSelections(start);
  measure('${name}right and left', 2 * count, (_) {
    moveAll((state) => moves.moveRight(state, 1, inSelectionMode: false));
    moveAll((state) => moves.moveLeft(state, 1, inSelectionMode: false));
  });
  measure('${name}select right and left', 2 * count, (_) {
    moveAll((state) => moves.moveRight(state, 1, inSelectionMode: true));
    moveAll((state) => moves.moveLeft(state, 1, inSelectionMode: true));
  });
  measure('${name}down and up', 2 * count, (_) {
    moveAll((state) => moves.moveDown(state, 1, inSelectionMode: false));
    moveAll((state) => moves.moveUp(state, 1, inSelectionMode: false));
  });
  void moveByWord(
    Position Function(WordOperations words, Position position) to,
  ) {
    final words = WordOperations(
      .forSeparators(config.wordSeparators, config.wordSegmenterLocales),
      model,
    );
    cursors
      ..setStates([
        for (final state in cursors.getAll())
          PartialModelCursorState.fromSelection(
            Selection.fromPositions(to(words, state.modelState.position)),
          ),
      ])
      ..normalize();
  }

  // Ends where the first one ends.
  measure('${name}a word right and left', 2 * count, (_) {
    moveByWord((words, position) => words.moveWordRight(position, .wordEnd));
    moveByWord(
      (words, position) => words.moveWordLeft(
        position,
        .wordStartFast,
        hasMulticursor: count > 1,
      ),
    );
  });
  check(
    '${name}cursors',
    cursors.getSelections().fold<int>(
      0,
      (sum, s) => sum * 31 % 1000003 + s.startColumn,
    ),
  );
  if (count > 1) {
    final doubled = [...start, ...start];
    measure('${name}set and merge as many equal ones', count, (_) {
      cursors
        ..setSelections(doubled)
        ..normalize();
    });
    check('${name}merged', cursors.getSelections().length);
    var selected = 0;
    measure('${name}select columns in as many lines', count, (_) {
      selected += columns
          .columnSelect(
            fromLineNumber: 1,
            fromVisibleColumn: 4,
            toLineNumber: count,
            toVisibleColumn: 20,
          )
          .viewStates
          .length;
    });
    keep(selected);
  }
  cursors.dispose();
  model.dispose();
}
