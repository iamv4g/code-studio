@TestOn('posix')
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/process_tree.dart';
import 'package:test/test.dart';

/// Whether a process still runs. One that has ended may be listed as a zombie
/// until its parent has asked for it.
Future<bool> _isRunning(int pid) async {
  final result = await Process.run('ps', ['-o', 'stat=', '-p', '$pid']);
  final state = (result.stdout as String).trim();
  return state.isNotEmpty && !state.startsWith('Z');
}

void main() {
  test('ends a program with those that it has started, and no other', () async {
    final other = await Process.start('sleep', ['60']);
    addTearDown(other.kill);
    // As `flutter test`: the shell in the middle starts what takes long.
    final root = await Process.start('sh', [
      '-c',
      r"sh -c 'sleep 60 & echo $!; wait' & echo $!; wait",
    ]);
    addTearDown(root.kill);
    final pids = await root.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .map(int.parse)
        .take(2)
        .toList();
    for (final pid in [root.pid, ...pids]) {
      expect(await _isRunning(pid), isTrue);
    }

    final tree = await ProcessTree.read(root.pid);
    expect(tree.largest, greaterThan(0));
    tree.kill();
    await root.exitCode.timeout(const Duration(seconds: 10));
    for (var i = 0; i < 100 && await _isRunning(pids.last); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    for (final pid in [root.pid, ...pids]) {
      expect(await _isRunning(pid), isFalse);
    }
    expect(await _isRunning(other.pid), isTrue);
  });
}
