import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Collects all garbage and returns the bytes that are still in use. Needs Node
/// with `--expose-gc`.
///
/// V8 frees what lies behind a typed array beside the program, and counts it as
/// gone only in the next collection. So this collects twice.
Future<int> collect() async {
  globalContext.callMethod('gc'.toJS);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  globalContext.callMethod('gc'.toJS);
  final usage = (globalContext['process']! as JSObject).callMethod<JSObject>(
    'memoryUsage'.toJS,
  );
  int of(String name) => (usage[name]! as JSNumber).toDartInt;
  return of('heapUsed') + of('external');
}

Future<void> close() async {}
