import 'dart:js_interop';

@JS('document.body')
external _Element get _body;

extension type _Element._(JSObject _) implements JSObject {
  external void dispatchEvent(_CompositionEvent event);
}

@JS('CompositionEvent')
extension type _CompositionEvent._(JSObject _) implements JSObject {
  external new(String type, _Options options);
}

extension type _Options._(JSObject _) implements JSObject {
  external new({String data, bool bubbles});
}

/// Tells the page of a composition as a browser does.
void sendCompositionEvent(String type, String data) => _body.dispatchEvent(
  _CompositionEvent(type, _Options(data: data, bubbles: true)),
);
