import 'dart:async';

import 'package:meta/meta.dart';

import '../../base/common/lifecycle.dart';
import '../../platform/quickinput/common/quick_input.dart';
import '../common/core/edit_operation.dart';
import '../common/core/selection.dart';
import '../common/editor_common.dart';
import '../common/services/language_features.dart';
import '../common/view_model.dart';
import 'controller/edit_context/clipboard_utils.dart';
import 'services/editor_services.dart';
import 'widget/code_editor/code_editor.dart';

/// What a command needs of the editor in which it runs. The view has the
/// implementation.
abstract interface class ICommandEditor {
  ICursorViewModel get viewModel;

  /// Ends the current step to undo.
  void pushUndoStop();

  /// Runs one command for each cursor; null does nothing. [source] says who
  /// asks for it. Does nothing if the editor is read-only.
  void executeCommands(String source, List<ICommand?> commands);

  /// Makes [edits], which the user can undo. The cursors go with the text, unless
  /// [selections] says where they are afterwards. Does nothing if the editor is
  /// read-only.
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]);

  /// The value of the setting [name] of the application for this text, or null if
  /// there is none. It can be any value of JSON.
  Object? getSetting(String name);

  /// The lists of the application to pick from, if it has them.
  IQuickInputService? get quickInput;

  /// Who tells of the text of each language what the editor does not know itself.
  LanguageFeatures get languageFeatures;

  /// Has a screen reader say [message] when it is free.
  void announce(String message);

  /// Does [action] with the clipboard of the application. Ends when the clipboard
  /// has answered, and has its error.
  Future<void> useClipboard(ClipboardAction action);

  /// What [contribution] keeps for this editor.
  ///
  /// Null if the application left it out, if it failed when it was made, and before
  /// it is made and after the end of the editor.
  T? getContribution<T extends IDisposable>(EditorContribution<T> contribution);
}

/// A part of the editor that keeps something for each one, such as what it has
/// marked. [EditorServices.contributions] has those of an application.
///
/// It is a constant, by which a command finds its part in the editor:
///
/// ```dart
/// static const contribution = EditorContribution(CursorUndo.new);
/// ...
/// editor.getContribution(CursorUndo.contribution)?.undo();
/// ```
///
/// [create] is called once for each editor when it is made, with its first text
/// already there, and before [EditorServices.onDidAddEditor]. It finds the parts that
/// come before it in the list. The text and with it the view model can change later,
/// see [CodeEditor.onDidChangeText].
///
/// What [create] returns is disposed of at the beginning of the end of the editor. The
/// text can still be read then, but [CodeEditor.hasOpenText] is false and the
/// decorations that only this editor shows go away without it. An error of one part is
/// reported and leaves the others alone.
///
/// An option that is off should cost nothing but to listen to
/// [CodeEditor.onDidChangeOptions].
class const EditorContribution<T extends IDisposable>(
  final T Function(CodeEditor editor) create,
);

/// A part of an editor with something to come back to, in the state of the view that
/// [CodeEditor.saveViewState] gives.
abstract interface class IEditorContributionWithState<S extends Object>
    implements IDisposable {
  /// Null if there is nothing to save.
  S? saveViewState();

  /// The cursors are back already, the place that is shown is not.
  void restoreViewState(S state);
}

/// Whether JavaScript takes a value from outside for true.
bool isTruthy(Object? json) =>
    !const [null, false, 0, ''].contains(json) &&
    !(json is double && json.isNaN);

/// What came of the request to run a command.
enum CommandStatus {
  /// The command ran, or has started if [CommandExecution.completion] is there.
  ran,

  /// Nobody has registered it.
  unknown,

  /// It cannot run in the present state of the editor.
  disabled,

  /// It does not know what to do with the arguments.
  invalidArguments,
}

/// [completion] ends when a command that takes longer has done its work, with
/// its error if there is one. Null if the command had done everything when it
/// returned; its errors are thrown at once.
typedef CommandExecution = ({CommandStatus status, Future<void>? completion});

/// Something that the user can ask the editor for, by a key, a menu or a name.
///
/// [T] is what it wants to know. Code that knows the command gives it to
/// [execute]; what a key or an application brings from outside goes through
/// [executeJson].
@immutable
abstract class const EditorCommand<T>(
  /// The name, as in VS Code.
  final String id,
) {
  /// For calls that pass arguments of the type [T]. On `this` itself the VM can
  /// run the method of another command, see `port/notes/vm.md`.
  EditorCommand<T> get _self => this;

  /// Whether it can run while [editor] is there. [canRun] says whether it is.
  @protected
  bool isEnabled(ICommandEditor editor) => true;

  /// Turns what comes from outside into the arguments. Null if that is not
  /// possible, which is not the same as arguments that are null.
  ({T arguments})? parseArguments(Object? json);

  /// Does the work, without asking [isEnabled]. A command that is done when it
  /// returns has the return type `void`.
  @protected
  FutureOr<void> run(ICommandEditor editor, T arguments, String source);

  /// Whether it can run now. If not, it leaves its key to another command. In an
  /// editor that has ended nothing runs, as its text can live on elsewhere.
  bool canRun(ICommandEditor editor) =>
      !editor.viewModel.isDisposed && isEnabled(editor);

  /// [source] says who asks for it. The events of the cursor have it.
  CommandExecution execute(
    ICommandEditor editor,
    T arguments, [
    String source = kKeyboardSource,
  ]) {
    if (!canRun(editor)) {
      return (status: .disabled, completion: null);
    }
    final result = _self.run(editor, arguments, source) as Object?;
    return (status: .ran, completion: result is Future<void> ? result : null);
  }

  CommandExecution executeJson(
    ICommandEditor editor, [
    Object? json,
    String source = kKeyboardSource,
  ]) => switch (parseArguments(json)) {
    (:final arguments) => _self.execute(editor, arguments, source),
    null when canRun(editor) => (status: .invalidArguments, completion: null),
    null => (status: .disabled, completion: null),
  };
}

/// A command that needs to know nothing. It ignores arguments.
abstract class const SimpleEditorCommand(super.id) extends EditorCommand<void> {
  @override
  ({void arguments}) parseArguments(Object? json) => (arguments: null);

  @override
  CommandExecution execute(
    ICommandEditor editor, [
    void arguments,
    String source = kKeyboardSource,
  ]) => super.execute(editor, null, source);
}

/// One call of [EditorCommandRegistry.register]. The same command can be there
/// more than once.
class _Registration(final EditorCommand<Object?> command);

/// The commands that an editor knows, by their names.
class EditorCommandRegistry([
  Iterable<EditorCommand<Object?>> commands = const [],
]) {
  /// The last one of an id is the one to use.
  final Map<String, List<_Registration>> _registrations = {};

  this {
    commands.forEach(register);
  }

  /// Adds [command] until the result is disposed of.
  ///
  /// Throws if there is one with this id. With [replace] it takes the place of
  /// that one, which comes back afterwards.
  IDisposable register(EditorCommand<Object?> command, {bool replace = false}) {
    final registrations = _registrations[command.id] ??= [];
    if (registrations.isNotEmpty && !replace) {
      throw ArgumentError.value(
        command.id,
        'command',
        'There is a command with this id',
      );
    }
    final registration = _Registration(command);
    registrations.add(registration);
    return toDisposable(() => registrations.remove(registration));
  }

  EditorCommand<Object?>? operator [](String id) =>
      _registrations[id]?.lastOrNull?.command;

  /// Runs the command [id] with arguments that come from outside.
  CommandExecution execute(
    String id,
    ICommandEditor editor, [
    Object? json,
    String source = kKeyboardSource,
  ]) =>
      this[id]?.executeJson(editor, json, source) ??
      (status: .unknown, completion: null);
}
