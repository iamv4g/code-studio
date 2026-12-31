import 'package:donaco/donaco.dart' show operatingSystem;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether an input method composes a text in the field that has the focus, and gets
/// the key that is pressed before any command.
bool get isFieldComposing =>
    isForInputMethodFirst &&
    switch (FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>()) {
      // An empty one, as macOS can leave it behind, is none.
      EditableTextState(:final textEditingValue) =>
        !textEditingValue.composing.isCollapsed,
      null => false,
    };

/// Whether an input method that composes gets the key that is pressed before any
/// command. On Windows it has had it already, and did not want it. On macOS a key with
/// Cmd is for the application first.
bool get isForInputMethodFirst => switch (operatingSystem) {
  .windows => false,
  .macintosh => !HardwareKeyboard.instance.isMetaPressed,
  .linux => true,
};
