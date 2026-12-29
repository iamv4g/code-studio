/// Lists the ended Claude Code sessions of this repository and says of each
/// whether it can go, or why it has to stay.
///
/// Usage: dart run tools/clean_sessions.dart [--remove [NAME]|--hook]
///
/// With `--remove` it removes those that can go with `claude rm`, which deletes
/// the worktree and the folder for temporary files and keeps the conversation.
/// It never forces: what `claude rm` refuses stays. NAME is one session whose
/// successor has taken over: it need not have ended a while ago, and all other
/// conditions hold for it too. When it stays, the exit code is 1. `--hook` removes like `--remove`, at most once an
/// hour, and prints only what a hook of Claude Code shows.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/ended_sessions.dart';

const _kHookInterval = Duration(hours: 1);

Future<void> main(List<String> arguments) async {
  final (:remove, :isHook, :only) = switch (arguments) {
    [] => (remove: false, isHook: false, only: null),
    ['--remove'] => (remove: true, isHook: false, only: null),
    ['--remove', final name] => (remove: true, isHook: false, only: name),
    ['--hook'] => (remove: true, isHook: true, only: null),
    _ => _usage(),
  };
  final common = (await _output('git', [
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ])).trim();
  if (!remove) return _clean(Directory(common).parent.path, remove: false);

  // One at a time, and for the hook also the time of the last run.
  final stamp = File('$common/clean-sessions');
  final last = stamp.existsSync() ? stamp.lastModifiedSync() : null;
  if (isHook &&
      last != null &&
      DateTime.now().difference(last) < _kHookInterval) {
    return;
  }
  final lock = stamp.openSync(mode: FileMode.append);
  try {
    lock.lockSync();
  } on FileSystemException {
    if (isHook) return;
    stderr.writeln('Another run is at work, try again.');
    exit(1);
  }
  try {
    stamp.setLastModifiedSync(DateTime.now());
    await _clean(
      Directory(common).parent.path,
      remove: true,
      isHook: isHook,
      only: only,
    );
  } finally {
    lock.closeSync();
  }
}

Never _usage() {
  stderr.writeln(
    'Usage: dart run tools/clean_sessions.dart [--remove [NAME]|--hook]',
  );
  exit(64);
}

Future<void> _clean(
  String root, {
  required bool remove,
  bool isHook = false,
  String? only,
}) async {
  // Without it a pull request that was merged just now is unknown, and its
  // session stays.
  await Process.run('git', ['-C', root, 'fetch', '--quiet', 'origin', 'main']);
  final ended = [
    for (final session in await _readEnded(root))
      if (only == null || session.name == only) session,
  ];
  if (ended.isEmpty) {
    if (only != null) {
      stderr.writeln('No ended session has the name $only.');
      exitCode = 1;
    }
    return;
  }
  final machine = await _Machine.look(root);
  final news = <String>[];
  Future<String?> reasonOf(_Machine machine, EndedSession session) async =>
      session.doubt ??
      reasonToKeep(
        await machine.findings(session),
        now: DateTime.now(),
        isTakenOver: only != null,
      );

  final reasons = await [
    for (final session in ended) reasonOf(machine, session),
  ].wait;
  for (final (index, session) in ended.indexed) {
    var reason = reasons[index];
    if (remove && reason == null) {
      // The removals before this one can have taken a while, and somebody can
      // have opened the session again.
      final now = (await _readEnded(root)).where((s) => s.id == session.id);
      reason = now.isEmpty
          ? 'it runs again'
          : await reasonOf(await _Machine.look(root), now.single);
    }
    final name = '${session.name} (${session.id})';
    if (reason != null) {
      if (!isHook) stdout.writeln('stays    $name: $reason');
      if (only != null) exitCode = 1;
    } else if (!remove) {
      stdout.writeln('can go   $name');
    } else {
      final refusal = await machine.remove(session);
      news.add(refusal == null ? 'removed  $name' : 'refused  $name: $refusal');
      if (!isHook) stdout.writeln(news.last);
      if (refusal != null) exitCode = 1;
    }
  }
  if (isHook && news.isNotEmpty) {
    stdout.writeln(
      jsonEncode({'systemMessage': 'Ended sessions:\n${news.join('\n')}'}),
    );
  }
}

Future<List<EndedSession>> _readEnded(String root) async => parseEnded(
  await _output('claude', ['agents', '--json', '--all']),
  root: root,
);

/// What this machine and GitHub know at one moment.
class _Machine._({
  required final String _root,
  required final String _settings,
  required final Map<String, ({String commit, String? branch})> _worktrees,

  /// The files that processes have open, their directories and programs, by the
  /// name of the process.
  required final List<({String process, String path})> _openFiles,

  /// The transcripts of the running port sessions and the notes of the project,
  /// by the name that a reason gives them.
  required final Map<String, String> _texts,
}) {
  static Future<_Machine> look(String root) async {
    final environment = Platform.environment;
    final settings =
        environment['CLAUDE_CONFIG_DIR'] ?? '${environment['HOME']}/.claude';
    final running = [
      for (final entry in jsonDecode(
        await _output('claude', ['agents', '--json']),
      ) as List<Object?>)
        if (entry case {
          'kind': 'background',
          'sessionId': final String id,
          'name': final String name,
        })
          (id: id, name: name),
    ];
    final machine = _Machine._(
      root: root,
      settings: settings,
      worktrees: parseWorktrees(
        await _output('git', ['-C', root, 'worktree', 'list', '--porcelain']),
      ),
      openFiles: await _readOpenFiles(),
      texts: {},
    );
    for (final (:id, :name) in running) {
      final transcript = machine._transcript(id);
      if (transcript != null) {
        machine._texts[name] = _read(transcript);
      }
    }
    final project = root.replaceAll(RegExp('[^A-Za-z0-9]'), '-');
    final notes = Directory('$settings/projects/$project/memory');
    if (notes.existsSync()) {
      for (final note in notes.listSync().whereType<File>()) {
        if (note.path.endsWith('.md')) {
          machine._texts['the note ${note.uri.pathSegments.last}'] = _read(
            note,
          );
        }
      }
    }
    return machine;
  }

  static String _read(File file) =>
      utf8.decode(file.readAsBytesSync(), allowMalformed: true);

  static Future<List<({String process, String path})>> _readOpenFiles() async {
    // It ends with an error when it may not look into one process.
    final result = await Process.run('lsof', ['-n', '-P', '-Fcn']);
    final text = result.stdout as String;
    if (text.isEmpty) {
      stderr.writeln('lsof: ${result.stderr}');
      exit(1);
    }
    var process = '';
    final files = <({String process, String path})>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.startsWith('c')) {
        process = line.substring(1);
      } else if (line.startsWith('n/')) {
        files.add((process: process, path: line.substring(1)));
      }
    }
    return files;
  }

  File? _transcript(String sessionId) {
    final projects = Directory('$_settings/projects');
    if (!projects.existsSync()) return null;
    for (final project in projects.listSync().whereType<Directory>()) {
      final file = File('${project.path}/$sessionId.jsonl');
      if (file.existsSync()) return file;
    }
    return null;
  }

  String _worktree(EndedSession session) =>
      '$_root/.claude/worktrees/${session.name}';

  String _folder(EndedSession session) => '$_settings/jobs/${session.id}';

  Future<Findings> findings(EndedSession session) async {
    final path = _worktree(session);
    final folder = _folder(session);
    final worktree = _worktrees[path];
    final keep = File('$folder/tmp/KEEP');
    return Findings(
      lastWritten: _transcript(session.sessionId)?.lastModifiedSync(),
      hasWorktree: worktree != null,
      branch: worktree?.branch,
      hasChanges:
          worktree == null ||
          (await _output('git', [
            '-C',
            path,
            'status',
            '--porcelain',
          ])).isNotEmpty,
      isMerged: worktree != null && await _isMerged(worktree.commit),
      innerWorktrees: [
        for (final other in _worktrees.keys)
          if (other.startsWith('$folder/') || other.startsWith('$path/')) other,
      ],
      users: [
        for (final (:process, path: open) in _openFiles)
          if (open == path ||
              open == folder ||
              open.startsWith('$path/') ||
              open.startsWith('$folder/'))
            'the process $process',
        for (final MapEntry(key: name, value: text) in _texts.entries)
          if (namesFolderOf(session, text)) name,
      ],
      keepNote: keep.existsSync() ? keep.readAsStringSync() : null,
    );
  }

  Future<bool> _isMerged(String commit) async {
    if (await _isOnMain(commit)) return true;
    // A pull request is squashed, so its own commits are not on `main`. GitHub
    // does not know a commit that was never pushed, which is an error here.
    final merged = await _api(
      'commits/$commit/pulls',
      '.[] | select(.merged_at != null) | .head.sha + " " + .merge_commit_sha',
    );
    for (final line in merged) {
      final [head, result] = line.split(' ');
      // It can have been merged into another branch only. Its base does not tell
      // that: the requests of a stack keep theirs and are on `main`.
      if (!await _isOnMain(result)) continue;
      if (head == commit) return true;
      // Commits can have come on top of it. Those that a rebase dropped are not
      // below the head.
      final place = await _api('compare/$commit...$head', '.status');
      if (place case ['ahead']) return true;
    }
    return false;
  }

  Future<bool> _isOnMain(String commit) async {
    final result = await Process.run('git', [
      '-C',
      _root,
      'merge-base',
      '--is-ancestor',
      commit,
      'origin/main',
    ]);
    return result.exitCode == 0;
  }

  /// The lines that [filter] takes from an answer of GitHub, none on an error.
  Future<List<String>> _api(String path, String filter) async {
    final result = await Process.run('gh', [
      'api',
      'repos/{owner}/{repo}/$path',
      '--jq',
      filter,
    ], workingDirectory: _root);
    if (result.exitCode != 0) return const [];
    return const LineSplitter().convert((result.stdout as String).trim());
  }

  /// Removes [session], and returns why that was refused, or null.
  Future<String?> remove(EndedSession session) async {
    // They lead to the main directory, whose files have to stay.
    final links = {
      for (final name in const ['upstream', 'parity/node_modules'])
        if (Link('${_worktree(session)}/$name') case final link
            when link.existsSync())
          link: link.targetSync(),
    };
    for (final link in links.keys) {
      link.deleteSync();
    }
    final result = await Process.run('claude', [
      'rm',
      session.id,
    ], workingDirectory: _root);
    if (result.exitCode == 0 && !Directory(_worktree(session)).existsSync()) {
      return null;
    }
    for (final MapEntry(key: link, value: target) in links.entries) {
      if (link.parent.existsSync()) link.createSync(target);
    }
    return '${result.stdout}${result.stderr}'.trim().replaceAll('\n', ' ');
  }
}

Future<String> _output(String program, List<String> arguments) async {
  final result = await Process.run(program, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$program ${arguments.join(' ')}: ${result.stderr}');
    exit(1);
  }
  return result.stdout as String;
}
