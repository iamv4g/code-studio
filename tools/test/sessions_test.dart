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

  Session session(String id, {String status = 'busy', int? context}) =>
      Session(id: id, name: id, status: status, context: context);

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
      contextOf: (id) => id == 'a' ? 7 : null,
    );
    expect(
      [for (final s in sessions) (s.id, s.name, s.status, s.context)],
      [('a', 'One', 'idle', 7), ('b', 'b', 'unknown', null)],
    );
  });

  test('a session is full from the limit on', () {
    expect(session('a', context: kRenewalLimit - 1).remark, isNull);
    expect(session('a', context: kRenewalLimit).remark, contains('full'));
    expect(session('a').remark, isNull);
  });

  test('tells once that a session waits, and not that it is full', () {
    final before = [
      session('a', context: 10),
      session('b', status: 'waiting'),
      session('c'),
    ];
    final now = [
      session('a', context: kRenewalLimit),
      session('b', status: 'waiting'),
      session('c', status: 'waiting'),
      session('d', status: 'waiting', context: kRenewalLimit),
    ];
    expect([for (final s in newlyWaiting(before, now)) s.id], ['c', 'd']);
    expect(newlyWaiting(now, before), isEmpty);
  });

  test('lists the fullest first', () {
    expect(
      formatSessions([
        session('small', context: 50999),
        session('none', status: 'idle'),
        session('big', context: 316000),
      ]),
      ' 316k  busy      big is full: no new group after this one\n'
      '  50k  busy      small\n'
      '    ?  idle      none',
    );
  });
}
