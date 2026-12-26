import 'package:donaco/donaco.dart' show isWindows, operatingSystem;
import 'package:donaco/view.dart';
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

/// What a key event is for the editor.
sealed class const KeyMeaning();

/// The key can have a command. If it has none and [typesText], the input method
/// gets it.
class const CommandKey(final KeyPress press, {required final bool typesText})
    extends KeyMeaning;

/// The key only types.
class const TextKey() extends KeyMeaning;

/// The key says nothing to an editor.
class const OtherKey() extends KeyMeaning;

/// What [event] means while the keys of [keyboard] are held down.
///
/// While an input method composes a text it gets every key: Enter accepts the
/// text, the arrows choose another one, and Backspace shortens it.
KeyMeaning meaningOf(
  KeyEvent event,
  HardwareKeyboard keyboard, {
  bool isComposing = false,
}) {
  if (isComposing) {
    return const TextKey();
  }
  final KeyEvent(:logicalKey, :character) = event;
  final isMac = operatingSystem == .macintosh;
  final HardwareKeyboard(
    :isControlPressed,
    :isShiftPressed,
    :isAltPressed,
    :isMetaPressed,
  ) = keyboard;
  final hasCharacter = character != null && _isPrintable(character);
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
      (_isNumpadForMoving(event, keyboard, isHeld: isHeld)
          ? _numpadKeys[logicalKey]
          : null);
  // Programs that type for the user, such as some input methods for Vietnamese,
  // send a text with any key.
  if (typesText && named != null && named != .space) {
    return const TextKey();
  }
  final key = named ?? _letterOrDigit(event);
  if (key == null) {
    return typesText ? const TextKey() : const OtherKey();
  }
  return CommandKey(
    KeyPress(
      key,
      ctrlCmd: isMac ? isMetaPressed : isControlPressed,
      shift: isShiftPressed,
      alt: isAltPressed,
      winCtrl: isMac ? isControlPressed : isMetaPressed,
    ),
    typesText: typesText || key == .enter && !isHeld && !isAltPressed,
  );
}

bool _isPrintable(String text) =>
    text.isNotEmpty && text.codeUnitAt(0) >= 0x20 && text != '\x7f';

/// Whether a key of the number pad moves the cursor. Flutter gives it the same
/// name as when it types a number.
bool _isNumpadForMoving(
  KeyEvent event,
  HardwareKeyboard keyboard, {
  required bool isHeld,
}) => switch (operatingSystem) {
  // A Mac has no such mode.
  .macintosh => false,
  // It types what it can.
  _ when !isHeld => event.character == null,
  // Flutter does not know on Windows whether Num Lock is on: only the changes
  // since the start are told.
  .windows => false,
  // Shift turns the mode around.
  .linux =>
    keyboard.lockModesEnabled.contains(KeyboardLockMode.numLock) ==
        keyboard.isShiftPressed,
};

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
