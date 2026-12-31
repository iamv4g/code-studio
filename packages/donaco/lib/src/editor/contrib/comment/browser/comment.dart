import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import 'block_comment_command.dart';

/// Makes comments of the selections, or takes the comments away that they are in, as
/// a step of its own to undo.
class const BlockCommentEditorCommand._(super.id) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final insertSpace = viewModel.getEditorOption(.comments).insertSpace;
    editor
      ..pushUndoStop()
      ..executeCommands(id, [
        for (final selection in viewModel.selections)
          BlockCommentCommand(
            selection,
            viewModel.cursorConfig.languageConfigurationService,
            insertSpace: insertSpace,
          ),
      ])
      ..pushUndoStop();
  }
}

/// The commands that make comments and take them away.
abstract final class CommentCommands {
  static const toggleBlockComment = BlockCommentEditorCommand._(
    'editor.action.blockComment',
  );

  static const all = <EditorCommand<Object?>>[toggleBlockComment];

  static const keyBindings = [
    KeyBinding(
      toggleBlockComment,
      [.new(.keyA, shift: true, alt: true)],
      linux: [.new(.keyA, ctrlCmd: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
