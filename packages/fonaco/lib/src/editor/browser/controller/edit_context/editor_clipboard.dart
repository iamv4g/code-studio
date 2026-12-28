import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';

import 'system_clipboard.dart';

/// Copy, cut and paste for the menu of an application. They do what the keys do,
/// also while the editor does not have the focus.
///
/// Each ends when the clipboard has answered, and has its error.
extension EditorClipboard on CodeEditor {
  /// Copies what is selected. Without a selection it is the line of the cursor,
  /// unless the option `emptySelectionClipboard` is off.
  Future<void> copyToClipboard() => _use(.copy);

  /// Copies as [copyToClipboard] does, and deletes it at once.
  Future<void> cutToClipboard() => _use(.cut);

  /// Pastes when the clipboard answers, if the editor still has the same text.
  Future<void> pasteFromClipboard() => _use(.paste);

  Future<void> _use(ClipboardAction action) =>
      useClipboard(action, services.clipboard, viewModel, this);
}

/// Does [action] for the text of [viewModel], which [commands] change.
///
/// Nothing is pasted if that text is gone when the [clipboard] answers, or if
/// [isWanted] is false then. Without a clipboard it is [systemClipboard].
Future<void> useClipboard(
  ClipboardAction action,
  IEditorClipboard? clipboard,
  ViewModel viewModel,
  ICommandDelegate commands, {
  bool Function()? isWanted,
}) async {
  // The widget of an editor can stay a moment longer than the editor.
  if (viewModel.isDisposed) {
    return;
  }
  clipboard ??= systemClipboard;
  switch (action) {
    case .copy || .cut:
      final copied = textToCopy(viewModel);
      // Nothing to copy leaves what is in the clipboard.
      final written = copied == null
          ? null
          : clipboard.write(copied.text, copied.metadata);
      // Not after the clipboard has it, so that the next key finds it done.
      // Without a text it still ends the step for undo.
      if (action == .cut) {
        commands.cut();
      }
      await written;
    case .paste:
      final content = await clipboard.read();
      if (!viewModel.isDisposed && (isWanted?.call() ?? true)) {
        pasteContent(content, viewModel, commands);
      }
  }
}
