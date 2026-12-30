import 'package:donaco/donaco.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final Map<LogicalKeyboardKey, KeyCode> _keys = {
  .arrowLeft: .leftArrow,
  .arrowRight: .rightArrow,
  .arrowUp: .upArrow,
  .arrowDown: .downArrow,
  .home: .home,
  .end: .end,
  .pageUp: .pageUp,
  .pageDown: .pageDown,
  .backspace: .backspace,
  .delete: .delete,
  .insert: .insert,
  .tab: .tab,
  .escape: .escape,
  .enter: .enter,
  .numpadEnter: .enter,
  .space: .space,
  .f1: .f1,
  .f2: .f2,
  .f3: .f3,
  .f4: .f4,
  .f5: .f5,
  .f6: .f6,
  .f7: .f7,
  .f8: .f8,
  .f9: .f9,
  .f10: .f10,
  .f11: .f11,
  .f12: .f12,
};

/// By the character that a key types.
const _kSigns = <int, KeyCode>{
  0x5b: .bracketLeft,
  0x5d: .bracketRight,
  0x2f: .slash,
  0x5c: .backslash,
  0x3b: .semicolon,
  0x27: .quote,
  0x2c: .comma,
  0x2e: .period,
  0x2d: .minus,
  0x3d: .equal,
  0x60: .backquote,
};

/// What the same keys of an American keyboard type with Shift.
const _kSignsWithShift = <int, KeyCode>{
  0x7b: .bracketLeft,
  0x7d: .bracketRight,
  0x3f: .slash,
  0x7c: .backslash,
  0x3a: .semicolon,
  0x22: .quote,
  0x3c: .comma,
  0x3e: .period,
  0x5f: .minus,
  0x2b: .equal,
  0x7e: .backquote,
};

/// Where the signs are on an American keyboard.
final Map<PhysicalKeyboardKey, KeyCode> _placesOfSigns = {
  .bracketLeft: .bracketLeft,
  .bracketRight: .bracketRight,
  .slash: .slash,
  .backslash: .backslash,
  .semicolon: .semicolon,
  .quote: .quote,
  .comma: .comma,
  .period: .period,
  .minus: .minus,
  .equal: .equal,
  .backquote: .backquote,
};

final _modifiers = <LogicalKeyboardKey>{
  .shiftLeft,
  .shiftRight,
  .controlLeft,
  .controlRight,
  .altLeft,
  .altRight,
  .altGraph,
  .metaLeft,
  .metaRight,
  // The Windows key on Linux, and that beside the arrows of a Mac.
  .superKey,
  .fn,
};

bool isModifier(LogicalKeyboardKey key) => _modifiers.contains(key);

/// What the keys of the number pad do while they type no numbers.
final Map<LogicalKeyboardKey, KeyCode> _numpadKeys = {
  .numpad0: .insert,
  .numpad1: .end,
  .numpad2: .downArrow,
  .numpad3: .pageDown,
  .numpad4: .leftArrow,
  .numpad6: .rightArrow,
  .numpad7: .home,
  .numpad8: .upArrow,
  .numpad9: .pageUp,
  .numpadDecimal: .delete,
};

/// A Ctrl on Windows that is still held although the engine has let it go.
///
/// The engine gives every key without a scan code the same place, and holds only
/// one of them for pressed at a time: with Ctrl+V, the V takes the place of Ctrl.
/// UniKey pastes in this way.
///
/// Before each key the engine compares Ctrl and Alt with what Windows says. When
/// one is held and the place is free, it presses it there, and when it is not held
/// and the place is taken, it lets it go, whatever has the place. So that Alt is
/// let go says little, and that a key is pressed there is what counts. In doubt
/// Ctrl is not held: Ctrl+Alt+X must not cut.
class ControlWithoutPlace() {
  static const _place = PhysicalKeyboardKey(0x1600000000);

  /// The last event there. The place is free when that let a key go.
  KeyEvent? _last;

  /// Whether Ctrl was pressed there since the last other key.
  bool _isPressed = false;

  /// Whether another modifier can be held too.
  bool _isInDoubt = false;

  KeyEvent? _replacement;

  /// Has to hear of every event, also while something else has the focus, and
  /// before [isReplacedBy] is asked. For [HardwareKeyboard.addHandler].
  bool hear(KeyEvent event) {
    if (_replaces(event)) {
      _replacement = event;
    }
    return false;
  }

  /// Whether [event] has taken the place of Ctrl. It can also come after Ctrl was
  /// really let go: the engine tells of both in the same way.
  bool isReplacedBy(KeyEvent event) => identical(event, _replacement);

  bool _replaces(KeyEvent event) {
    final KeyEvent(:logicalKey, :physicalKey, :synthesized) = event;
    if (physicalKey != _place) {
      if (!synthesized && event is KeyDownEvent) {
        _isPressed = false;
      }
      if (!synthesized && _last is KeyUpEvent) {
        // The engine would have pressed what is held.
        _isInDoubt = false;
      }
      return false;
    }
    _last = event;
    if (event is KeyUpEvent) {
      return false;
    }
    if (logicalKey == .controlLeft || logicalKey == .controlRight) {
      _isPressed = true;
      return false;
    }
    // Alt, or Shift, for which the engine has no name there.
    if (logicalKey.keyId > 0x10ffff && !_keys.containsKey(logicalKey)) {
      _isInDoubt = true;
    }
    final wasPressed = _isPressed;
    _isPressed = false;
    return wasPressed && !_isInDoubt;
  }
}

/// What a key event is for the editor.
sealed class const KeyMeaning();

/// The key can have a command. If it has none and [typesText], the input method
/// gets it.
class const CommandKey(
  final KeyPress press, {

  /// What it is too, if [press] has no command: a key can type a digit and a sign.
  final KeyPress? otherPress,
  required final bool typesText,
}) extends KeyMeaning;

/// The key only types.
class const TextKey() extends KeyMeaning;

/// The key says nothing to an editor.
class const OtherKey() extends KeyMeaning;

/// The key only changes what others do.
class const JustModifier() extends OtherKey;

/// What [event] means while the keys of [keyboard] are held down.
///
/// While an input method composes a text it gets every key: Enter accepts the
/// text, the arrows choose another one, and Backspace shortens it.
///
/// [mayHaveControl] says that Ctrl can be held too, see [ControlWithoutPlace].
KeyMeaning meaningOf(
  KeyEvent event,
  HardwareKeyboard keyboard, {
  required bool mayHaveControl,
  required bool isComposing,
  @visibleForTesting bool isWeb = kIsWeb,
}) {
  if (isComposing) {
    return const TextKey();
  }
  final KeyEvent(:logicalKey, :character) = event;
  if (isModifier(logicalKey)) {
    return const JustModifier();
  }
  final isMac = operatingSystem == .macintosh;
  final HardwareKeyboard(:isShiftPressed, :isAltPressed, :isMetaPressed) =
      keyboard;
  final hasCharacter = character != null && _isPrintable(character);
  final isControlPressed =
      keyboard.isControlPressed ||
      // A letter or digit always has a character there without Ctrl. For other
      // keys, such as Backspace, nothing tells whether Ctrl is still held, and to
      // be wrong would delete a word.
      mayHaveControl && !hasCharacter && _letterOrDigit(event) != null;
  // Windows tells of AltGr as Ctrl and Alt. Together with a command they give no
  // character there.
  if (isWindows && isControlPressed && isAltPressed && hasCharacter) {
    return const TextKey();
  }
  // With Alt a Mac types other characters. Elsewhere it opens a menu, and yet
  // the engines name a character.
  final isHeld = isControlPressed || isMetaPressed || !isMac && isAltPressed;
  final typesText = hasCharacter && !isHeld;
  final named =
      _keys[logicalKey] ??
      (_isNumpadForMoving(event, isHeld: isHeld)
          ? _numpadKeys[logicalKey]
          : null);
  // Programs that type for the user, such as some input methods for Vietnamese,
  // send a text with any key.
  if (typesText && named != null && named != .space) {
    return const TextKey();
  }
  KeyPress pressOf(KeyCode key, {required bool shift}) => KeyPress(
    key,
    ctrlCmd: isMac ? isMetaPressed : isControlPressed,
    shift: shift,
    alt: isAltPressed,
    winCtrl: isMac ? isControlPressed : isMetaPressed,
  );
  final key = named ?? _letterOrDigit(event);
  final sign = switch (named == null
      ? _signOf(event, keyboard, isWeb: isWeb, isLetterOrDigit: key != null)
      : null) {
    (final sign, :final shift) => pressOf(sign, shift: shift),
    null => null,
  };
  final press = key == null ? sign : pressOf(key, shift: isShiftPressed);
  if (press == null) {
    return typesText ? const TextKey() : const OtherKey();
  }
  return CommandKey(
    press,
    otherPress: sign == press ? null : sign,
    typesText: typesText || key == .enter && !isHeld && !isAltPressed,
  );
}

/// The sign that a key is, and whether Shift belongs to it as a key of a command.
(KeyCode, {bool shift})? _signOf(
  KeyEvent event,
  HardwareKeyboard keyboard, {
  required bool isWeb,
  required bool isLetterOrDigit,
}) {
  final KeyEvent(:logicalKey, :physicalKey, :character) = event;
  final HardwareKeyboard(:isShiftPressed) = keyboard;
  // Only this key of the number pad can have the name of a sign, on Linux. The names
  // of the others say where they are.
  if (physicalKey == .numpadDecimal) return null;
  final id = logicalKey.keyId;
  final named = _kSigns[id];
  if (isWindows && !isWeb) {
    // There the name of a key is that of its sign on an American keyboard, by the
    // code that Windows has for it in this layout, and says nothing about Shift.
    final sign = logicalKey == .quote ? KeyCode.quote : named;
    return sign == null ? null : (sign, shift: isShiftPressed);
  }
  final atPlace = _placesOfSigns[physicalKey];
  if (named != null) {
    // A key without a Latin character is named by its place, also with Shift. Other
    // names are what the key types with the Shift that is held.
    return (named, shift: isShiftPressed && named == atPlace);
  }
  if (_kSignsWithShift[id] case final sign?) {
    // The place of the quote has the name of the double one in a layout that is not
    // Latin, also without Shift.
    return (sign, shift: isShiftPressed || sign != atPlace);
  }
  // A digit is named so also if the key types a sign. On a Mac, Alt changes what is
  // typed, which is no command.
  if (id & LogicalKeyboardKey.planeMask == LogicalKeyboardKey.unicodePlane &&
      character != null &&
      character.length == 1 &&
      !(operatingSystem == .macintosh && keyboard.isAltPressed)) {
    final unit = character.codeUnitAt(0);
    if (_kSigns[unit] case final sign?) return (sign, shift: false);
    if (_kSignsWithShift[unit] case final sign?) return (sign, shift: true);
  }
  // Another character of ASCII, such as the `$` of a French keyboard, is no sign.
  return atPlace == null || isLetterOrDigit || id < 0x7f
      ? null
      : (atPlace, shift: isShiftPressed);
}

bool _isPrintable(String text) =>
    text.isNotEmpty && text.codeUnitAt(0) >= 0x20 && text != '\x7f';

/// Whether a key of the number pad moves the cursor. Flutter gives it the same
/// name as when it types a number.
bool _isNumpadForMoving(KeyEvent event, {required bool isHeld}) =>
    // It types what it can. A Mac has no mode in which it moves.
    operatingSystem != .macintosh &&
    event.character == null &&
    // Windows names no character with Ctrl or Alt, and Flutter does not know there
    // whether Num Lock is on: only the changes since the start are told.
    !(isWindows && isHeld);

KeyCode? _letterOrDigit(KeyEvent event) {
  // The engines give the Latin letter of a key also in a layout that has none.
  // In a browser it is the letter that is typed, so that the place of the key on
  // an American keyboard counts, as in Chrome.
  var id = event.logicalKey.keyId;
  if (id > 0x7f && id <= 0x10ffff) {
    id = 0x61 + event.physicalKey.usbHidUsage - 0x70004;
  }
  return switch (id) {
    >= 0x61 && <= 0x7a => KeyCode.values[KeyCode.keyA.index + id - 0x61],
    >= 0x30 && <= 0x39 => KeyCode.values[KeyCode.digit0.index + id - 0x30],
    _ => null,
  };
}
