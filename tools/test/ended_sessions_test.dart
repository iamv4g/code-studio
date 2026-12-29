import 'dart:convert';

import 'package:code_studio_tools/ended_sessions.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 29, 12);

  Map<String, Object?> entry({
    String kind = 'background',
    String name = 'CS-Port-view',
    String directory = '/repo',
    String state = 'done',
    int? process,
  }) => {
    'kind': kind,
    'id': 'abc',
    'sessionId': 'abc-def',
    'name': name,
    'cwd': directory,
    'state': state,
    'pid': ?process,
  };

  List<String> namesOf(List<Map<String, Object?>> entries) => [
    for (final session in parseEnded(jsonEncode(entries), root: '/repo'))
      session.name,
  ];

  test('takes the sessions that have ended', () {
    expect(
      namesOf([
        entry(),
        entry(name: 'CS-Infra-seeds', state: 'stopped'),
        entry(directory: '/repo/.claude/worktrees/CS-Port-view'),
      ]),
      ['CS-Port-view', 'CS-Infra-seeds', 'CS-Port-view'],
    );
  });

  test('leaves alone what runs, fails, or is not from the coordinator', () {
    expect(
      namesOf([
        entry(process: 7),
        entry(state: 'working'),
        entry(state: 'failed'),
        entry(kind: 'interactive'),
        entry(name: 'Coordinator'),
        entry(name: 'CS-Port-../../main'),
        entry(directory: '/repository'),
      ]),
      isEmpty,
    );
  });

  List<String?> doubtsOf(List<Map<String, Object?>> entries) => [
    for (final session in parseEnded(jsonEncode(entries), root: '/repo'))
      session.doubt,
  ];

  test('doubts a session whose worktree may be that of another', () {
    const worktrees = '/repo/.claude/worktrees';
    expect(
      doubtsOf([
        entry(),
        entry(name: 'CS-Port-a', directory: '$worktrees/CS-Port-a/packages'),
        entry(name: 'CS-Port-b', directory: '/repo/packages'),
      ]),
      [null, null, null],
    );
    expect(doubtsOf([entry(), entry(process: 7)]), [contains('its name')]);
    expect(doubtsOf([entry(), entry()]), everyElement(contains('its name')));
    expect(doubtsOf([entry(directory: '$worktrees/CS-Port-view-2')]), [
      contains('CS-Port-view-2'),
    ]);
  });

  group('namesFolderOf', () {
    final session = parseEnded(jsonEncode([entry()]), root: '/repo').single;
    const path = '/repo/.claude/worktrees/CS-Port-view';
    const commit = '0123456789abcdef0123456789abcdef01234567';

    test('sees both folders, with something behind them or not', () {
      for (final text in [
        'cd $path && ls',
        'git -C $path status',
        'cat $path/a.txt',
        '"$path"',
        path,
        'cat ~/.claude/jobs/abc/tmp/a.sh',
        'ls "/home/.claude/jobs/abc"',
        '$path 12 files',
      ]) {
        expect(namesFolderOf(session, text), isTrue, reason: text);
      }
    });

    test('passes over other sessions and lists of all worktrees', () {
      for (final text in [
        'cd $path-2 && ls',
        'ls ~/.claude/jobs/abcd',
        'CS-Port-view (abc) has ended',
        '$path    ${commit.substring(0, 8)} (detached HEAD)',
        jsonEncode('$path  $commit [main]\n'),
        'worktree $path\nHEAD $commit\n',
        jsonEncode('worktree $path\nHEAD $commit\n'),
      ]) {
        expect(namesFolderOf(session, text), isFalse, reason: text);
      }
    });

    test('sees a use beside a list', () {
      expect(namesFolderOf(session, '$path  $commit\ncd $path && ls'), isTrue);
    });
  });

  String? reason({
    Duration? ago = const Duration(hours: 7),
    bool hasWorktree = true,
    String? branch,
    bool hasChanges = false,
    bool isMerged = true,
    List<String> innerWorktrees = const [],
    List<String> users = const [],
    String? keepNote,
    bool isTakenOver = false,
  }) => reasonToKeep(
    Findings(
      lastWritten: ago == null ? null : now.subtract(ago),
      hasWorktree: hasWorktree,
      branch: branch,
      hasChanges: hasChanges,
      isMerged: isMerged,
      innerWorktrees: innerWorktrees,
      users: users,
      keepNote: keepNote,
    ),
    now: now,
    isTakenOver: isTakenOver,
  );

  test('a session that is handed over and merged can go after a time', () {
    expect(reason(), isNull);
    expect(reason(ago: kGrace), isNull);
    expect(
      reason(ago: kGrace - const Duration(seconds: 1)),
      contains('60 minutes'),
    );
  });

  test('a session whose successor works need not wait, all else holds', () {
    expect(reason(ago: Duration.zero, isTakenOver: true), isNull);
    expect(reason(ago: null, isTakenOver: true), contains('transcript'));
    expect(reason(branch: 'x', isTakenOver: true), contains('holds x'));
    expect(reason(isMerged: false, isTakenOver: true), contains('on main'));
    expect(reason(keepNote: 'why', isTakenOver: true), 'KEEP: why');
  });

  test('each open point keeps the session', () {
    expect(reason(ago: null), contains('transcript'));
    expect(reason(hasWorktree: false), contains('no worktree'));
    expect(reason(branch: 'feat/view'), contains('feat/view'));
    expect(reason(hasChanges: true), contains('changes'));
    expect(reason(isMerged: false), contains('on main'));
    expect(reason(innerWorktrees: ['/jobs/abc/tmp/x']), contains('/tmp/x'));
    expect(reason(users: ['CS-Port-draw-2']), contains('CS-Port-draw-2'));
    expect(reason(keepNote: 'the owner decides\n'), 'KEEP: the owner decides');
    expect(reason(keepNote: ''), contains('KEEP'));
  });

  group('leftoverRoot', () {
    const own = '/repo/.claude/worktrees/CS-Port-view';
    final processes = parseProcesses(
      '    1     0 02-01:00:00 /sbin/launchd\n'
      '   20     1    03:08:06 $own/build/chrome shell/chrome\n'
      '   21    20    03:08:05 $own/build/chrome shell/helper\n'
      '   22    21       00:05 /usr/bin/other\n'
      '   30     1    10:00:00 /bin/zsh\n'
      '   31    30       10:00 $own/build/chrome shell/chrome\n'
      '   40     1       00:09 $own-2/chrome\n'
      '   50    51       00:09 $own/a\n'
      '   51    50       00:09 $own/b\n'
      '   60     1       00:09 $own/build/Example.app/Contents/MacOS/Example\n'
      '   61    60       00:09 $own/build/helper\n'
      '   62    20       00:09 $own/build/Example.app/Contents/MacOS/Example\n',
    );
    int? rootOf(int id) => leftoverRoot(id, processes, folders: [own]);

    test('is the program of the session that nobody waits for', () {
      expect(processes[20], (
        parent: 1,
        age: '03:08:06',
        program: '$own/build/chrome shell/chrome',
      ));
      expect([20, 21, 22].map(rootOf), everyElement(20));
    });

    test('is not what somebody can still need', () {
      // A shell without a parent, what it has begun, a program of another
      // session, one that is gone, and a circle.
      expect([30, 31, 40, 99, 50].map(rootOf), everyElement(isNull));
    });

    test(
      'is not an application with a window, which the owner can have open',
      () {
        expect([60, 61, 62].map(rootOf), everyElement(isNull));
      },
    );
  });

  test('deletes only merged branches that nobody needs', () {
    List<String> delete(
      Map<String, String> branches, {
      Set<String> held = const {},
      Set<String> sessions = const {},
      List<String> transcripts = const [],
    }) => branchesToDelete(
      branches,
      isMerged: (commit) => commit == 'merged',
      held: held,
      sessions: sessions,
      transcripts: transcripts,
    );

    const branch = {'feat/view': 'merged'};
    expect(delete(branch), ['feat/view']);
    expect(delete({'feat/view': 'own'}), isEmpty);
    expect(delete({'main': 'merged'}), isEmpty);
    expect(delete(branch, held: {'feat/view'}), isEmpty);
    expect(delete(branch, transcripts: ['git rebase feat/view"']), isEmpty);
    expect(delete(branch, transcripts: ['origin/feat/view']), isEmpty);
    expect(delete(branch, transcripts: ['feat/view-2', 'feat/view/a']), [
      'feat/view',
    ]);
    const worktree = {'worktree-CS-Port-view': 'merged'};
    expect(delete(worktree, sessions: {'CS-Port-view'}), isEmpty);
    expect(delete(worktree, sessions: {'CS-Port'}), ['worktree-CS-Port-view']);
  });

  test('names the ended sessions, and those that need somebody', () {
    expect(
      formatEnded({'a': const Duration(hours: 23, minutes: 59)}),
      endsWith(': a (23 h)'),
    );
    expect(
      formatEnded({'a': Duration.zero, 'b': kOverdue, 'c': null}).split('\n'),
      [endsWith(': a (0 h), b (24 h), c (?)'), endsWith(': b, c')],
    );
  });

  test('reads the worktrees with and without a branch', () {
    expect(
      parseWorktrees(
        'worktree /repo\nHEAD 11\nbranch refs/heads/main\n\n'
        'worktree /repo/a b\nHEAD 22\ndetached\nlocked by me\n\n'
        'worktree /bare\nbare\n\n',
      ),
      {
        '/repo': (commit: '11', branch: 'main'),
        '/repo/a b': (commit: '22', branch: null),
      },
    );
  });
}
