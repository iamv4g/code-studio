/// Reads the output of `dart test --reporter=json`.
library;

import 'dart:convert';

/// The paths of the files in which a test failed, and of those whose tests had
/// not ended when the report did.
({Set<String> failed, Set<String> unfinished}) readFailedFiles(
  Iterable<String> report,
) {
  final files = <int, String>{};
  final started = <int, String>{};
  final running = <int, String>{};
  final failed = <String>{};
  for (final line in report) {
    if (!line.startsWith('{')) continue;
    switch (jsonDecode(line)) {
      case {
        'type': 'suite',
        'suite': {'id': final int id, 'path': final String path},
      }:
        files[id] = path;
      case {
        'type': 'testStart',
        'test': {'id': final int id, 'suiteID': final int file},
      }:
        started[id] = running[id] = files[file]!;
      case {'type': 'testDone', 'testID': final int id}:
        running.remove(id);
      // An error can come when its test has ended already.
      case {'type': 'error', 'testID': final int id}:
        failed.add(started[id]!);
    }
  }
  return (failed: failed, unfinished: running.values.toSet());
}

/// The names of the tests that ran and passed, by the path of their file.
///
/// The names come without those of the groups around them. A skipped test is not
/// among them.
Map<String, List<String>> readPassedTests(Iterable<String> report) {
  final files = <int, String>{};
  final groups = <int, String>{};
  final running = <int, ({String file, String name})>{};
  final passed = <String, List<String>>{};
  for (final line in report) {
    if (!line.startsWith('{')) continue;
    switch (jsonDecode(line)) {
      case {
        'type': 'suite',
        'suite': {'id': final int id, 'path': final String path},
      }:
        files[id] = path;
      case {
        'type': 'group',
        'group': {'id': final int id, 'name': final String name},
      }:
        groups[id] = name;
      case {
        'type': 'testStart',
        'test': {
          'id': final int id,
          'name': final String name,
          'suiteID': final int file,
          'groupIDs': final List<Object?> around,
        },
      }:
        // The name of a group has those of the groups around it.
        final group = around.isEmpty ? '' : groups[around.last]!;
        running[id] = (
          file: files[file]!,
          name: group.isEmpty ? name : name.substring(group.length).trimLeft(),
        );
      case {
        'type': 'testDone',
        'testID': final int id,
        'result': 'success',
        'skipped': false,
        // Loading a file counts as a hidden test.
        'hidden': false,
      }:
        final (:file, :name) = running[id]!;
        passed.putIfAbsent(file, () => []).add(name);
    }
  }
  return passed;
}
