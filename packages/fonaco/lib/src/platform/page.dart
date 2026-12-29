import 'package:donaco/donaco.dart' show IDisposable;

export 'page_native.dart' if (dart.library.js_interop) 'page_web.dart';

/// The page of a browser in which the application runs.
abstract interface class IPage {
  /// The element that has the focus.
  IPageElement? get focused;

  /// Calls [callback] each time that an element has got the focus.
  IDisposable onFocus(void Function() callback);
}

abstract interface class IPageElement {
  /// Whether one of the CSS [selectors] fits to it.
  bool matches(String selectors);

  void focus({required bool preventScroll});
}
