import 'dart:js_interop';

@JS('document.body')
external _Element get _body;

extension type _Element._(JSObject _) implements JSObject {
  external void dispatchEvent(_CompositionEvent event);
}

@JS('CompositionEvent')
extension type _CompositionEvent._(JSObject _) implements JSObject {
  external new(String type, _Options options);
  external void preventDefault();
}

extension type _Options._(JSObject _) implements JSObject {
  external new({String data, bool bubbles, bool cancelable});
}

/// Tells the page of a composition as a browser does. The one that [isCancelled]
/// changes nothing in the page.
void sendCompositionEvent(
  String type,
  String data, {
  bool isCancelled = false,
}) {
  final event = _CompositionEvent(
    type,
    _Options(data: data, bubbles: true, cancelable: true),
  );
  if (isCancelled) {
    event.preventDefault();
  }
  _body.dispatchEvent(event);
}
