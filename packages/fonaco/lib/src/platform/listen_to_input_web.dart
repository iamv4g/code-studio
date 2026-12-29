import 'dart:js_interop';

import 'package:donaco/donaco.dart' show IDisposable;

/// Tells that something is typed or deleted in this page, and what an input method
/// composes, both before the page has the text. The page can have cancelled an input, and then
/// has no other text. Tells also when a composition is
/// over.
const IDisposable Function({
  required void Function({required bool isCancelled}) onInput,
  required void Function(String text) onUpdate,
  required void Function() onEnd,
})
kListenToInput = _InputListener.new;

@JS('document')
external _EventTarget get _document;

extension type _EventTarget._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _InputEvent._(JSObject _) implements JSObject {
  external bool get defaultPrevented;
}

extension type _CompositionEvent._(JSObject _) implements JSObject {
  external String? get data;
}

class _InputListener({
  required void Function({required bool isCancelled}) onInput,
  required void Function(String text) onUpdate,
  required void Function() onEnd,
}) implements IDisposable {
  final JSFunction _onInput = ((_InputEvent event) => onInput(
    isCancelled: event.defaultPrevented,
  )).toJS;
  final JSFunction _onUpdate = ((_CompositionEvent event) => onUpdate(
    event.data ?? '',
  )).toJS;
  final JSFunction _onEnd = ((JSObject _) => onEnd()).toJS;

  this {
    _document
      ..addEventListener('beforeinput', _onInput)
      ..addEventListener('compositionupdate', _onUpdate)
      ..addEventListener('compositionend', _onEnd);
  }

  @override
  void dispose() => _document
    ..removeEventListener('beforeinput', _onInput)
    ..removeEventListener('compositionupdate', _onUpdate)
    ..removeEventListener('compositionend', _onEnd);
}
