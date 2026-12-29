import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Element get body;
  external _Element? get activeElement;
  external _Element createElement(String tag);
}

extension type _Element._(JSObject _) implements JSObject {
  external void append(_Element child);
  external void remove();
  external void focus();
  external void setAttribute(String name, String value);
  external void dispatchEvent(_FocusEvent event);
}

@JS('FocusEvent')
extension type _FocusEvent._(JSObject _) implements JSObject {
  external new(String type, _Options options);
}

extension type _Options._(JSObject _) implements JSObject {
  external new({bool bubbles});
}

/// An element of the page that can have the focus.
class PageField(String tag, Map<String, String> attributes) {
  final _Element _element = _document.createElement(tag);

  this {
    for (final MapEntry(:key, :value) in attributes.entries) {
      _element.setAttribute(key, value);
    }
    _document.body.append(_element);
  }

  bool get hasFocus => _document.activeElement == _element;

  /// Gives it the focus. A browser whose window is not in front sends no event for
  /// that, so this one is always sent.
  void focus() {
    _element
      ..focus()
      ..dispatchEvent(_FocusEvent('focusin', _Options(bubbles: true)));
  }

  void remove() => _element.remove();
}
