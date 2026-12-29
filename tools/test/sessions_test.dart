import 'dart:convert';

import 'package:code_studio_tools/sessions.dart';
import 'package:test/test.dart';

void main() {
  String answer(int read, {bool ofAgent = false}) => jsonEncode({
    'type': 'assistant',
    'isSidechain': ofAgent,
    'message': {
      'usage': {
        'input_tokens': 2,
        'cache_creation_input_tokens': 1000,
        'cache_read_input_tokens': read,
        'output_tokens': 400,
      },
    },
  });

  Session session(
    String id, {
    String status = 'busy',
    int? context,
    bool wasCompacted = false,
  }) => Session(
    id: id,
    name: id,
    status: status,
    context: context,
    wasCompacted: wasCompacted,
  );

  group('contextTokens', () {
    test('takes the last answer, with what comes from the cache', () {
      expect(contextTokens([answer(5000), answer(90000)]), 91002);
    });

    test('passes over agents, other lines and lines that are cut', () {
      expect(
        contextTokens([
          answer(5000),
          answer(90000, ofAgent: true),
          '{"type":"user","message":{"content":"\\"usage\\""}}',
          answer(70000).substring(20),
          '',
        ]),
        6002,
      );
    });

    test('passes over an answer that no model gave', () {
      final synthetic = jsonEncode({
        'type': 'assistant',
        'message': {
          'usage': {
            'input_tokens': 0,
            'cache_creation_input_tokens': 0,
            'cache_read_input_tokens': 0,
          },
        },
      });
      expect(contextTokens([answer(5000), synthetic]), 6002);
    });

    test('knows nothing without an answer', () {
      expect(contextTokens(['{"type":"user"}']), isNull);
    });
  });

  test('keeps the sessions of the repository and of its worktrees', () {
    final sessions = parseSessions(
      jsonEncode([
        {'sessionId': 'a', 'cwd': '/repo', 'name': 'One', 'status': 'idle'},
        {'sessionId': 'b', 'cwd': '/repo/.claude/worktrees/Two'},
        {'sessionId': 'c', 'cwd': '/repository', 'name': 'Other'},
      ]),
      root: '/repo',
      measure: (id) => id == 'a'
          ? (context: 7, wasCompacted: true)
          : (context: null, wasCompacted: false),
    );
    expect(
      [
        for (final s in sessions)
          (s.id, s.name, s.status, s.context, s.wasCompacted),
      ],
      [('a', 'One', 'idle', 7, true), ('b', 'b', 'unknown', null, false)],
    );
  });

  test('a session begins no new group once it was compacted', () {
    expect(session('a', context: 360000).remark, isNull);
    expect(
      session('a', context: 90000, wasCompacted: true).remark,
      contains('no new group'),
    );
  });

  test('knows a compaction, and not a line that quotes one', () {
    final line = jsonEncode({'type': 'system', 'subtype': 'compact_boundary'});
    expect(isCompaction(line), isTrue);
    expect(isCompaction(jsonEncode({'content': line})), isFalse);
    expect(isCompaction(answer(5000)), isFalse);
  });

  test('tells once that a session waits, and not that it was compacted', () {
    final before = [
      session('a', context: 10),
      session('b', status: 'waiting'),
      session('c'),
    ];
    final now = [
      session('a', wasCompacted: true),
      session('b', status: 'waiting'),
      session('c', status: 'waiting'),
      session('d', status: 'waiting', wasCompacted: true),
    ];
    expect([for (final s in newlyWaiting(before, now)) s.id], ['c', 'd']);
    expect(newlyWaiting(now, before), isEmpty);
  });

  test('lists the fullest first', () {
    expect(
      formatSessions([
        session('small', context: 50999),
        session('none', status: 'idle'),
        session('big', context: 316000, wasCompacted: true),
      ]),
      ' 316k  busy      big was compacted: no new group after this one\n'
      '  50k  busy      small\n'
      '    ?  idle      none',
    );
  });
}
