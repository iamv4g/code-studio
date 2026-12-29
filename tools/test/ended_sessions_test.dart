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
