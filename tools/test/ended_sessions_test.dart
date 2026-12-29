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
    expect(reason(isMerged: false, isTakenOver: true), contains('merged'));
    expect(reason(keepNote: 'why', isTakenOver: true), 'KEEP: why');
  });

  test('each open point keeps the session', () {
    expect(reason(ago: null), contains('transcript'));
    expect(reason(hasWorktree: false), contains('no worktree'));
    expect(reason(branch: 'feat/view'), contains('feat/view'));
    expect(reason(hasChanges: true), contains('changes'));
    expect(reason(isMerged: false), contains('merged'));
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
