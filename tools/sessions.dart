/// Lists the Claude Code sessions of this repository with the tokens in their
/// context, and those that are full or wait for an answer.
///
/// Usage: dart run tools/sessions.dart [--wait]
///
/// With `--wait` it lists them once, then looks every 30 seconds and ends when a
/// session becomes full or begins to wait. It asks no model, so that it costs no
/// tokens while it runs.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:code_studio_tools/sessions.dart';

const _kInterval = Duration(seconds: 30);

Future<void> main(List<String> arguments) async {
  if (arguments.any((argument) => argument != '--wait')) {
    stderr.writeln('Usage: dart run tools/sessions.dart [--wait]');
    exit(64);
  }
  final root = await _mainDirectory();
  var sessions = await _read(root);
  stdout.writeln(formatSessions(sessions));
  if (arguments.isEmpty) return;
  while (true) {
    await Future<void>.delayed(_kInterval);
    final now = await _read(root);
    final concerns = newConcerns(sessions, now);
    if (concerns.isNotEmpty) {
      stdout.writeln('\nNew:\n${formatSessions(concerns)}');
      return;
    }
    sessions = now;
  }
}

/// The directory that has the repository itself, also when this runs in one of
/// its worktrees.
Future<String> _mainDirectory() async {
  final common = await _output('git', [
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ]);
  return Directory(common.trim()).parent.path;
}

Future<List<Session>> _read(String root) async => parseSessions(
  await _output('claude', ['agents', '--json']),
  root: root,
  contextOf: _contextOf,
);

Future<String> _output(String program, List<String> arguments) async {
  final result = await Process.run(program, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$program ${arguments.join(' ')}: ${result.stderr}');
    exit(1);
  }
  return result.stdout as String;
}

int? _contextOf(String id) {
  final environment = Platform.environment;
  final settings =
      environment['CLAUDE_CONFIG_DIR'] ?? '${environment['HOME']}/.claude';
  final projects = Directory('$settings/projects');
  if (!projects.existsSync()) return null;
  for (final project in projects.listSync().whereType<Directory>()) {
    final transcript = File('${project.path}/$id.jsonl');
    if (transcript.existsSync()) return _lastContext(transcript);
  }
  return null;
}

/// Reads the end of [transcript], which can have many megabytes, and more of it
/// only while no answer is found.
int? _lastContext(File transcript) {
  final file = transcript.openSync();
  try {
    final length = file.lengthSync();
    for (var size = 1 << 20; ; size *= 4) {
      final start = max(0, length - size);
      file.setPositionSync(start);
      final lines = const LineSplitter().convert(
        utf8.decode(file.readSync(length - start), allowMalformed: true),
      );
      final found = contextTokens(lines);
      if (found != null || start == 0) return found;
    }
  } finally {
    file.closeSync();
  }
}
