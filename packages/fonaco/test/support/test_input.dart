import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/core_commands.dart';
import 'package:donaco/src/editor/common/editor_common.dart';
import 'package:donaco/src/editor/contrib/word_operations/browser/word_operations.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fonaco/src/editor/browser/controller/edit_context/editor_input.dart';

import 'test_editor.dart';

/// The keys of the commands that every editor has.
const kTestKeyBindings = [
  ...CoreNavigationCommands.keyBindings,
  ...CoreEditingCommands.keyBindings,
  ...WordCommands.keyBindings,
];

/// Lets commands change a [TestEditor].
class TestCommandEditor(final TestEditor _editor) implements ICommandEditor {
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
  int? _client;
  bool get isConnected => _client != null;
  Map<String, Object?> configuration = const {};
  TextEditingValue value = .empty;

  /// Puts [text] in the place of what is selected, or of [range].
  Future<void> type(String text, {TextRange? range}) =>
      send([change(text, range: range)]);

  /// What the system tells the editor of a change, which it has made to its own
  /// text already.
  Map<String, Object?> change(String text, {TextRange? range}) {
    final old = value;
    final TextRange(:start, :end) = range ?? old.selection;
    value = TextEditingValue(
      text: old.text.replaceRange(start, end, text),
      selection: .collapsed(offset: start + text.length),
    );
    return {
      'oldText': old.text,
      'deltaText': text,
      'deltaStart': start,
      'deltaEnd': end,
      'selectionBase': value.selection.baseOffset,
      'selectionExtent': value.selection.extentOffset,
      'composingBase': -1,
      'composingExtent': -1,
    };
  }

  Future<void> send(List<Map<String, Object?>> deltas) =>
      call('TextInputClient.updateEditingStateWithDeltas', {'deltas': deltas});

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
  static const _kSource = 'keyboard';

  @override
  void type(String text) => _editor.viewModel.type(text, _kSource);

  @override
  void compositionType(
    String text, {
    required int replacePrevCharCount,
    required int replaceNextCharCount,
    required int positionDelta,
  }) => _editor.viewModel.compositionType(
    text,
    replacePrevCharCount: replacePrevCharCount,
    replaceNextCharCount: replaceNextCharCount,
    positionDelta: positionDelta,
    source: _kSource,
  );

  @override
  void startComposition() => _editor.viewModel.startComposition();

  @override
  void endComposition() => _editor.viewModel.endComposition(_kSource);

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
    source: _kSource,
  );

  @override
  void cut() => _editor.viewModel.cut(_kSource);
}

/// Gives the keyboard to [editor], which nothing else shows.
Future<void> showInput(
  WidgetTester tester,
  TestEditor editor, {
  Widget child = const SizedBox(),
}) async {
  await tester.pumpWidget(
    EditorInput(
      editor: TestCommandEditor(editor),
      viewModel: editor.viewModel,
      commands: TestCommands(editor),
      keyBindings: kTestKeyBindings,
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
