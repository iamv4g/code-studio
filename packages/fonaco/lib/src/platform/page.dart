import 'package:donaco/donaco.dart' show IDisposable;

export 'page_native.dart' if (dart.library.js_interop) 'page_web.dart';

/// The page of a browser in which the application runs.
abstract interface class Page {
  /// The element that has the focus.
  PageElement? get focused;

  /// Calls [callback] each time that an element has got the focus.
  IDisposable onFocus(void Function() callback);
}

abstract interface class PageElement {
  /// Whether one of the CSS [selectors] fits to it.
  bool matches(String selectors);

  void focus({required bool preventScroll});
}
