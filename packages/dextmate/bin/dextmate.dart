/// Packs a grammar when an app is built.
///
/// Usage: dart run dextmate --input=FILE --output=FILE
///
/// It writes what `packGrammar` gives for the grammar in the first file into the second
/// one. An asset of Flutter can name it as its transformer, see the README.
library;

import 'dart:io';

import 'package:dextmate/dextmate.dart';

void main(List<String> arguments) {
  String? input;
  String? output;
  for (final argument in arguments) {
    switch (argument) {
      case _ when argument.startsWith(_kInput):
        input = argument.substring(_kInput.length);
      case _ when argument.startsWith(_kOutput):
        output = argument.substring(_kOutput.length);
      case _:
        return _fail('Unknown argument $argument. $_kUsage', code: 64);
    }
  }
  if (input == null || output == null) return _fail(_kUsage, code: 64);
  try {
    File(output).writeAsBytesSync(packGrammar(File(input).readAsStringSync()));
  } on FormatException catch (error) {
    _fail('$input: ${error.message}', code: 65);
  } on FileSystemException catch (error) {
    _fail('$error', code: 66);
  }
}

const _kInput = '--input=';
const _kOutput = '--output=';
const _kUsage = 'Usage: dart run dextmate --input=FILE --output=FILE';

void _fail(String message, {required int code}) {
  stderr.writeln(message);
  exitCode = code;
}
