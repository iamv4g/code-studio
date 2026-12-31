import '../../../../base/common/strings.dart' as strings;
import '../../../browser/editor_extensions.dart';
import '../../../common/core/edit_operation.dart';
import '../../../common/core/position.dart';
import '../../../common/model.dart';
import '../../../common/view_model.dart';

/// The edit that ends the last line of [model] with a line break. Null if there is
/// nothing in that line but white space, as VS Code decides it when it saves.
SingleEditOperation? insertFinalNewLine(ITextModel model) {
  final lineCount = model.lineCount;
  final lastLine = model.getLineContent(lineCount);
  return strings.lastNonWhitespaceIndex(lastLine) == -1
      ? null
      : .insert(Position(lineCount, lastLine.length + 1), model.eol);
}

/// Ends the text with a line break, as a step of its own to undo. The cursors stay
/// where they are.
class const InsertFinalNewLineEditorCommand._(super.id)
    extends SimpleEditorCommand {
  @override
  bool isEnabled(ICommandEditor editor) =>
      !editor.viewModel.cursorConfig.readOnly;

  @override
  void run(ICommandEditor editor, void arguments, String source) {
    final ICursorViewModel(:model, :selections) = editor.viewModel;
    final edit = insertFinalNewLine(model);
    if (edit == null) return;
    editor
      ..pushUndoStop()
      ..executeEdits(id, [edit], selections)
      ..pushUndoStop();
  }
}

/// The command that ends the text with a line break.
abstract final class FinalNewLineCommands {
  static const insertFinalNewLine = InsertFinalNewLineEditorCommand._(
    'editor.action.insertFinalNewLine',
  );

  static const all = <EditorCommand<Object?>>[insertFinalNewLine];
}
