import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

extension PressFocus on FocusNode {
  /// Asks for the focus while a press is told, of which others hear after the editor.
  ///
  /// A `TextField` ends its focus with a press outside of it. It still has the focus
  /// then, as Flutter moves it only after the event, and to end it takes back what the
  /// editor has asked for. So the editor looks at the end of the event, and asks again
  /// if the focus of before was only ended. Who has asked for it after the editor gets
  /// it.
  void requestFocusWithPress() {
    final before = FocusManager.instance.primaryFocus;
    final GestureBinding(:pointerRouter) = .instance;
    // The global routes are the last ones that hear of an event.
    void lookAgain(PointerEvent _) {
      pointerRouter.removeGlobalRoute(lookAgain);
      // To end the focus asks for it for a scope around what had it.
      if (_nextIn(FocusManager.instance.rootScope)
          case final FocusScopeNode scope
          when before != null && before.ancestors.contains(scope)) {
        requestFocus();
      }
    }

    pointerRouter.addGlobalRoute(lookAgain);
    requestFocus();
  }

  /// What in [scope] gets the focus when Flutter moves it, or [scope] itself. All
  /// scopes above it have it as their last one at once.
  static FocusNode _nextIn(FocusScopeNode scope) =>
      switch (scope.focusedChild) {
        final FocusScopeNode inner => _nextIn(inner),
        final node? => node,
        null => scope,
      };
}
