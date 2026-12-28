import 'dart:io';

/// The name with which Windows finds [program]: there `flutter` is a script, and
/// only one with its ending can be started.
String programOf(String program) =>
    Platform.isWindows && program == 'flutter' ? 'flutter.bat' : program;

/// [path] as the ledger and the tests write it, also when Windows has given it.
String withSlashes(String path) =>
    Platform.isWindows ? path.replaceAll(r'\', '/') : path;
