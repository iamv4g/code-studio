import '../../../browser/controller/edit_context/clipboard_utils.dart';
import '../../../browser/editor_extensions.dart';
import '../../../browser/key_binding.dart';

/// Does [action] with the clipboard of the application.
///
/// It can always run, so that its key goes to nobody else when there is nothing to
/// copy or the text cannot be changed.
class const ClipboardCommand._(super.id, final ClipboardAction action)
    extends SimpleEditorCommand {
  @override
  Future<void> run(ICommandEditor editor, void arguments, String source) =>
      editor.useClipboard(action);
}

/// The commands that copy, cut and paste.
abstract final class ClipboardCommands {
  static const cut = ClipboardCommand._(
    'editor.action.clipboardCutAction',
    .cut,
  );
  static const copy = ClipboardCommand._(
    'editor.action.clipboardCopyAction',
    .copy,
  );
  static const paste = ClipboardCommand._(
    'editor.action.clipboardPasteAction',
    .paste,
  );

  static const all = [cut, copy, paste];

  /// Upstream has the second key of [cut] and [copy] on Windows only. On Linux a
  /// browser does it without a command.
  static const keyBindings = [
    KeyBinding(
      cut,
      [.new(.keyX, ctrlCmd: true), .new(.delete, shift: true)],
      mac: [.new(.keyX, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      copy,
      [.new(.keyC, ctrlCmd: true), .new(.insert, ctrlCmd: true)],
      mac: [.new(.keyC, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
    KeyBinding(
      paste,
      [.new(.keyV, ctrlCmd: true), .new(.insert, shift: true)],
      mac: [.new(.keyV, ctrlCmd: true)],
      weight: KeyBindingWeight.editorContrib,
    ),
  ];
}
