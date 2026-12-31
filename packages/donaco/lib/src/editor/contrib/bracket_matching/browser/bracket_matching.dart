import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/core/position.dart';
import '../../../common/core/range.dart';
import '../../../common/core/selection.dart';
import '../../../common/cursor_common.dart';
import '../../../common/editor_common.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';

/// The pair of which one bracket is at [position], or else the innermost pair around
/// it. The opening bracket comes first.
(Range, Range)? _pairAt(ITextModel model, Position position) => switch (model
        .bracketPairs
        .matchBracket(position) ??
    model.bracketPairs.findEnclosingBrackets(position)) {
  (final a, final b) when Range.compareRangesUsingStarts(a, b) > 0 => (b, a),
  final pair => pair,
};

/// Moves the cursors and shows the first one.
void _select(ICommandEditor editor, List<Selection> selections) {
  final viewModel = editor.viewModel
    ..setCursorStates(
      kProgramSource,
      .notSet,
      PartialModelCursorState.fromSelections(selections),
    );
  viewModel.revealRange(
    kProgramSource,
    viewModel.coordinatesConverter.convertModelRangeToViewRange(
      selections.first,
    ),
    verticalType: .simple,
    horizontally: true,
  );
}

/// Goes from a bracket to the other one of its pair, from elsewhere to the end of the
/// pair around the cursor, or without one to the next bracket.
void _jump(ICommandEditor editor, String id) {
  final ICursorViewModel(:model, :selections) = editor.viewModel;
  Position target(Position position) => switch (_pairAt(model, position)) {
    (final open, final close) =>
      close.containsPosition(position)
          ? open.startPosition
          : close.startPosition,
    null =>
      model.bracketPairs.findNextBracket(position)?.range.startPosition ??
          position,
  };
  _select(editor, [
    for (final selection in selections)
      .fromPositions(target(selection.startPosition)),
  ]);
}

/// Removes the pair of brackets at each cursor or around it, and keeps what is inside.
void _remove(ICommandEditor editor, String id) {
  final ICursorViewModel(:model, :selections) = editor.viewModel;
  final brackets = [
    for (final selection in selections)
      if (_pairAt(model, selection.position) case (
        final open,
        final close,
      )) ...[
        open,
        close,
      ],
  ]..sort(Range.compareRangesUsingStarts);
  if (brackets.isEmpty) return;
  // Two cursors can have the same bracket, or two words that share a letter.
  final removed = <Range>[];
  for (final bracket in brackets) {
    if (removed.lastOrNull case final last? when last.isIntersecting(bracket)) {
      removed.last = last.plusRange(bracket);
    } else {
      removed.add(bracket);
    }
  }
  editor
    ..pushUndoStop()
    ..executeEdits(id, [
      for (final range in removed) .new(range: range, text: ''),
    ])
    ..pushUndoStop();
}

/// A command for brackets that needs to know nothing.
class const _BracketCommand(
  super.id,
  final void Function(ICommandEditor editor, String id) _run, {
  final bool _changesText = false,
}) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !_changesText || !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) =>
      _run(editor, id);
}

/// Selects the pair of brackets at each cursor, around it or behind it. The argument
/// says whether the brackets themselves are selected too.
class const _SelectToBracketCommand() extends EditorCommand<bool> {
  this : super('editor.action.selectToBracket');

  @override
  ({bool arguments}) parseArguments(Object? json) => (
    arguments: switch (json) {
      {'selectBrackets': false} => false,
      _ => true,
    },
  );

  @override
  void run(ICommandEditor editor, bool arguments, String source) {
    final viewModel = editor.viewModel;
    final before = viewModel.selections;
    final after = [
      for (final selection in before)
        _selectionAt(viewModel.model, selection, withBrackets: arguments),
    ];
    if (after.any((selection) => selection != null)) {
      _select(editor, [
        for (final (i, selection) in after.indexed) selection ?? before[i],
      ]);
    }
  }

  static Selection? _selectionAt(
    ITextModel model,
    Selection selection, {
    required bool withBrackets,
  }) {
    final position = selection.startPosition;
    var pair = _pairAt(model, position);
    if (pair == null) {
      final next = model.bracketPairs.findNextBracket(position);
      if (next != null) pair = _pairAt(model, next.range.startPosition);
    }
    if (pair == null) return null;
    final (open, close) = pair;
    final (from, to) = withBrackets
        ? (open.startPosition, close.endPosition)
        : (open.endPosition, close.startPosition);
    return close.containsPosition(position)
        ? .fromPositions(to, from)
        : .fromPositions(from, to);
  }
}

/// The commands for pairs of brackets.
abstract final class BracketCommands {
  static const EditorCommand<void> jumpToBracket = _BracketCommand(
    'editor.action.jumpToBracket',
    _jump,
  );
  static const EditorCommand<bool> selectToBracket = _SelectToBracketCommand();
  static const EditorCommand<void> removeBrackets = _BracketCommand(
    'editor.action.removeBrackets',
    _remove,
    changesText: true,
  );

  static const all = <EditorCommand<Object?>>[
    selectToBracket,
    jumpToBracket,
    removeBrackets,
  ];

  static const keyBindings = [
    KeyBinding(jumpToBracket, [
      .new(.backslash, ctrlCmd: true, shift: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(removeBrackets, [
      .new(.backspace, ctrlCmd: true, alt: true),
    ], weight: KeyBindingWeight.editorContrib),
  ];
}
