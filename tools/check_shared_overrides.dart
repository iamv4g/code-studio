/// Checks that no call can run the method of another class by a fault of the
/// Dart VM, see `port/notes/vm.md`.
///
/// Usage: dart run tools/check_shared_overrides.dart [DIRECTORY...]
library;

import 'dart:io';

import 'package:code_studio_tools/shared_overrides.dart';

Future<void> main(List<String> arguments) async {
  final found = await findSharedOverrides(
    arguments.isEmpty ? ['packages', 'parity', 'tools'] : arguments,
  );
  for (final (:place, :target, :override, :parameter, :classes) in found) {
    stderr.writeln(
      '$place: call $target through a getter that returns `this`, see '
      'port/notes/vm.md. $override has another type for its parameter '
      '$parameter and belongs to ${classes.length} classes: '
      '${classes.map((name) => name.split('#').last).join(', ')}',
    );
  }
  if (found.isNotEmpty) exit(1);
  stdout.writeln('No call can run the method of another class.');
}
