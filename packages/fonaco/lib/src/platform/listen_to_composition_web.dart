import 'dart:js_interop';

import 'package:donaco/donaco.dart' show IDisposable;

/// Tells what an input method composes in this page, before the page has the text,
/// and when it is over.
const IDisposable Function({
  required void Function(String text) onUpdate,
  required void Function() onEnd,
})
kListenToComposition = _CompositionListener.new;

@JS('document')
external _EventTarget get _document;

extension type _EventTarget._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _CompositionEvent._(JSObject _) implements JSObject {
  external String? get data;
}

class _CompositionListener({
  required void Function(String text) onUpdate,
  required void Function() onEnd,
}) implements IDisposable {
  final JSFunction _onUpdate = ((_CompositionEvent event) => onUpdate(
    event.data ?? '',
  )).toJS;
  final JSFunction _onEnd = ((JSObject _) => onEnd()).toJS;

  this {
    _document
      ..addEventListener('compositionupdate', _onUpdate)
      ..addEventListener('compositionend', _onEnd);
  }

  @override
  void dispose() => _document
    ..removeEventListener('compositionupdate', _onUpdate)
    ..removeEventListener('compositionend', _onEnd);
}
