/// The Dart port compiled to JavaScript, called by `run.mjs`.
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:code_studio_parity/scenarios.dart';

@JS('runDartPort')
external set _runDartPort(JSFunction function);

void main() {
  _runDartPort = ((String cases) => jsonEncode(
    runAll(jsonDecode(cases) as Map<String, Object?>),
  )).toJS;
}
