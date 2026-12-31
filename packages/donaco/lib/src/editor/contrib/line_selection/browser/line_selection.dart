import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/cursor/cursor_move_commands.dart';

/// Selects the lines of each cursor, and one more each time.
class const ExpandLineSelectionCommand._(super.id) extends SimpleEditorCommand {
  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final commands = CursorMoveCommands(viewModel);
    viewModel.model.pushStackElement();
    viewModel
      ..setCursorStates(source, .explicit, [
        for (final cursor in viewModel.cursorStates)
          commands.expandLineSelection(cursor),
      ])
      ..revealAllCursors(source, horizontally: true);
  }
}

/// The command that selects lines.
abstract final class LineSelectionCommands {
  static const expandLineSelection = ExpandLineSelectionCommand._(
    'expandLineSelection',
  );

  static const all = <EditorCommand<Object?>>[expandLineSelection];

  static const keyBindings = [
    KeyBinding(expandLineSelection, [
      .new(.keyL, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorCore),
  ];
}
