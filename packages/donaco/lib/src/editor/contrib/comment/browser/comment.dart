import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';
import '../../../common/editor_common.dart';
import 'block_comment_command.dart';
import 'line_comment_command.dart';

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

/// Makes line comments of the lines with a cursor or a selection, or takes them away,
/// as a step of its own to undo.
class const LineCommentEditorCommand._(
  super.id,
  final LineCommentAction _action,
) extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final viewModel = editor.viewModel;
    final config = viewModel.cursorConfig;
    final (:edits, :selections) = changeLineComments(
      viewModel.model,
      viewModel.selections,
      config.languageConfigurationService,
      action: _action,
      indentSize: config.indentSize,
      options: viewModel.getEditorOption(.comments),
    );
    editor.pushUndoStop();
    if (edits.isNotEmpty) {
      editor.executeEdits(id, edits, selections);
      viewModel.revealAllCursors(kProgramSource, horizontally: true);
    }
    editor.pushUndoStop();
  }
}

/// The commands that make comments and take them away.
abstract final class CommentCommands {
  static const toggleBlockComment = BlockCommentEditorCommand._(
    'editor.action.blockComment',
  );

  /// In a language without line comments these three make block comments.
  static const toggleLineComment = LineCommentEditorCommand._(
    'editor.action.commentLine',
    .toggle,
  );
  static const addLineComment = LineCommentEditorCommand._(
    'editor.action.addCommentLine',
    .add,
  );
  static const removeLineComment = LineCommentEditorCommand._(
    'editor.action.removeCommentLine',
    .remove,
  );

  static const all = <EditorCommand<Object?>>[
    toggleBlockComment,
    toggleLineComment,
    addLineComment,
    removeLineComment,
  ];

  static const keyBindings = [
    KeyBinding(toggleLineComment, [
      .new(.slash, ctrlCmd: true),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(addLineComment, [
      .new(.keyK, ctrlCmd: true, then: .new(.keyC, ctrlCmd: true)),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(removeLineComment, [
      .new(.keyK, ctrlCmd: true, then: .new(.keyU, ctrlCmd: true)),
    ], weight: KeyBindingWeight.editorContrib),
    KeyBinding(
      toggleBlockComment,
      [.new(.keyA, shift: true, alt: true)],
      linux: [.new(.keyA, ctrlCmd: true, shift: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
