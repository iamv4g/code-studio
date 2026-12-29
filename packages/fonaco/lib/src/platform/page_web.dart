import 'dart:js_interop';

import 'package:donaco/donaco.dart' show IDisposable, toDisposable;

import 'page.dart';

const IPage kPage = _Page();

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Element? get activeElement;
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _Element._(JSObject _) implements JSObject {
  external bool matches(String selectors);
  external void focus(_FocusOptions options);
}

extension type _FocusOptions._(JSObject _) implements JSObject {
  external new({bool preventScroll});
}

class const _Page() implements IPage {
  @override
  IPageElement? get focused => switch (_document.activeElement) {
    final element? => _PageElement(element),
    null => null,
  };

  @override
  IDisposable onFocus(void Function() callback) {
    final listener = ((JSObject _) => callback()).toJS;
    _document.addEventListener('focusin', listener);
    return toDisposable(
      () => _document.removeEventListener('focusin', listener),
    );
  }
}

class _PageElement(final _Element _element) implements IPageElement {
  @override
  bool matches(String selectors) => _element.matches(selectors);

  @override
  void focus({required bool preventScroll}) =>
      _element.focus(_FocusOptions(preventScroll: preventScroll));
}
