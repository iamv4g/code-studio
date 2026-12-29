/// Lists the Claude Code sessions of this repository with the tokens in their
/// context, and says which were compacted or wait for an answer, and which have
/// ended and are not removed yet.
///
/// Usage: dart run tools/sessions.dart [--wait]
///
/// With `--wait` it lists them once, then looks every 30 seconds and ends when a
/// session begins to wait. It asks no model, so that it costs no tokens while it
/// runs.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:code_studio_tools/ended_sessions.dart';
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
  final ended = parseEnded(
    await _output('claude', ['agents', '--json', '--all']),
    root: root,
  );
  if (ended.isNotEmpty) {
    stdout.writeln(
      formatEnded({
        for (final EndedSession(:name, :sessionId) in ended)
          name: switch (_transcript(sessionId)) {
            final transcript? => DateTime.now().difference(
              transcript.lastModifiedSync(),
            ),
            null => null,
          },
      }),
    );
  }
  if (arguments.isEmpty) return;
  while (true) {
    await Future<void>.delayed(_kInterval);
    final now = await _read(root);
    final waiting = newlyWaiting(sessions, now);
    if (waiting.isNotEmpty) {
      stdout.writeln('\nNew:\n${formatSessions(waiting)}');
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
  measure: _measure,
);

Future<String> _output(String program, List<String> arguments) async {
  final result = await Process.run(program, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$program ${arguments.join(' ')}: ${result.stderr}');
    exit(1);
  }
  return result.stdout as String;
}

typedef _Measured = ({int end, int? context, bool wasCompacted});

/// What was read of each transcript up to a place in it. They have many
/// megabytes, and `--wait` looks again and again.
final _measured = <String, _Measured>{};

({int? context, bool wasCompacted}) _measure(String id) =>
    switch (_transcript(id)) {
      final transcript? => _measureFile(transcript),
      null => (context: null, wasCompacted: false),
    };

File? _transcript(String id) {
  final environment = Platform.environment;
  final settings =
      environment['CLAUDE_CONFIG_DIR'] ?? '${environment['HOME']}/.claude';
  final projects = Directory('$settings/projects');
  if (projects.existsSync()) {
    for (final project in projects.listSync().whereType<Directory>()) {
      final transcript = File('${project.path}/$id.jsonl');
      if (transcript.existsSync()) return transcript;
    }
  }
  return null;
}

/// Reads what [transcript] has got since the last look.
({int? context, bool wasCompacted}) _measureFile(File transcript) {
  final file = transcript.openSync();
  try {
    final length = file.lengthSync();
    var known = _measured[transcript.path];
    if (known == null || known.end > length) {
      known = (end: 0, context: null, wasCompacted: false);
    }
    file.setPositionSync(known.end);
    final bytes = file.readSync(length - known.end);
    // The last line can be half written.
    final end = bytes.lastIndexOf(0x0a) + 1;
    final lines = const LineSplitter().convert(
      utf8.decode(Uint8List.sublistView(bytes, 0, end), allowMalformed: true),
    );
    final now = _measured[transcript.path] = (
      end: known.end + end,
      context: contextTokens(lines) ?? known.context,
      wasCompacted: known.wasCompacted || lines.any(isCompaction),
    );
    return (context: now.context, wasCompacted: now.wasCompacted);
  } finally {
    file.closeSync();
  }
}
