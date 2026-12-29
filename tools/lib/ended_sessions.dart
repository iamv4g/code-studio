/// Decides which ended Claude Code sessions of this repository can go, with
/// their worktrees and their folders for temporary files.
library;

import 'dart:convert';

/// How long an ended session stays when nobody says that its successor has taken
/// over.
const kGrace = Duration(hours: 1);

/// After this time an ended session that is still there needs somebody.
const kOverdue = Duration(hours: 24);

/// A port or infrastructure session without a process.
class const EndedSession({
  /// What `claude rm` takes, and the name of its folder under `jobs`.
  required final String id,

  /// The name of its transcript.
  required final String sessionId,

  /// Its name, which is also that of its worktree.
  required final String name,

  /// Why the worktree with its name may not be its own, or null.
  required final String? doubt,
});

/// The ended sessions in the output of `claude agents --json --all` that belong
/// to [root]. Those that the owner opened in a window are never among them.
List<EndedSession> parseEnded(String json, {required String root}) {
  final entries = jsonDecode(json) as List<Object?>;
  final names = [
    for (final entry in entries)
      if (entry case {'name': final String name}) name,
  ];
  return [
    for (final entry in entries)
      if (entry
          case {
            'kind': 'background',
            'id': final String id,
            'sessionId': final String sessionId,
            'name': final String name,
            'cwd': final String directory,
            'state': 'done' || 'stopped',
          }
          when entry['pid'] == null &&
              (directory == root || directory.startsWith('$root/')) &&
              _ownName.hasMatch(name))
        EndedSession(
          id: id,
          sessionId: sessionId,
          name: name,
          doubt: names.where((other) => other == name).length > 1
              ? 'another session has its name'
              : _isElsewhere(directory, root: root, name: name)
              ? 'it worked in $directory'
              : null,
        ),
  ];
}

/// Whether [directory] is in a worktree of a session with another name.
bool _isElsewhere(
  String directory, {
  required String root,
  required String name,
}) {
  final worktrees = '$root/.claude/worktrees/';
  return directory.startsWith(worktrees) &&
      directory.substring(worktrees.length).split('/').first != name;
}

/// Whether [text], a transcript or a note, names the folder for temporary files
/// or the worktree of [session], or something in them. A list of all worktrees
/// names every one of them and does not count.
bool namesFolderOf(EndedSession session, String text) => RegExp(
  '(?:jobs/${session.id}|worktrees/${session.name})'
  r'(?![\w-])(?! +[0-9a-f]{7,40}\b)(?!(?:\n|\\n)HEAD [0-9a-f]{40})',
).hasMatch(text);

/// The names that `port/coordinator.md` gives. They become a path, so nothing
/// else passes.
final _ownName = RegExp(r'^CS-(Port|Infra)-[A-Za-z0-9-]+$');

/// What was found out about an ended session. A question that could not be
/// answered is null or true in the way that keeps the session.
class const Findings({
  /// When its transcript was last written.
  required final DateTime? lastWritten,

  /// Whether git lists its worktree.
  required final bool hasWorktree,

  /// The branch that its worktree still holds.
  required final String? branch,

  /// Whether its worktree has changes that are in no commit.
  required final bool hasChanges,

  /// Whether the commit of its worktree is on `main`, itself or in a pull
  /// request that is there.
  required final bool isMerged,

  /// Worktrees of the repository inside its folder for temporary files.
  required final List<String> innerWorktrees,

  /// Processes, running sessions and notes that use one of its two folders,
  /// without the processes that [leftoverRoot] knows: those end with it.
  required final List<String> users,

  /// The text of a file `KEEP` in its folder for temporary files.
  required final String? keepNote,
});

/// Why the session has to stay, or null when it can go. [isTakenOver] says that
/// its successor works, so that it need not wait for [kGrace].
String? reasonToKeep(
  Findings findings, {
  required DateTime now,
  bool isTakenOver = false,
}) => switch (findings) {
  Findings(keepNote: final note?) =>
    'KEEP: ${note.trim().isEmpty ? 'no reason given' : note.trim()}',
  Findings(lastWritten: null) => 'its transcript is not found',
  Findings(:final lastWritten?)
      when !isTakenOver && now.difference(lastWritten) < kGrace =>
    'ended less than ${kGrace.inMinutes} minutes ago',
  Findings(hasWorktree: false) => 'no worktree has its name',
  Findings(:final branch?) => 'its worktree still holds $branch',
  Findings(hasChanges: true) => 'its worktree has changes in no commit',
  Findings(isMerged: false) => 'its commit is in no pull request on main',
  Findings(innerWorktrees: [final path, ...]) => 'has a worktree at $path',
  Findings(users: [final user, ...]) => 'in use by $user',
  _ => null,
};

/// The worktrees in the output of `git worktree list --porcelain`, by path.
Map<String, ({String commit, String? branch})> parseWorktrees(String text) => {
  for (final block in text.split('\n\n'))
    if (_field(block, 'worktree') case final path?)
      if (_field(block, 'HEAD') case final commit?)
        path: (
          commit: commit,
          branch: _field(block, 'branch')?.replaceFirst('refs/heads/', ''),
        ),
};

String? _field(String block, String name) {
  for (final line in block.split('\n')) {
    if (line.startsWith('$name ')) return line.substring(name.length + 1);
  }
  return null;
}

/// A process with the id of its parent and the path of its program. [age] is in
/// the form of `ps`.
typedef MachineProcess = ({int parent, String age, String program});

/// The processes in the output of `ps -axo pid=,ppid=,etime=,comm=`, by id.
Map<int, MachineProcess> parseProcesses(String text) => {
  for (final line in const LineSplitter().convert(text))
    if (_process.firstMatch(line) case final match?)
      int.parse(match[1]!): (
        parent: int.parse(match[2]!),
        age: match[3]!,
        program: match[4]!,
      ),
};

final _process = RegExp(r'^\s*(\d+)\s+(\d+)\s+(\S+)\s+(.+?)\s*$');

/// The process that keeps [id] running although whoever began it is gone: the
/// one at its top, when that has no parent any more and its program lies in one
/// of [folders]. Null when there is none, and then somebody can still need it.
///
/// A trial that is cut off leaves its browser behind in this way. An application
/// with a window has no parent either when the owner has opened it, so nothing
/// inside a bundle of macOS counts.
int? leftoverRoot(
  int id,
  Map<int, MachineProcess> processes, {
  required List<String> folders,
}) {
  var top = id;
  final seen = <int>{};
  while (seen.add(top)) {
    final process = processes[top];
    if (process == null || process.program.contains('.app/')) return null;
    if (process.parent == 1) {
      final isOwn = folders.any((f) => process.program.startsWith('$f/'));
      return isOwn ? top : null;
    }
    top = process.parent;
  }
  return null;
}

/// The local branches that hold nothing of their own and that nobody needs, of
/// [branches] with their commits.
///
/// [isMerged] says whether a commit is on `main`, itself or in a pull request.
/// [held] are the branches that a worktree has, [sessions] the names of all
/// sessions that still exist, and [transcripts] those of the running ones: they
/// can need the name for a rebase after the merge.
List<String> branchesToDelete(
  Map<String, String> branches, {
  required bool Function(String commit) isMerged,
  required Set<String> held,
  required Set<String> sessions,
  required Iterable<String> transcripts,
}) => [
  for (final MapEntry(key: name, value: commit) in branches.entries)
    if (name != 'main' &&
        !held.contains(name) &&
        isMerged(commit) &&
        // Claude Code makes one of these for each worktree.
        !sessions.any((session) => name == 'worktree-$session') &&
        !transcripts.any((text) => _namesBranch(name, text)))
      name,
];

bool _namesBranch(String name, String text) =>
    RegExp('${RegExp.escape(name)}(?![\\w/-])').hasMatch(text);

/// The line that names the ended sessions, with the time since the end of each,
/// or null for an unknown one.
String formatEnded(Map<String, Duration?> sessions) {
  final overdue = [
    for (final MapEntry(key: name, value: time) in sessions.entries)
      if (time == null || time >= kOverdue) name,
  ];
  return [
    'Ended and not removed, see tools/clean_sessions.dart: '
        '${[for (final MapEntry(key: name, value: time) in sessions.entries) '$name (${time == null ? '?' : '${time.inHours} h'})'].join(', ')}',
    if (overdue.isNotEmpty)
      'Settle what keeps them, or tell the owner: ${overdue.join(', ')}',
  ].join('\n');
}
