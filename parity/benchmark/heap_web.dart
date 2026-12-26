import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Collects all garbage and returns the bytes that are still in use. Needs Node
/// with `--expose-gc`.
Future<int> collect() async {
  globalContext.callMethod('gc'.toJS);
  final usage = (globalContext['process']! as JSObject).callMethod<JSObject>(
    'memoryUsage'.toJS,
  );
  int of(String name) => (usage[name]! as JSNumber).toDartInt;
  return of('heapUsed') + of('external');
}

Future<void> close() async {}
