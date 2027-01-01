import 'package:meta/meta.dart';

import '../../base/common/async.dart';
import '../../base/common/platform.dart';
import 'editor_extensions.dart';

/// The keys that can have a command. The view knows which event each one is.
///
/// A letter, a digit or a sign is the key that types it in the layout of the user. A
/// key that types no character of ASCII is the sign in its place on an American
/// keyboard.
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
  bracketLeft,
  bracketRight,
  slash,
  backslash,
  semicolon,
  quote,
  comma,
  period,
  minus,
  equal,
  backquote,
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
  f12;

  String _labelOn(OperatingSystem system) => switch (this) {
    leftArrow => system == .macintosh ? '←' : 'LeftArrow',
    rightArrow => system == .macintosh ? '→' : 'RightArrow',
    upArrow => system == .macintosh ? '↑' : 'UpArrow',
    downArrow => system == .macintosh ? '↓' : 'DownArrow',
    bracketLeft => '[',
    bracketRight => ']',
    slash => '/',
    backslash => r'\',
    semicolon => ';',
    quote => "'",
    comma => ',',
    period => '.',
    minus => '-',
    equal => '=',
    backquote => '`',
    // keyA, digit1
    _ when index >= keyA.index && index <= digit9.index => name.substring(
      name.length - 1,
    ),
    // pageUp, f1
    _ => name[0].toUpperCase() + name.substring(1),
  };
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

  /// The key to press after this one, as in Ctrl+K Ctrl+X.
  final KeyPress? then,
}) {
  /// These keys with [next] behind them.
  KeyPress followedBy(KeyPress next) => .new(
    key,
    ctrlCmd: ctrlCmd,
    shift: shift,
    alt: alt,
    winCtrl: winCtrl,
    then: then?.followedBy(next) ?? next,
  );

  /// Whether these are the keys of [other], or those and more.
  bool startsWith(KeyPress other) {
    if (!_isSameKey(other)) return false;
    final KeyPress(then: next) = other;
    return next == null || (then?.startsWith(next) ?? false);
  }

  /// The keys as [system] writes them, such as ⇧⌘F or Ctrl+Shift+F.
  String labelOn(OperatingSystem system) {
    final isMac = system == .macintosh;
    final parts = [
      if (isMac ? winCtrl : ctrlCmd) isMac ? '⌃' : 'Ctrl',
      if (shift) isMac ? '⇧' : 'Shift',
      if (alt) isMac ? '⌥' : 'Alt',
      if (isMac && ctrlCmd) '⌘',
      if (!isMac && winCtrl) system == .windows ? 'Windows' : 'Super',
      key._labelOn(system),
    ];
    return [parts.join(isMac ? '' : '+'), ?then?.labelOn(system)].join(' ');
  }

  bool _isSameKey(KeyPress other) =>
      key == other.key &&
      ctrlCmd == other.ctrlCmd &&
      shift == other.shift &&
      alt == other.alt &&
      winCtrl == other.winCtrl;

  @override
  bool operator ==(Object other) =>
      other is KeyPress && _isSameKey(other) && then == other.then;

  @override
  int get hashCode => Object.hash(key, ctrlCmd, shift, alt, winCtrl, then);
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
/// It can be one that needs more keys after [key]; see [PendingKeys].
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
        binding.keysOn(operatingSystem).any((keys) => keys.startsWith(key)) &&
        !(leavesOut && binding.isOffForScreenReaderOnWindows) &&
        (result == null || _comesBefore(binding, result)) &&
        (binding.when?.call(editor) ?? true) &&
        binding.command.canRun(editor)) {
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

/// The keys that were pressed of a command that needs more, such as Ctrl+K of
/// Ctrl+K Ctrl+X.
///
/// They wait for five seconds. The next key ends that too, also when it has no
/// command.
class PendingKeys(
  /// Hears of the keys that wait, and of null when they do so no more.
  final void Function(KeyPress? keys) _onChanged,
) {
  static const _timeout = Duration(seconds: 5);

  KeyPress? get keys => _keys;
  KeyPress? _keys;

  late final _end = RunOnceScheduler(() => _set(null), _timeout);

  /// Waits for the key after [keys].
  void wait(KeyPress keys) {
    _end.schedule();
    _set(keys);
  }

  void end() {
    if (_keys != null) {
      _end.cancel();
      _set(null);
    }
  }

  /// Ends it and tells nobody.
  void dispose() {
    _end.dispose();
    _keys = null;
  }

  void _set(KeyPress? keys) {
    _keys = keys;
    _onChanged(keys);
  }
}
