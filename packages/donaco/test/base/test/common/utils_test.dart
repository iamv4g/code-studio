@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('a test fails when an error was reported that it does not expect', () {
    final result = Process.runSync('dart', [
      ...['test', '--reporter=json'],
      'test/base/test/common/reported_errors_fixture.dart',
    ]);
    final names = <int, String>{};
    final errors = <String, String>{};
    for (final line in const LineSplitter().convert('${result.stdout}')) {
      switch (jsonDecode(line)) {
        case {'test': {'id': final int id, 'name': final String name}}:
          names[id] = name;
        case {'testID': final int id, 'error': final String error}:
          errors.update(
            names[id]!,
            (before) => '$before\n$error',
            ifAbsent: () => error,
          );
      }
    }

    // Those that leave a timer have ended by then, and still are the ones to blame.
    expect(errors.keys.toSet(), {
      'errors fails',
      'errors passes and leaves a timer',
      'errors passes and leaves another timer',
      'errors fails by what listens since before',
      'disposables fails too',
      'disposables fails by what comes at its end',
    });
    expect(
      errors['errors fails'],
      allOf(contains('hidden'), contains('reported_errors_fixture.dart')),
    );
    expect(errors['errors passes and leaves a timer'], contains('late'));
    expect(
      errors['disposables fails by what comes at its end'],
      contains('at the end'),
    );
  });
}
