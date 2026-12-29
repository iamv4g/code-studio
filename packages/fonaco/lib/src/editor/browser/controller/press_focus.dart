import 'dart:async';

import 'package:flutter/widgets.dart';

extension PressFocus on FocusNode {
  /// Asks for the focus with a press, of which others hear after the editor.
  ///
  /// A `TextField` ends its focus with a press outside of it. It still has the focus
  /// then, as Flutter moves it only after the event, and to end it takes back what the
  /// editor has asked for. So when nobody has got the focus, the editor asks again.
  /// Who has asked for it on purpose after the editor keeps it.
  void requestFocusWithPress() {
    requestFocus();
    // Flutter moves the focus in a microtask too, which is in front of this one.
    scheduleMicrotask(() {
      if (FocusManager.instance.primaryFocus is FocusScopeNode) {
        requestFocus();
      }
    });
  }
}
