import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/edit_context/clipboard_utils.dart'
    as clipboard_utils;
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/cursor/cursor_type_edit_operations.dart'
    show ReplacedText;
import 'package:donaco/src/editor/contrib/word_operations/browser/word_operations.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';
import 'package:fonaco/src/editor/browser/view.dart';

import '../../../donaco/test/editor/test/browser/test_clipboard.dart';
import 'test_editor.dart';

export '../../../donaco/test/editor/test/browser/test_clipboard.dart';

/// The keys of the commands that every editor has.
const kTestKeyBindings = [
  ...CoreNavigationCommands.keyBindings,
  ...CoreEditingCommands.keyBindings,
  ...WordCommands.keyBindings,
  ...ClipboardCommands.keyBindings,
];

/// Lets commands change a [TestEditor].
class TestCommandEditor(
  final TestEditor _editor, {
  IEditorClipboard? clipboard,
  ICommandDelegate? commands,
}) implements ICommandEditor {
  final IEditorClipboard _clipboard = clipboard ?? TestClipboard();
  final ICommandDelegate _commands = commands ?? TestCommands(_editor);

  @override
  ViewModel get viewModel => _editor.viewModel;

  @override
  void pushUndoStop() {
    if (!viewModel.cursorConfig.readOnly) {
      _editor.model.pushStackElement();
    }
  }

  @override
  void executeCommands(String source, List<ICommand?> commands) =>
      viewModel.executeCommands(commands, source);

  @override
  void announce(String message) {}

  @override
  void executeEdits(
    String source,
    List<SingleEditOperation> edits, [
    List<Selection>? selections,
  ]) {
    if (!viewModel.cursorConfig.readOnly) {
      viewModel.executeEdits(
        source,
        edits,
        (_) => selections,
        .unknown(name: source),
      );
    }
  }

  @override
  LanguageFeatures get languageFeatures => throw UnimplementedError();

  @override
  Object? getSetting(String name) => null;

  @override
  Future<void> useClipboard(ClipboardAction action) =>
      clipboard_utils.useClipboard(action, _clipboard, viewModel, _commands);

  @override
  IQuickInputService? get quickInput => null;

  @override
  T? getContribution<T extends IDisposable>(
    EditorContribution<T> contribution,
  ) => null;
}

/// The system beside the application, with a text of its own. It answers as the
/// engines do: each change of its text goes to the editor as a delta, and it only
/// learns of other changes when the editor sends a state.
class TestSystem(final WidgetTester _tester) {
  this {
    _tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      (call) async {
        calls.add(call.method);
        arguments[call.method] = call.arguments;
        switch (call.method) {
          case 'TextInput.setClient':
            final [int client, Map<dynamic, dynamic> options] =
                call.arguments as List;
            _client = client;
            configuration = options.cast();
          case 'TextInput.clearClient':
            _client = null;
          case 'TextInput.setEditingState':
            value = .fromJSON((call.arguments as Map<dynamic, dynamic>).cast());
        }
        return null;
      },
    );
  }

  /// The methods that the editor has called.
  final List<String> calls = [];

  /// What each method was called with the last time.
  final Map<String, Object?> arguments = {};
  int? _client;
  bool get isConnected => _client != null;
  Map<String, Object?> configuration = const {};
  TextEditingValue value = .empty;

  /// Puts [text] in the place of what is selected, or of [range].
  Future<void> type(String text, {TextRange? range}) =>
      send([change(text, range: range)]);

  /// Shows [text] as what the input method composes, in the place of what it has
  /// composed already or of the selection.
  /// The cursor is behind it, or [selected] is selected in it.
  Future<void> compose(String text, {TextRange? selected}) {
    final TextEditingValue(:composing, :selection) = value;
    final range = composing.isValid ? composing : selection;
    final isMac = operatingSystem == .macintosh;
    final isLinux = operatingSystem == .linux;
    return send([
      {
        ...change(
          text,
          range: range,
          composing: isLinux && text.isEmpty
              ? .empty
              : TextRange(start: range.start, end: range.start + text.length),
          selected: selected,
        ),
        // The engine for macOS names only this, and has replaced all of it.
        if (isMac && !selection.isCollapsed) ...{
          'deltaStart': selection.start,
          'deltaEnd': selection.end,
        },
        // The others do not tell that the selection goes.
        if (!isMac && !composing.isValid) 'deltaEnd': range.start,
      },
    ]);
  }

  /// Puts [text] in the place of what is composed, or leaves that as it is, and
  /// composes no more. That is all of the key.
  Future<void> commit([String? text]) async {
    final TextEditingValue(:composing, :selection) = value;
    final range = composing.isValid ? composing : selection;
    await send([change(text ?? range.textInside(value.text), range: range)]);
    if (operatingSystem == .linux) {
      await send([unchanged()]);
      await send([unchanged()]);
    }
    await _tester.idle();
  }

  /// What the engine for Linux tells after a composition: where the cursor is.
  Map<String, Object?> unchanged() => {
    ...change(''),
    'deltaStart': -1,
    'deltaEnd': -1,
  };

  /// What the system tells the editor of a change, which it has made to its own
  /// text already.
  Map<String, Object?> change(
    String text, {
    TextRange? range,
    TextRange composing = .empty,
    TextRange? selected,
  }) {
    final old = value;
    final TextRange(:start, :end) = range ?? old.selection;
    value = TextEditingValue(
      text: old.text.replaceRange(start, end, text),
      selection: TextSelection(
        baseOffset: start + (selected?.start ?? text.length),
        extentOffset: start + (selected?.end ?? text.length),
      ),
      composing: composing,
    );
    return {
      'oldText': old.text,
      'deltaText': text,
      'deltaStart': start,
      'deltaEnd': end,
      'selectionBase': value.selection.baseOffset,
      'selectionExtent': value.selection.extentOffset,
      'composingBase': composing.start,
      'composingExtent': composing.end,
    };
  }

  Future<void> send(List<Map<String, Object?>> deltas) =>
      call('TextInputClient.updateEditingStateWithDeltas', {'deltas': deltas});

  /// Tells all of [value], as a browser does with the semantics on.
  Future<void> sendWhole(TextEditingValue value) {
    this.value = value;
    return call('TextInputClient.updateEditingState', value.toJSON());
  }

  Future<void> call(String method, [Object? argument]) async {
    await _tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall(method, [_client, ?argument]),
      ),
      (_) {},
    );
  }
}

/// Types into a [TestEditor].
class TestCommands(final TestEditor _editor) implements ICommandDelegate {
  static const _source = 'keyboard';

  @override
  void type(String text) => _editor.viewModel.type(text, _source);

  @override
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
    ReplacedText? replaced,
  }) => _editor.viewModel.compositionType(
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
    replaced: replaced,
    source: _source,
  );

  @override
  void startComposition() => _editor.viewModel.startComposition();

  @override
  void endComposition() => _editor.viewModel.endComposition(_source);

  @override
  void paste(
    String text, {
    required bool pasteOnNewLine,
    List<String>? multicursorText,
    String? mode,
    bool isBlock = false,
  }) => _editor.viewModel.paste(
    text,
    pasteOnNewLine: pasteOnNewLine,
    multicursorText: multicursorText,
    isBlock: isBlock,
    source: _source,
  );

  @override
  void cut() => _editor.viewModel.cut(_source);
}

/// Gives the keyboard to [editor], which nothing else shows.
Future<void> showInput(
  WidgetTester tester,
  TestEditor editor, {
  Widget child = const SizedBox(),
  EditorView? view,
  ICommandDelegate? commands,
  IEditorClipboard? clipboard,
  List<KeyBinding> keyBindings = kTestKeyBindings,
}) async {
  await tester.pumpWidget(
    EditorInput(
      editor: TestCommandEditor(
        editor,
        clipboard: clipboard,
        commands: commands,
      ),
      viewModel: editor.viewModel,
      commands: commands ?? TestCommands(editor),
      view: view,
      keyBindings: keyBindings,
      autofocus: true,
      child: child,
    ),
  );
  await tester.pump();
}

/// The names of the keys are those of a browser.
final Map<String, LogicalKeyboardKey> _keys = {
  'ArrowLeft': .arrowLeft,
  'ArrowRight': .arrowRight,
  'ArrowUp': .arrowUp,
  'ArrowDown': .arrowDown,
  'Home': .home,
  'End': .end,
  'PageUp': .pageUp,
  'PageDown': .pageDown,
  'Backspace': .backspace,
  'Delete': .delete,
  'Insert': .insert,
  'Tab': .tab,
  'Escape': .escape,
};

/// Presses a key and lets it go, while [modifiers] are held down: `ctrlCmd`,
/// `winCtrl`, `alt` and `shift`. Returns whether the system gets it no more.
Future<bool> pressKey(
  WidgetTester tester,
  String code, [
  List<String> modifiers = const [],
]) async {
  final isMac = operatingSystem == .macintosh;
  final platform = isMac ? 'macos' : 'linux';
  final held = <LogicalKeyboardKey>[
    for (final name in modifiers)
      switch (name) {
        'shift' => .shiftLeft,
        'alt' => .altLeft,
        'ctrlCmd' => isMac ? .metaLeft : .controlLeft,
        'winCtrl' => isMac ? .controlLeft : .metaLeft,
        _ => throw ArgumentError.value(name),
      },
  ];
  final key =
      _keys[code] ??
      LogicalKeyboardKey(code.toLowerCase().codeUnitAt('Key'.length));
  for (final it in held) {
    await tester.sendKeyDownEvent(it, platform: platform);
  }
  final isHandled = await tester.sendKeyDownEvent(key, platform: platform);
  await tester.sendKeyUpEvent(key, platform: platform);
  for (final it in held.reversed) {
    await tester.sendKeyUpEvent(it, platform: platform);
  }
  return isHandled;
}

/// A widget of an application that makes an editor and disposes of it.
class const TestOwner({
  required final void Function() onDispose,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<TestOwner> createState() => _TestOwnerState();
}

class _TestOwnerState extends State<TestOwner> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
