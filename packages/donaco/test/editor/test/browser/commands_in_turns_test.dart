/// The Dart VM can run the method of another command, see `port/notes/vm.md`.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';

void main() {
  // `dart test` runs in the package, `tools/mutate.dart` in the root.
  final library = Isolate.resolvePackageUriSync(.parse('package:donaco/'))!;
  final program = library
      .resolve('../test/editor/test/browser/commands_in_turns.dart')
      .toFilePath();

  for (final group in ['execute', 'run']) {
    test('each command runs itself, $group', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        '-Dgroup=$group',
        program,
      ]);
      expect(result.stderr, '');
      expect('${result.stdout}'.trim(), '3 commands, wrong: {}');
    });
  }
}
