/// Ends a program with all that it has started.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// A process and all that it has started. `flutter test` runs the tests in a
/// process of its own, which goes on in a loop when only its parent is ended.
class ProcessTree(final List<({int pid, int memory})> _processes) {
  static Future<ProcessTree> read(int root) async {
    final table = await Process.run('ps', ['-axo', 'pid=,ppid=,rss=']);
    final children = <int, List<int>>{};
    final memory = <int, int>{};
    for (final line in const LineSplitter().convert(table.stdout as String)) {
      final [pid, parent, size] = [
        for (final cell in line.trim().split(RegExp(r'\s+'))) int.parse(cell),
      ];
      (children[parent] ??= []).add(pid);
      memory[pid] = size;
    }
    final found = <({int pid, int memory})>[];
    void add(int pid) {
      children[pid]?.forEach(add);
      found.add((pid: pid, memory: memory[pid] ?? 0));
    }

    add(root);
    return ProcessTree(found);
  }

  /// What the largest process takes, in kilobytes.
  int get largest =>
      _processes.map((process) => process.memory).reduce((a, b) => max(a, b));

  void kill() {
    for (final (:pid, memory: _) in _processes) {
      Process.killPid(pid, ProcessSignal.sigkill);
    }
  }
}
