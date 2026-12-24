import 'dart:typed_data';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/config/editor_options.dart';
import 'package:donaco/src/editor/common/coordinates_converter.dart';
import 'package:donaco/src/editor/common/cursor/cursor_collection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_column_selection.dart';
import 'package:donaco/src/editor/common/cursor/cursor_context.dart';
import 'package:donaco/src/editor/common/cursor/cursor_move_operations.dart';
import 'package:donaco/src/editor/common/cursor_common.dart';
import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/input_mode.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../core/test_language_id_codec.dart';
import '../modes/test_language_configuration_service.dart';
import '../test_font_info.dart';
import '../test_text_model.dart';

/// Upstream tests the cursors only through the editor. These are the cases that
/// decide which cursor stays and where it goes; the scenario `cursors` of the
/// comparison with upstream has the others.
void main() {
  late TextModel model;
  late CursorConfiguration config;
  late CursorCollection cursors;

  ComputedEditorOptions compute(EditorOptions options, {int lineHeight = 19}) =>
      options.validate().compute(
        EnvironmentalOptions(
          outerWidth: 100,
          outerHeight: 100,
          fontInfo: createTestFontInfo(lineHeight: lineHeight),
          emptySelectionClipboard: true,
        ),
      );

  void create(
    String text, {
    EditorOptions? options,
    int tabSize = 4,
    int lineHeight = 19,
  }) {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    model = createTextModel(
      text,
      languageConfigurationService: configurations,
      tabSize: tabSize,
      detectIndentation: false,
    );
    addTearDown(model.dispose);
    config = CursorConfiguration(
      model.languageId,
      model.options,
      compute(options ?? EditorOptions(), lineHeight: lineHeight),
      configurations,
    );
    cursors = CursorCollection(
      CursorContext(model, model, IdentityCoordinatesConverter(model), config),
    );
    addTearDown(() => cursors.dispose());
  }

  void moveAll(
    SingleCursorState Function(MoveOperations moves, SingleCursorState state)
    move,
  ) {
    final moves = MoveOperations(config, model);
    cursors.setStates([
      for (final state in cursors.getAll())
        PartialModelCursorState(move(moves, state.modelState)),
    ]);
  }

  /// The cursors after [selections] were merged.
  List<Selection> merge(List<Selection> selections) {
    cursors
      ..killSecondaryCursors()
      ..setSelections(selections)
      ..normalize();
    return cursors.getSelections();
  }

  group('merging', () {
    setUp(() => create('0123456789\n0123456789\n0123456789'));

    test('keeps the cursor that is first in the list', () {
      expect(
        merge(const [
          Selection(2, 5, 2, 5),
          Selection(1, 3, 1, 3),
          Selection(2, 5, 2, 5),
          Selection(1, 3, 1, 3),
        ]),
        const [Selection(2, 5, 2, 5), Selection(1, 3, 1, 3)],
      );
    });

    test(
      'joins what overlaps, and what touches a cursor without a selection',
      () {
        expect(
          merge(const [Selection(1, 1, 1, 4), Selection(1, 3, 1, 6)]),
          const [Selection(1, 1, 1, 6)],
        );
        expect(
          merge(const [Selection(1, 1, 1, 4), Selection(1, 4, 1, 6)]),
          const [Selection(1, 1, 1, 4), Selection(1, 4, 1, 6)],
        );
        expect(
          merge(const [Selection(1, 1, 1, 4), Selection(1, 4, 1, 4)]),
          const [Selection(1, 1, 1, 4)],
        );
        expect(
          merge(const [Selection(1, 4, 1, 4), Selection(1, 4, 1, 6)]),
          const [Selection(1, 4, 1, 6)],
        );
      },
    );

    test('goes on with what it joined', () {
      expect(
        merge(const [
          Selection(1, 9, 1, 11),
          Selection(1, 7, 1, 10),
          Selection(1, 1, 1, 4),
          Selection(1, 3, 1, 8),
          Selection(3, 1, 3, 2),
        ]),
        const [Selection(1, 1, 1, 11), Selection(3, 1, 3, 2)],
      );
    });

    test('takes the direction of the cursor that was added last', () {
      expect(
        merge(const [Selection(1, 1, 1, 5), Selection(1, 8, 1, 3)]),
        const [Selection(1, 8, 1, 1)],
      );
      expect(cursors.lastAddedCursorIndex, 0);
      expect(
        merge(const [
          Selection(1, 1, 1, 5),
          Selection(1, 8, 1, 3),
          Selection(2, 1, 2, 1),
        ]),
        const [Selection(1, 1, 1, 8), Selection(2, 1, 2, 1)],
      );
      expect(cursors.lastAddedCursorIndex, 1);
    });

    test('the cursor before an equal one becomes the last', () {
      merge(const [
        Selection(1, 1, 1, 1),
        Selection(2, 1, 2, 1),
        Selection(3, 1, 3, 1),
        Selection(1, 1, 1, 1),
      ]);
      expect(cursors.lastAddedCursorIndex, 2);
      merge(const [
        Selection(1, 1, 1, 1),
        Selection(1, 1, 1, 1),
        Selection(1, 1, 1, 1),
      ]);
      expect(cursors.lastAddedCursorIndex, 0);
    });

    test('does nothing if the option is off', () {
      create('abc', options: EditorOptions(multiCursorMergeOverlapping: false));
      const selections = [Selection(1, 1, 1, 3), Selection(1, 1, 1, 3)];
      expect(merge(selections), selections);
    });

    test('works with many cursors', () {
      const count = 20000;
      create(List.filled(count, 'ab').join('\n'));
      final merged = merge([
        for (var line = 1; line <= count; line++) ...[
          Selection(line, 1, line, 1),
          Selection(line, 1, line, 1),
        ],
      ]);
      expect(merged, hasLength(count));
    });
  });

  test('the first and the last cursor in the view', () {
    create('a\nb\nc');
    cursors.setSelections(const [
      Selection(2, 1, 2, 2),
      Selection(3, 1, 3, 1),
      Selection(1, 2, 1, 1),
    ]);
    expect(cursors.topMostViewPosition, const Position(1, 1));
    expect(cursors.bottomMostViewPosition, const Position(3, 1));
    expect(cursors.lastAddedCursorIndex, 2);
    cursors.killSecondaryCursors();
    expect(cursors.lastAddedCursorIndex, 0);
    expect(cursors.getSelections(), const [Selection(2, 1, 2, 2)]);
  });

  test('cursors follow an edit while they are tracked', () {
    create('hello world');
    cursors.setSelections(const [
      Selection(1, 12, 1, 7),
      Selection(1, 1, 1, 1),
    ]);
    model.applyEdits([
      const SingleEditOperation(range: Range(1, 1, 1, 1), text: 'oh, '),
    ]);
    expect(cursors.readSelectionFromMarkers(), const [
      Selection(1, 16, 1, 11),
      // Not a selection of what was inserted
      Selection(1, 5, 1, 5),
    ]);
  });

  test('a state outside of the text becomes valid', () {
    create('ab\ncd');
    cursors.setStates([
      PartialModelCursorState(
        SingleCursorState(
          const Range(1, 1, 1, 9),
          .word,
          5,
          const Position(7, 7),
          6,
        ),
      ),
    ]);
    final state = cursors.primaryCursor.modelState;
    expect(state.selectionStart, const Range(1, 1, 1, 3));
    expect(state.selectionStartKind, SelectionStartKind.word);
    expect(state.selectionStartLeftoverVisibleColumns, 0);
    expect(state.position, const Position(2, 3));
    expect(state.leftoverVisibleColumns, 0);
  });

  test('moving down keeps the visible column over shorter lines', () {
    create('\tabcd\nx\n\tabcd');
    cursors.setSelections(const [Selection(1, 4, 1, 4)]);
    moveAll((moves, state) => moves.moveDown(state, 1, inSelectionMode: false));
    expect(cursors.getSelections(), const [Selection(2, 2, 2, 2)]);
    expect(cursors.primaryCursor.modelState.leftoverVisibleColumns, 5);
    moveAll((moves, state) => moves.moveDown(state, 1, inSelectionMode: true));
    expect(cursors.getSelections(), const [Selection(2, 2, 3, 4)]);
  });

  test('the end of the line is sticky', () {
    create('a\nabcdef\nabc');
    moveAll(
      (moves, state) =>
          moves.moveToEndOfLine(state, inSelectionMode: false, sticky: true),
    );
    for (final end in const [Position(2, 7), Position(3, 4)]) {
      moveAll(
        (moves, state) => moves.moveDown(state, 1, inSelectionMode: false),
      );
      expect(cursors.getViewPositions(), [end]);
    }
  });

  test('sticky tab stops', () {
    create('        x', options: EditorOptions(stickyTabStops: true));
    moveAll(
      (moves, state) => moves.moveRight(state, 1, inSelectionMode: false),
    );
    expect(cursors.getViewPositions(), const [Position(1, 5)]);
    moveAll((moves, state) => moves.moveLeft(state, 1, inSelectionMode: false));
    expect(cursors.getViewPositions(), const [Position(1, 1)]);
  });

  test('sticky tab stops that are switched on while the editor is open', () {
    create('        x');
    final options = compute(EditorOptions(stickyTabStops: true));
    final event = options.changesFrom(compute(EditorOptions()))!;
    expect(CursorConfiguration.shouldRecreate(event), true);
    config = CursorConfiguration(
      model.languageId,
      model.options,
      options,
      config.languageConfigurationService,
    );
    cursors.updateContext(
      CursorContext(model, model, IdentityCoordinatesConverter(model), config),
    );
    moveAll(
      (moves, state) => moves.moveRight(state, 1, inSelectionMode: false),
    );
    expect(cursors.getViewPositions(), const [Position(1, 5)]);
  });

  test('a page has at least one line', () {
    create('');
    // 100 pixels have 5 lines of 19.
    expect(config.pageSize, 3);
    create('', lineHeight: 60);
    expect(config.pageSize, 1);
    create('', lineHeight: 0);
    expect(config.pageSize, 98);
  });

  test('which options need a new configuration', () {
    // It is not part of the configuration.
    const without = <EditorOption<Object?>>{.copyWithSyntaxHighlighting};
    for (final option in EditorOption.values) {
      expect(
        CursorConfiguration.shouldRecreate(ConfigurationChangedEvent({option})),
        !without.contains(option),
        reason: option.name,
      );
    }
  });

  test('an electric character asks the language at its place', () {
    final configurations = TestLanguageConfigurationService();
    addTearDown(configurations.dispose);
    const outer = 'outer';
    const inner = 'inner';
    for (final (language, brackets) in [
      (outer, (open: '(', close: ')')),
      (inner, (open: '[', close: ']')),
    ]) {
      final registration = configurations.register(
        language,
        LanguageConfiguration(brackets: [brackets]),
      );
      addTearDown(registration.dispose);
    }
    create('');
    config = CursorConfiguration(
      outer,
      model.options,
      compute(EditorOptions()),
      configurations,
    );
    final codec = TestLanguageIdCodec();
    int metadata(String language) =>
        codec.encodeLanguageId(language).value << kLanguageIdOffset;
    final tokens = LineTokens(
      Uint32List.fromList([4, metadata(outer), 8, metadata(inner)]),
      '      x ',
      codec,
    );

    String? bracket(String character, int column) =>
        config.onElectricCharacter(character, tokens, column)?.matchOpenBracket;
    expect(bracket(')', 3), ')');
    expect(bracket(']', 3), isNull);
    expect(bracket(']', 7), ']');
    expect(bracket(')', 7), isNull);
    // There is other text before it.
    expect(bracket(']', 8), isNull);
  });

  test('the selection of columns leaves out shorter lines', () {
    create('abcdef\na\nabcdef');
    final result = ColumnSelection(config, model).columnSelect(
      fromLineNumber: 3,
      fromVisibleColumn: 2,
      toLineNumber: 1,
      toVisibleColumn: 4,
    );
    expect(result.reversed, isTrue);
    expect(
      [for (final state in result.viewStates) state.selection],
      const [Selection(3, 3, 3, 5), Selection(1, 3, 1, 5)],
    );
  });

  test('states are equal by their content', () {
    SingleCursorState state({
      Range selectionStart = const Range(1, 1, 1, 2),
      SelectionStartKind kind = .word,
      int selectionStartLeftover = 1,
      Position position = const Position(1, 5),
      int leftover = 2,
    }) => SingleCursorState(
      selectionStart,
      kind,
      selectionStartLeftover,
      position,
      leftover,
    );

    expect(state(), state());
    expect(state().hashCode, state().hashCode);
    for (final other in [
      state(selectionStart: const Range(1, 1, 1, 3)),
      state(kind: .line),
      state(selectionStartLeftover: 0),
      state(position: const Position(1, 6)),
      state(leftover: 0),
    ]) {
      expect(other, isNot(state()));
      expect(CursorState(state(), other), isNot(CursorState(state(), state())));
      expect(CursorState(other, state()), isNot(CursorState(state(), state())));
    }
    expect(CursorState(state(), state()), CursorState(state(), state()));
    expect(
      CursorState(state(), state()).hashCode,
      CursorState(state(), state()).hashCode,
    );
  });

  test('the input mode tells its listeners', () {
    final controller = InputModeController();
    final heard = <InputMode>[];
    final listener = controller.onDidChange.listen(heard.add);
    addTearDown(listener.dispose);
    expect(controller.mode, InputMode.insert);
    controller
      ..mode = .overtype
      ..mode = .insert;
    expect(heard, [InputMode.overtype, InputMode.insert]);

    create('');
    addTearDown(() => globalInputMode.mode = .insert);
    globalInputMode.mode = .overtype;
    expect(config.inputMode, InputMode.overtype);
  });
}
