import 'dart:async';

import 'package:donaco/donaco.dart' show IDisposable;

import 'page.dart';

/// Keeps the focus of [page] with the field into which it types now, as long as
/// this [isWanted].
///
/// Flutter's engine (3.50.3) does so itself, but not in Safari. There a click that
/// begins a new connection gives the focus to the field of the one before, and when
/// that goes the whole view has it. And semantics that go on later give it to the
/// text field that a screen reader finds, to which the engine does not listen.
///
/// Null if the engine has not put a field of its own into the page. With the
/// semantics on from the begin it types into that of the screen reader.
IDisposable? keepFieldFocus(IPage page, {required bool Function() isWanted}) {
  final field = page.focused;
  if (field == null || !field.matches('.flt-text-editing')) {
    return null;
  }
  // An element that is not of the engine keeps the focus.
  bool isLost() =>
      page.focused?.matches('flutter-view, [data-semantics-role=text-field]') ??
      false;
  return page.onFocus(() {
    if (isLost()) {
      // Not at once: Flutter hears of the focus with the same event. If another
      // text field of the application gets it, that has its connection only later.
      Timer.run(() {
        if (isWanted() && isLost()) {
          field.focus(preventScroll: true);
        }
      });
    }
  });
}
