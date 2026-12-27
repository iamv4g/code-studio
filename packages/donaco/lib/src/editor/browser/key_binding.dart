import 'package:meta/meta.dart';

import '../../base/common/platform.dart';
import 'editor_extensions.dart';

/// The keys that can have a command. The view knows which event each one is.
///
/// A letter is the key that types it in the layout of the user. The keys with
/// other signs are missing: where they are depends on the layout.
enum KeyCode {
  leftArrow,
  rightArrow,
  upArrow,
  downArrow,
  home,
  end,
  pageUp,
  pageDown,
  backspace,
  delete,
  insert,
  tab,
  escape,
  enter,
  space,
  keyA,
  keyB,
  keyC,
  keyD,
  keyE,
  keyF,
  keyG,
  keyH,
  keyI,
  keyJ,
  keyK,
  keyL,
  keyM,
  keyN,
  keyO,
  keyP,
  keyQ,
  keyR,
  keyS,
  keyT,
  keyU,
  keyV,
  keyW,
  keyX,
  keyY,
  keyZ,
  digit0,
  digit1,
  digit2,
  digit3,
  digit4,
  digit5,
  digit6,
  digit7,
  digit8,
  digit9,
  f1,
  f2,
  f3,
  f4,
  f5,
  f6,
  f7,
  f8,
  f9,
  f10,
  f11,
  f12,
}

/// A key with the modifiers that are held down.
@immutable
class const KeyPress(
  final KeyCode key, {

  /// Cmd on macOS, Ctrl elsewhere.
  final bool ctrlCmd = false,
  final bool shift = false,
  final bool alt = false,

  /// Ctrl on macOS, the Windows key elsewhere.
  final bool winCtrl = false,
}) {
  @override
  bool operator ==(Object other) =>
      other is KeyPress &&
      key == other.key &&
      ctrlCmd == other.ctrlCmd &&
      shift == other.shift &&
      alt == other.alt &&
      winCtrl == other.winCtrl;

  @override
  int get hashCode => Object.hash(key, ctrlCmd, shift, alt, winCtrl);
}

/// The weight of the bindings of VS Code. An application can use others.
abstract final class KeyBindingWeight {
  static const editorCore = 0;
  static const editorContrib = 100;
}

/// Runs [command] with [arguments] when one of [keys] is pressed.
class const KeyBinding(
  final EditorCommand<Object?> command,
  final List<KeyPress> keys, {

  /// Of two bindings of a key the one with the greater weight comes first.
  required final int weight,

  /// The keys on macOS, if they are others.
  final List<KeyPress>? mac,

  /// The keys on Linux, if they are others.
  final List<KeyPress>? linux,

  /// Whether the key has this command in the present state of the editor, which
  /// the command itself does not depend on.
  final bool Function(ICommandEditor editor)? when,

  /// As the settings have them; see [EditorCommand.executeJson].
  final Object? arguments,

  /// Whether it is left out on Windows while a screen reader is used, which
  /// expects other commands there.
  final bool isOffForScreenReaderOnWindows = false,

  /// Whether it also holds while a widget inside of the editor has the focus, as
  /// those of upstream that ask for `editorFocus` and not for `editorTextFocus`.
  /// Only what listens at a focus inside of the editor hears the key before. If a
  /// field for text uses it, such as Enter, the command or [when] has to say when it
  /// is not for the field.
  final bool whileInWidget = false,
}) {
  List<KeyPress> keysOn(OperatingSystem system) => switch (system) {
    .macintosh => mac ?? keys,
    .linux => linux ?? keys,
    .windows => keys,
  };
}

/// The binding to use for [key] in the present state of [editor]: the one with
/// the greatest weight whose command is enabled. Null if there is none.
///
/// Without [textHasFocus] a widget inside of the editor has it, and only the
/// bindings with [KeyBinding.whileInWidget] hold. Where another part of the
/// application has the focus, that part decides, also about the keys of undo,
/// redo and select all.
KeyBinding? findKeyBinding(
  Iterable<KeyBinding> bindings,
  KeyPress key,
  ICommandEditor editor, {
  bool hasScreenReader = false,
  bool textHasFocus = true,
}) {
  final leavesOut = hasScreenReader && isWindows;
  KeyBinding? result;
  for (final binding in bindings) {
    if ((textHasFocus || binding.whileInWidget) &&
        binding.keysOn(operatingSystem).contains(key) &&
        !(leavesOut && binding.isOffForScreenReaderOnWindows) &&
        (result == null || _comesBefore(binding, result)) &&
        (binding.when?.call(editor) ?? true) &&
        binding.command.isEnabled(editor)) {
      result = binding;
    }
  }
  return result;
}

/// With the same weight the greater id comes first, and of the same command the
/// binding that is later in the list, as upstream.
bool _comesBefore(KeyBinding a, KeyBinding b) => a.weight != b.weight
    ? a.weight > b.weight
    : a.command.id.compareTo(b.command.id) >= 0;
