/// The Dart VM can run the method of another command, see `port/notes/vm.md`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  for (final group in ['execute', 'run']) {
    test('each command runs itself, $group', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        '-Dgroup=$group',
        'test/editor/test/browser/commands_in_turns.dart',
      ]);
      expect(result.stderr, '');
      expect('${result.stdout}'.trim(), '3 commands, wrong: {}');
    });
  }
}
