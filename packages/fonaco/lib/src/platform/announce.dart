import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Has a screen reader say [message] when it is free, for
/// `EditorServices.announce`. Nothing is sent while the semantics are off.
void announceToScreenReader(String message) {
  final WidgetsBinding(:semanticsEnabled, :platformDispatcher) =
      WidgetsBinding.instance;
  if (!semanticsEnabled) {
    return;
  }
  final context = FocusManager.instance.primaryFocus?.context;
  final view =
      (context == null ? null : View.maybeOf(context)) ??
      platformDispatcher.implicitView;
  if (view != null) {
    SemanticsService.sendAnnouncement(view, message, .ltr);
  }
}
