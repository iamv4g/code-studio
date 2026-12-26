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
