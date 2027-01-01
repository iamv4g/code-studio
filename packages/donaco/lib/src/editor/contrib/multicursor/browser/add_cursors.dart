import 'dart:math';

import '../../../../nls.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor/cursor_move_commands.dart';
import '../../../common/cursor_common.dart';
import '../../../common/editor_common.dart';
import '../../../common/view_model.dart';

const _kNls = Nls('vs/editor/contrib/multicursor/browser/multicursor');

/// Nobody listens to more places than that.
const _kMaxAnnounced = 100;

/// Has a screen reader say where [viewModel] of [editor] has cursors that it did not have
/// [before].
void announceNewCursors(
  ICommandEditor editor,
  ICursorViewModel viewModel,
  List<Selection> before,
) {
  // Who has heard of them can show another text.
  if (viewModel.isDisposed) return;
  final after = viewModel.selections;
  // Most cursors are still where they were, also in the list.
  final others = [
    for (final (i, selection) in after.indexed)
      if (i >= before.length || selection != before[i]) selection,
  ];
  if (others.isEmpty) return;
  final known = before.toSet();
  final added = [
    for (final selection in others)
      if (!known.contains(selection)) selection,
  ];
  if (added.isEmpty) return;
  final all = [
    for (final Selection(:positionLineNumber, :positionColumn) in added.take(
      _kMaxAnnounced,
    ))
      'line $positionLineNumber column $positionColumn',
    if (added.length > _kMaxAnnounced) '…',
  ].join(', ');
  editor.announce(
    added.length == 1
        ? _kNls.localize('cursorAdded', 'Cursor added: {0}', [all])
        : _kNls.localize('cursorsAdded', 'Cursors added: {0}', [all]),
  );
}

/// Adds a cursor above or below each one. The argument says whether that is a line of the
/// text, and not of the view, where a long line can have several.
class const _AddCursorCommand(super.id, {required final bool _isAbove})
    extends EditorCommand<bool> {
  @override
  ({bool arguments}) parseArguments(Object? json) => (
    arguments: switch (json) {
      {'logicalLine': false} => false,
      _ => true,
    },
  );

  @override
  void run(ICommandEditor editor, bool arguments, String source) {
    final viewModel = editor.viewModel;
    if (viewModel.cursorConfig.readOnly) return;
    editor.pushUndoStop();
    final before = viewModel.selections;
    final states = _isAbove
        ? CursorMoveCommands(viewModel)
              .addCursorUp(viewModel.cursorStates, useLogicalLine: arguments)
        : CursorMoveCommands(viewModel)
              .addCursorDown(viewModel.cursorStates, useLogicalLine: arguments);
    viewModel.setCursorStates(
      source,
      .explicit,
      _withoutTwins(viewModel, states, inText: arguments),
    );
    _isAbove
        ? viewModel.revealTopMostCursor(source)
        : viewModel.revealBottomMostCursor(source);
    announceNewCursors(editor, viewModel, before);
  }

  /// Where cursors stand below each other, most of [states] are there twice. They would
  /// become one, but only after those that are too many have been left out.
  static List<PartialCursorState> _withoutTwins(
    ICursorViewModel viewModel,
    List<PartialCursorState> states, {
    required bool inText,
  }) {
    final config = viewModel.cursorConfig;
    if (states.length <= config.multiCursorLimit ||
        !config.multiCursorMergeOverlapping) {
      return states;
    }
    final seen = <Selection>{};
    return [
      for (final state in states)
        if (seen.add((inText ? state.modelState : state.viewState)!.selection))
          state,
    ];
  }
}

/// Puts the cursors at the ends of the lines that are selected.
List<Selection> _atLineEnds(ICursorViewModel viewModel, int most) {
  final model = viewModel.model;
  final result = <Selection>[];
  for (final selection in viewModel.selections) {
    if (selection.isEmpty) continue;
    final Selection(:startLineNumber, :endLineNumber, :endColumn) = selection;
    final end = min(endLineNumber, startLineNumber + most - result.length);
    for (var line = startLineNumber; line < end; line++) {
      final column = model.getLineMaxColumn(line);
      result.add(.new(line, column, line, column));
    }
    if (result.length >= most) break;
    if (endColumn > 1) {
      result.add(.new(endLineNumber, endColumn, endLineNumber, endColumn));
    }
  }
  return result;
}

/// Puts a cursor at the columns of the first one in each line below it.
List<Selection> _toBottom(ICursorViewModel viewModel, int most) {
  final Selection(:startLineNumber, :startColumn, :endColumn) =
      viewModel.selections.first;
  final end = min(viewModel.model.lineCount, startLineNumber + most - 1);
  return [
    for (var line = startLineNumber; line <= end; line++)
      .new(line, startColumn, line, endColumn),
  ];
}

/// Puts a cursor at the columns of the first one in each line above it.
List<Selection> _toTop(ICursorViewModel viewModel, int most) {
  final Selection(:startLineNumber, :startColumn, :endColumn) =
      viewModel.selections.first;
  final end = max(1, startLineNumber - most + 1);
  return [
    for (var line = startLineNumber; line >= end; line--)
      .new(line, startColumn, line, endColumn),
  ];
}

/// Puts the cursors in the lines of a selection or of the text. [_find] stops after the
/// number of cursors that it gets, which is one more than there can be, so that the user
/// is told of the limit.
class const _CursorsInLinesCommand(
  super.id,
  final List<Selection> Function(ICursorViewModel viewModel, int most) _find,
) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final before = viewModel.selections;
    final after = _find(viewModel, viewModel.cursorConfig.multiCursorLimit + 1);
    if (after.isEmpty) return;
    viewModel.setCursorStates(
      kProgramSource,
      .notSet,
      PartialModelCursorState.fromSelections(after),
    );
    announceNewCursors(editor, viewModel, before);
  }
}

/// Makes the cursor after the first one, or the one before it, the first.
class const _FocusCursorCommand(super.id, {required final bool _isNext})
    extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    if (viewModel.cursorConfig.readOnly) return;
    editor.pushUndoStop();
    final states = viewModel.cursorStates;
    viewModel
      ..setCursorStates(
        source,
        .explicit,
        _isNext
            ? [...states.skip(1), states.first]
            : [states.last, ...states.take(states.length - 1)],
      )
      ..revealPrimaryCursor(source, horizontally: true);
  }
}

/// The commands that add cursors in other lines, and those that go from one to the next.
abstract final class AddCursorCommands {
  static const EditorCommand<bool> insertCursorAbove = _AddCursorCommand(
    'editor.action.insertCursorAbove',
    isAbove: true,
  );
  static const EditorCommand<bool> insertCursorBelow = _AddCursorCommand(
    'editor.action.insertCursorBelow',
    isAbove: false,
  );
  static const EditorCommand<void> addCursorsToLineEnds =
      _CursorsInLinesCommand(
        'editor.action.insertCursorAtEndOfEachLineSelected',
        _atLineEnds,
      );
  static const EditorCommand<void> addCursorsToBottom = _CursorsInLinesCommand(
    'editor.action.addCursorsToBottom',
    _toBottom,
  );
  static const EditorCommand<void> addCursorsToTop = _CursorsInLinesCommand(
    'editor.action.addCursorsToTop',
    _toTop,
  );
  static const EditorCommand<void> focusNextCursor = _FocusCursorCommand(
    'editor.action.focusNextCursor',
    isNext: true,
  );
  static const EditorCommand<void> focusPreviousCursor = _FocusCursorCommand(
    'editor.action.focusPreviousCursor',
    isNext: false,
  );

  static const all = <EditorCommand<Object?>>[
    ...[insertCursorAbove, insertCursorBelow],
    ...[addCursorsToLineEnds, addCursorsToBottom, addCursorsToTop],
    ...[focusNextCursor, focusPreviousCursor],
  ];

  static const keyBindings = [
    KeyBinding(
      insertCursorAbove,
      [.new(.upArrow, ctrlCmd: true, alt: true)],
      linux: [
        .new(.upArrow, shift: true, alt: true),
        .new(.upArrow, ctrlCmd: true, shift: true),
      ],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      insertCursorBelow,
      [.new(.downArrow, ctrlCmd: true, alt: true)],
      linux: [
        .new(.downArrow, shift: true, alt: true),
        .new(.downArrow, ctrlCmd: true, shift: true),
      ],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(addCursorsToLineEnds, [
      .new(.keyI, shift: true, alt: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
