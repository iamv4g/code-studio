/// Lists the ended Claude Code sessions of this repository and says of each
/// whether it can go, or why it has to stay.
///
/// Usage: dart run tools/clean_sessions.dart [--remove [NAME]|--hook]
///
/// With `--remove` it removes those that can go with `claude rm`, which deletes
/// the worktree and the folder for temporary files and keeps the conversation.
/// It never forces: what `claude rm` refuses stays. NAME is one session whose
/// successor has taken over: it need not have ended a while ago, and all other
/// conditions hold for it too. When it stays, the exit code is 1.
///
/// Before that it ends the processes that a session has left behind, and
/// afterwards it deletes the local branches that are merged and that nobody
/// needs.
///
/// `--hook` removes like `--remove`, at most once an hour, and prints only what
/// a hook of Claude Code shows. Once a day it also names what has stayed for
/// longer than that, so that nothing stays unnoticed.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/ended_sessions.dart';

const _kHookInterval = Duration(hours: 1);
const _kNoticeInterval = Duration(hours: 24);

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
  if (!remove) {
    await _clean(Directory(common).parent.path, remove: false);
    return;
  }

  // One at a time, and for the hook also the time of the last run. Nothing but
  // the lock may open this file.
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
    final now = DateTime.now();
    stamp.setLastModifiedSync(now);
    // Not in the locked file: a process loses its lock with the first of its
    // descriptors of that file that it closes.
    final notice = File('$common/clean-sessions-notice');
    final told = notice.existsSync() ? notice.lastModifiedSync() : null;
    final isNoticeDue =
        told == null || now.difference(told) >= _kNoticeInterval;
    final hasTold = await _clean(
      Directory(common).parent.path,
      remove: true,
      isHook: isHook,
      only: only,
      isNoticeDue: isNoticeDue,
    );
    if (hasTold) notice.writeAsStringSync('$now\n');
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

/// Returns whether it has told the owner of the sessions that are overdue.
Future<bool> _clean(
  String root, {
  required bool remove,
  bool isHook = false,
  String? only,
  bool isNoticeDue = false,
}) async {
  // Without it a pull request that was merged just now is unknown, and its
  // session stays.
  await Process.run('git', ['-C', root, 'fetch', '--quiet', 'origin', 'main']);
  final ended = [
    for (final session in await _readEnded(root))
      if (only == null || session.name == only) session,
  ];
  if (ended.isEmpty && only != null) {
    stderr.writeln('No ended session has the name $only.');
    exitCode = 1;
    return false;
  }
  final merged = await _readMerged(root);
  final machine = await _Machine.look(root, merged);
  final news = <String>[];
  final overdue = <String>[];
  void tell(String line) {
    if (!isHook) stdout.writeln(line);
  }

  Future<_Verdict> judge(_Machine machine, EndedSession session) async {
    final findings = await machine.findings(session);
    return (
      reason:
          session.doubt ??
          reasonToKeep(
            findings,
            now: DateTime.now(),
            isTakenOver: only != null,
          ),
      ended: findings.lastWritten,
    );
  }

  final verdicts = await [for (final session in ended) judge(machine, session)]
      .wait;
  for (final (index, session) in ended.indexed) {
    var (:reason, ended: time) = verdicts[index];
    final name = '${session.name} (${session.id})';
    if (remove && reason == null) {
      // The removals before this one can have taken a while, and somebody can
      // have opened the session again.
      Future<String?> lookAgain() async {
        final now = (await _readEnded(root)).where((s) => s.id == session.id);
        if (now.isEmpty) return 'it runs again';
        final machine = await _Machine.look(root, merged);
        final (:reason, ended: _) = await judge(machine, now.single);
        if (reason != null) return reason;
        final leftovers = machine.leftovers(session);
        if (leftovers.isEmpty) return null;
        leftovers.keys.forEach(Process.killPid);
        final programs = leftovers.values.toSet().join(', ');
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final still = await _readProcesses();
          if (!leftovers.keys.any(still.containsKey)) {
            news.add('ended    ${leftovers.length} left by $name: $programs');
            tell(news.last);
            return lookAgain();
          }
        }
        return 'what it left does not end: $programs';
      }

      reason = await lookAgain();
    }
    if (reason != null) {
      final line = 'stays    $name: $reason';
      tell(line);
      if (time == null || DateTime.now().difference(time) >= kOverdue) {
        overdue.add(line);
      }
      if (only != null) exitCode = 1;
    } else if (!remove) {
      tell('can go   $name');
      for (final program in machine.leftovers(session).values) {
        tell('         and ends with it: $program');
      }
    } else {
      final refusal = await machine.remove(session);
      news.add(refusal == null ? 'removed  $name' : 'refused  $name: $refusal');
      tell(news.last);
      if (refusal != null) exitCode = 1;
    }
  }

  news.addAll(
    await _cleanBranches(
      root,
      merged,
      // After a removal the worktrees are others.
      remove ? await _Machine.look(root, merged) : machine,
      remove: remove,
      tell: tell,
    ),
  );
  final isTold = isHook && isNoticeDue && overdue.isNotEmpty;
  final lines = [...news, if (isTold) ...overdue];
  if (isHook && lines.isNotEmpty) {
    stdout.writeln(
      jsonEncode({'systemMessage': 'Ended sessions:\n${lines.join('\n')}'}),
    );
  }
  return isTold;
}

typedef _Verdict = ({String? reason, DateTime? ended});

/// Deletes the merged branches that nobody needs, and returns what it did.
Future<List<String>> _cleanBranches(
  String root,
  _Merged merged,
  _Machine machine, {
  required bool remove,
  required void Function(String line) tell,
}) async {
  final branches = {
    for (final line in const LineSplitter().convert(
      await _output('git', [
        '-C',
        root,
        'for-each-ref',
        '--format=%(objectname) %(refname:lstrip=2)',
        'refs/heads',
      ]),
    ))
      line.substring(41): line.substring(0, 40),
  };
  final all = jsonDecode(
    await _output('claude', ['agents', '--json', '--all']),
  ) as List<Object?>;
  final names = branchesToDelete(
    branches,
    isMerged: merged.commits.contains,
    held: {
      for (final (commit: _, :branch) in machine._worktrees.values) ?branch,
    },
    sessions: {
      for (final entry in all)
        if (entry case {'name': final String name}) name,
    },
    transcripts: machine._sessions.values,
  );
  final news = <String>[];
  for (final name in names) {
    final commit = branches[name]!.substring(0, 8);
    if (!remove) {
      tell('can go   the branch $name ($commit)');
      continue;
    }
    // It refuses a branch that a worktree has taken meanwhile.
    final result = await Process.run('git', ['-C', root, 'branch', '-D', name]);
    if (result.exitCode == 0) {
      news.add('deleted  the branch $name ($commit)');
      tell(news.last);
    }
  }
  final own = branches.values.where(
    (commit) => !merged.commits.contains(commit),
  );
  if (own.isNotEmpty) {
    tell(
      'stay     ${own.length} branches with commits that are in no pull request '
      'on main',
    );
  }
  return news;
}

Future<List<EndedSession>> _readEnded(String root) async => parseEnded(
  await _output('claude', ['agents', '--json', '--all']),
  root: root,
);

Future<Map<int, MachineProcess>> _readProcesses() async =>
    parseProcesses(await _output('ps', ['-axo', 'pid=,ppid=,etime=,comm=']));

/// The commits on `main` and those of the pull requests that are there, and the
/// numbers of these by their heads. A pull request is squashed, so its own
/// commits are not on `main`.
typedef _Merged = ({Set<String> commits, Map<String, int> requests});

Future<_Merged> _readMerged(String root) async {
  Future<List<String>> git(List<String> arguments, List<String> input) async {
    final process = await Process.start('git', ['-C', root, ...arguments]);
    process.stdin.writeAll(input, '\n');
    final (output, _, _) = await (
      process.stdout.transform(utf8.decoder).join(),
      process.stderr.drain<void>(),
      process.stdin.close(),
    ).wait;
    if (await process.exitCode != 0) {
      stderr.writeln('git ${arguments.join(' ')} failed');
      exit(1);
    }
    return const LineSplitter().convert(output);
  }

  final main = {
    ...await git(['rev-list', '--stdin'], ['origin/main']),
  };
  // Without an answer only what is on `main` itself counts.
  final requests = await Process.run('gh', [
    'pr',
    'list',
    '--state=merged',
    '--limit=1000',
    '--json=number,headRefOid,mergeCommit',
  ], workingDirectory: root);
  if (requests.exitCode != 0) {
    return (commits: main, requests: const <String, int>{});
  }
  final heads = {
    for (final entry in jsonDecode(requests.stdout as String) as List<Object?>)
      // It can have been merged into another branch only. Its base does not tell
      // that: the requests of a stack keep theirs and are on `main`.
      if (entry
          case {
            'number': final int number,
            'headRefOid': final String head,
            'mergeCommit': {'oid': final String result},
          }
          when main.contains(result))
        head: number,
  };
  Future<Set<String>> known() async => {
    for (final line in await git([
      'cat-file',
      '--batch-check',
    ], heads.keys.toList()))
      if (line.split(' ') case [final head, 'commit', _]) head,
  };
  var here = await known();
  final missing = [
    for (final MapEntry(key: head, value: number) in heads.entries)
      if (!here.contains(head)) 'refs/pull/$number/head',
  ];
  if (missing.isNotEmpty) {
    await Process.run('git', [
      '-C',
      root,
      'fetch',
      '--quiet',
      'origin',
      ...missing,
    ]);
    here = await known();
  }
  return (
    commits: {
      ...main,
      ...await git(['rev-list', '--stdin'], [...here, '^origin/main']),
    },
    requests: {for (final head in here) head: heads[head]!},
  );
}

/// What this machine knows at one moment.
class _Machine._({
  required final String _root,
  required final String _settings,
  required final _Merged _merged,
  required final Map<String, ({String commit, String? branch})> _worktrees,
  required final Map<int, MachineProcess> _processes,

  /// The files that processes have open, their directories and programs.
  required final List<({int process, String path})> _openFiles,

  /// The transcripts of the running port sessions by their names.
  required final Map<String, String> _sessions,

  /// The notes of the project by their names.
  required final Map<String, String> _notes,
}) {
  static Future<_Machine> look(String root, _Merged merged) async {
    final environment = Platform.environment;
    final settings =
        environment['CLAUDE_CONFIG_DIR'] ?? '${environment['HOME']}/.claude';
    final project = root.replaceAll(RegExp('[^A-Za-z0-9]'), '-');
    final notes = Directory('$settings/projects/$project/memory');
    final running = jsonDecode(await _output('claude', ['agents', '--json']));
    return _Machine._(
      root: root,
      settings: settings,
      merged: merged,
      worktrees: parseWorktrees(
        await _output('git', ['-C', root, 'worktree', 'list', '--porcelain']),
      ),
      openFiles: await _readOpenFiles(),
      processes: await _readProcesses(),
      sessions: {
        for (final entry in running as List<Object?>)
          if (entry case {
            'kind': 'background',
            'sessionId': final String id,
            'name': final String name,
          })
            if (_transcriptIn(settings, id) case final transcript?)
              name: _read(transcript),
      },
      notes: {
        if (notes.existsSync())
          for (final note in notes.listSync().whereType<File>())
            if (note.path.endsWith('.md'))
              note.uri.pathSegments.last: _read(note),
      },
    );
  }

  static String _read(File file) =>
      utf8.decode(file.readAsBytesSync(), allowMalformed: true);

  static Future<List<({int process, String path})>> _readOpenFiles() async {
    // It ends with an error when it may not look into one process.
    final result = await Process.run('lsof', ['-n', '-P', '-Fpn']);
    final text = result.stdout as String;
    if (text.isEmpty) {
      stderr.writeln('lsof: ${result.stderr}');
      exit(1);
    }
    var process = 0;
    final files = <({int process, String path})>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.startsWith('p')) {
        process = int.parse(line.substring(1));
      } else if (line.startsWith('n/')) {
        files.add((process: process, path: line.substring(1)));
      }
    }
    return files;
  }

  static File? _transcriptIn(String settings, String sessionId) {
    final projects = Directory('$settings/projects');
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

  /// The processes that use a folder of [session].
  Set<int> _holders(EndedSession session) {
    final folders = [_worktree(session), _folder(session)];
    return {
      for (final (:process, :path) in _openFiles)
        if (folders.any((f) => path == f || path.startsWith('$f/'))) process,
    };
  }

  int? _leftoverRoot(EndedSession session, int process) => leftoverRoot(
    process,
    _processes,
    folders: [_worktree(session), _folder(session)],
  );

  /// What [session] has left running, by the ids of the processes to end.
  Map<int, String> leftovers(EndedSession session) {
    final roots = {
      for (final holder in _holders(session)) ?_leftoverRoot(session, holder),
    };
    return {for (final root in roots) root: _describe(root)};
  }

  String _describe(int id) => switch (_processes[id]) {
    (:final program, :final age, parent: _) =>
      '${program.split('/').last} ($id, for $age)',
    null => '$id',
  };

  Future<Findings> findings(EndedSession session) async {
    final path = _worktree(session);
    final folder = _folder(session);
    final worktree = _worktrees[path];
    final keep = File('$folder/tmp/KEEP');
    return Findings(
      lastWritten: _transcriptIn(
        _settings,
        session.sessionId,
      )?.lastModifiedSync(),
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
      isMerged: worktree != null && _merged.commits.contains(worktree.commit),
      innerWorktrees: [
        for (final other in _worktrees.keys)
          if (other.startsWith('$folder/') || other.startsWith('$path/')) other,
      ],
      users: [
        for (final holder in _holders(session))
          if (_leftoverRoot(session, holder) == null)
            'the process ${_describe(holder)}',
        for (final MapEntry(key: name, value: text) in _sessions.entries)
          if (namesFolderOf(session, text)) name,
        for (final MapEntry(key: name, value: text) in _notes.entries)
          if (namesFolderOf(session, text)) 'the note $name',
      ],
      keepNote: keep.existsSync() ? keep.readAsStringSync() : null,
    );
  }

  /// Fetches the merged pull request that has [commit] from GitHub, and returns
  /// the reference that holds it here. Null for a commit on `main`.
  ///
  /// `claude rm` refuses a worktree whose commit is on no remote as far as this
  /// machine knows, and the branch of a merged pull request is gone on GitHub.
  /// The request itself keeps its commits there for good.
  Future<String?> _fetchRequestOf(String commit) async {
    Future<bool> isIn(String tip) async =>
        (await _git(['merge-base', '--is-ancestor', commit, tip])).exitCode ==
        0;
    if (await isIn('origin/main')) return null;
    // Its own head first: that is the usual case.
    final requests = _merged.requests;
    for (final head in [
      if (requests.containsKey(commit)) commit,
      ...requests.keys,
    ]) {
      if (!await isIn(head)) continue;
      final name = 'pull/${requests[head]}/head';
      final reference = 'refs/remotes/origin/$name';
      await _git(['fetch', '--quiet', 'origin', '+refs/$name:$reference']);
      return reference;
    }
    return null;
  }

  Future<ProcessResult> _git(List<String> arguments) =>
      Process.run('git', ['-C', _root, ...arguments]);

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
    final proof = await _fetchRequestOf(_worktrees[_worktree(session)]!.commit);
    final result = await Process.run('claude', [
      'rm',
      session.id,
    ], workingDirectory: _root);
    if (proof != null) await _git(['update-ref', '-d', proof]);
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
