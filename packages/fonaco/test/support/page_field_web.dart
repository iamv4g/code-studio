import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Element get body;
  external _Element? get activeElement;
  external _Element createElement(String tag);
  external _Element? querySelector(String selectors);
}

extension type _Element._(JSObject _) implements JSObject {
  external void append(_Element child);
  external void remove();
  external void focus();
  external double scrollTop;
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
class PageField._(final _Element _element) {
  /// A new one at the end of [parent], or of the page.
  factory(String tag, Map<String, String> attributes, {PageField? parent}) {
    final element = _document.createElement(tag);
    for (final MapEntry(:key, :value) in attributes.entries) {
      element.setAttribute(key, value);
    }
    (parent?._element ?? _document.body).append(element);
    return PageField._(element);
  }

  /// The view of the application under test.
  factory ofView() => PageField._(_document.querySelector('flutter-view')!);

  bool get hasFocus => _document.activeElement == _element;

  /// Gives it the focus. A browser whose window is not in front sends no event for
  /// that, so this one is always sent.
  void focus() {
    _element
      ..focus()
      ..dispatchEvent(_FocusEvent('focusin', _Options(bubbles: true)));
  }

  /// How far down what is in it is scrolled.
  double get scrollTop => _element.scrollTop;
  set scrollTop(double value) => _element.scrollTop = value;

  void remove() => _element.remove();
}
